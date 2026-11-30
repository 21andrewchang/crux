// Crux pulse: the one number (do people who record a video come back and record
// again?) and the paywall switch. Three routes for the app, one page for Andrew.
//
//   POST /ping    {id, day}   a phone recorded a video that day (counted)
//   POST /install  {id, day}  a phone opened the app for the first time
//   POST /quiz     {id, day}  a phone answered the check-in quiz (first kept)
//   POST /tutorial {id, day}  a phone finished the tutorial (once per phone)
//   GET  /config              {paywall, freeBefore, minVersion}
//   GET  /?key=…              the dashboard
//   POST /admin?key=…         flip a switch from the dashboard

interface Env {
  DB: D1Database;
  ADMIN_KEY: string;
}

const DAY = /^\d{4}-\d{2}-\d{2}$/;
const ID = /^[A-Za-z0-9-]{8,64}$/;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (request.method === "POST" && url.pathname === "/ping") {
      const body = await request.json<{ id?: string; day?: string; dev?: boolean }>().catch(() => null);
      if (!body || !ID.test(body.id ?? "") || !DAY.test(body.day ?? "")) {
        return new Response("bad ping", { status: 400 });
      }
      await env.DB.batch([
        env.DB.prepare(
          "INSERT INTO pings (id, day, n) VALUES (?, ?, 1) ON CONFLICT (id, day) DO UPDATE SET n = n + 1",
        ).bind(body.id, body.day),
        ...markDev(env, body),
      ]);
      return new Response(null, { status: 204 });
    }

    // Funnel steps kept once per phone, on the first day: install, quiz.
    const onceTables: Record<string, string> = { "/install": "installs", "/quiz": "quizzes" };
    if (request.method === "POST" && onceTables[url.pathname]) {
      const body = await request.json<{ id?: string; day?: string; dev?: boolean }>().catch(() => null);
      if (!body || !ID.test(body.id ?? "") || !DAY.test(body.day ?? "")) {
        return new Response("bad step", { status: 400 });
      }
      await env.DB.batch([
        env.DB.prepare(`INSERT OR IGNORE INTO ${onceTables[url.pathname]} (id, day) VALUES (?, ?)`)
          .bind(body.id, body.day),
        ...markDev(env, body),
      ]);
      return new Response(null, { status: 204 });
    }

    if (request.method === "POST" && url.pathname === "/tutorial") {
      const body = await request.json<{ id?: string; day?: string; dev?: boolean }>().catch(() => null);
      if (!body || !ID.test(body.id ?? "") || !DAY.test(body.day ?? "")) {
        return new Response("bad tutorial", { status: 400 });
      }
      await env.DB.batch([
        // The first day stays; `n` counts every finish (a phone counts once in the numbers).
        env.DB.prepare(
          "INSERT INTO tutorials (id, day, n) VALUES (?, ?, 1) ON CONFLICT (id) DO UPDATE SET n = n + 1",
        ).bind(body.id, body.day),
        ...markDev(env, body),
      ]);
      return new Response(null, { status: 204 });
    }

    if (request.method === "GET" && url.pathname === "/config") {
      return Response.json(await readConfig(env), {
        headers: { "Cache-Control": "max-age=60" },
      });
    }

    // Everything below is Andrew's alone.
    if (!env.ADMIN_KEY || url.searchParams.get("key") !== env.ADMIN_KEY) {
      return new Response("Not found", { status: 404 });
    }

    if (request.method === "POST" && url.pathname === "/reset") {
      // Every recording and tutorial, gone; the switches and the marked phones stay.
      await env.DB.batch([
        env.DB.prepare("DELETE FROM pings"),
        env.DB.prepare("DELETE FROM tutorials"),
        env.DB.prepare("DELETE FROM installs"),
        env.DB.prepare("DELETE FROM quizzes"),
      ]);
      return Response.redirect(`${url.origin}/?key=${encodeURIComponent(env.ADMIN_KEY)}`, 303);
    }

    if (request.method === "POST" && url.pathname === "/admin") {
      const form = await request.formData();
      const paywall = form.get("paywall") === "on" ? "on" : "off";
      const minVersion = String(form.get("minVersion") ?? "").trim();
      const statements = [
        env.DB.prepare("INSERT OR REPLACE INTO config (key, value) VALUES ('paywall', ?)").bind(paywall),
        env.DB.prepare("INSERT OR REPLACE INTO config (key, value) VALUES ('minVersion', ?)").bind(minVersion),
      ];
      // The first time the wall goes up, everyone who started before now is kept
      // free for good. Never moved after that.
      if (paywall === "on") {
        statements.push(
          env.DB.prepare("INSERT OR IGNORE INTO config (key, value) VALUES ('freeBefore', ?)")
            .bind(new Date().toISOString()),
        );
      }
      await env.DB.batch(statements);
      return Response.redirect(`${url.origin}/?key=${encodeURIComponent(env.ADMIN_KEY)}`, 303);
    }

    if (request.method === "GET" && url.pathname === "/") {
      return new Response(await dashboard(env, url.searchParams.get("me") === "1"), {
        headers: { "Content-Type": "text/html; charset=utf-8" },
      });
    }

    return new Response("Not found", { status: 404 });
  },
} satisfies ExportedHandler<Env>;

function markDev(env: Env, body: { id?: string; dev?: boolean }) {
  return body.dev ? [env.DB.prepare("INSERT OR IGNORE INTO devs (id) VALUES (?)").bind(body.id)] : [];
}

async function readConfig(env: Env) {
  const { results } = await env.DB.prepare("SELECT key, value FROM config").all<{ key: string; value: string }>();
  const map = Object.fromEntries(results.map((r) => [r.key, r.value]));
  return {
    paywall: map.paywall === "on",
    freeBefore: map.freeBefore || null,
    minVersion: map.minVersion || null,
  };
}

/** Monday of the week a YYYY-MM-DD day falls in, as YYYY-MM-DD. */
function weekOf(day: string): string {
  const date = new Date(day + "T00:00:00Z");
  const back = (date.getUTCDay() + 6) % 7;
  date.setUTCDate(date.getUTCDate() - back);
  return date.toISOString().slice(0, 10);
}

function weeksBetween(a: string, b: string): number {
  return Math.round((Date.parse(b) - Date.parse(a)) / (7 * 86400000));
}

const WEEKS = 8;

async function dashboard(env: Env, includeMe: boolean): Promise<string> {
  const devs = new Set(
    (await env.DB.prepare("SELECT id FROM devs").all<{ id: string }>()).results.map((r) => r.id),
  );
  const allPings = (await env.DB.prepare("SELECT id, day, n FROM pings ORDER BY day")
    .all<{ id: string; day: string; n: number }>()).results;
  const allTutorials = (await env.DB.prepare("SELECT id, day, n FROM tutorials")
    .all<{ id: string; day: string; n: number }>()).results;
  const allInstalls = (await env.DB.prepare("SELECT id, day FROM installs").all<{ id: string; day: string }>()).results;
  const allQuizzes = (await env.DB.prepare("SELECT id, day FROM quizzes").all<{ id: string; day: string }>()).results;
  const config = await readConfig(env);
  // Andrew's phone is left out of every number below, and shown on its own, unless
  // the page is asked to put it back in (`me=1`), for testing.
  const results = includeMe ? allPings : allPings.filter((r) => !devs.has(r.id));
  const tutorials = includeMe ? allTutorials : allTutorials.filter((r) => !devs.has(r.id));
  const installs = includeMe ? allInstalls : allInstalls.filter((r) => !devs.has(r.id));
  const quizzes = includeMe ? allQuizzes : allQuizzes.filter((r) => !devs.has(r.id));
  const key = encodeURIComponent(env.ADMIN_KEY);
  const meSwitch = includeMe
    ? `<a href="/?key=${key}">Including your phone. Leave it out →</a>`
    : `<a href="/?key=${key}&me=1">Your phone is left out. Include it →</a>`;
  const mine = allPings.filter((r) => devs.has(r.id));

  // Each phone: the week it first recorded, and every week it recorded in.
  const phones = new Map<string, { start: string; weeks: Set<number> }>();
  for (const { id, day } of results) {
    const week = weekOf(day);
    let phone = phones.get(id);
    if (!phone) {
      phone = { start: week, weeks: new Set() };
      phones.set(id, phone);
    }
    phone.weeks.add(weeksBetween(phone.start, week));
  }

  // Cohorts: phones grouped by the week they started.
  const cohorts = new Map<string, { size: number; back: number[] }>();
  for (const phone of phones.values()) {
    let cohort = cohorts.get(phone.start);
    if (!cohort) {
      cohort = { size: 0, back: Array(WEEKS + 1).fill(0) };
      cohorts.set(phone.start, cohort);
    }
    cohort.size++;
    for (const w of phone.weeks) if (w <= WEEKS) cohort.back[w]++;
  }

  const thisWeek = weekOf(new Intl.DateTimeFormat("en-CA", { timeZone: "America/Los_Angeles" }).format(new Date()));
  const rows = [...cohorts.entries()]
    .sort(([a], [b]) => (a < b ? 1 : -1))
    .map(([start, c]) => {
      const elapsed = weeksBetween(start, thisWeek);
      const cells = Array.from({ length: WEEKS }, (_, i) => {
        const w = i + 1;
        if (w > elapsed) return `<td class="future"></td>`;
        const pct = Math.round((c.back[w] / c.size) * 100);
        return `<td style="--p:${pct}">${pct}%</td>`;
      }).join("");
      return `<tr><th>${start}</th><td class="n">${c.size}</td>${cells}</tr>`;
    })
    .join("");

  // Days are the phones' own local dates, so "today" is Andrew's (Pacific), not UTC:
  // in the evening UTC is already tomorrow, and nothing recorded counted as today.
  const today = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Los_Angeles" }).format(new Date());
  const recordingsToday = results.filter((r) => r.day === today).reduce((sum, r) => sum + r.n, 0);
  const recordingsEver = results.reduce((sum, r) => sum + r.n, 0);
  // Came back: recorded a real video (never the tutorial's practice one) on a day
  // after the one they started on — installed, or finished the tutorial. Day one is
  // often at home; this is them showing up at the gym later.
  const started = new Map<string, string>();
  for (const { id, day } of [...installs, ...tutorials]) {
    const first = started.get(id);
    if (!first || day < first) started.set(id, day);
  }
  const cameBackIds = new Set(
    results.filter(({ id, day }) => started.has(id) && day > started.get(id)!).map((r) => r.id),
  );
  const cameBack = cameBackIds.size;
  const pct = (n: number, of: number) => (of ? `${Math.round((n / of) * 100)}%` : "–");
  const ofInstalls = (n: number) => `<span class="pct">${pct(n, installs.length)}</span>`;
  const myToday = mine.filter((r) => r.day === today).reduce((sum, r) => sum + r.n, 0);
  const myEver = mine.reduce((sum, r) => sum + r.n, 0);
  const myTutorials = allTutorials.filter((r) => devs.has(r.id)).reduce((sum, r) => sum + r.n, 0);

  // Every date anything happened, newest first: videos, from how many phones, how
  // many each on average, and tutorials finished.
  const byDay = new Map<string, { phones: number; videos: number; tutorials: number; installs: number; quizzes: number }>();
  const dayOf = (day: string) => {
    const d = byDay.get(day) ?? { phones: 0, videos: 0, tutorials: 0, installs: 0, quizzes: 0 };
    byDay.set(day, d);
    return d;
  };
  for (const { day, n } of results) {
    const d = dayOf(day);
    d.phones++;
    d.videos += n;
  }
  for (const { day } of tutorials) dayOf(day).tutorials++;
  for (const { day } of installs) dayOf(day).installs++;
  for (const { day } of quizzes) dayOf(day).quizzes++;
  const dayRows = [...byDay.entries()]
    .sort(([a], [b]) => (a < b ? 1 : -1))
    .map(([day, d]) => {
      const each = d.phones ? (d.videos / d.phones).toFixed(1) : "–";
      return `<tr><th>${day}</th><td class="n">${d.installs}</td><td class="n">${d.quizzes}</td><td class="n">${d.tutorials}</td><td>${d.videos}</td><td class="n">${d.phones}</td><td class="n">${each}</td></tr>`;
    })
    .join("");
  const head = Array.from({ length: WEEKS }, (_, i) => `<th>Wk ${i + 1}</th>`).join("");

  return `<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Crux pulse</title>
<style>
  :root { color-scheme: dark; --bg:#0b0b0c; --panel:#151517; --line:#26262a; --fg:#ececea; --dim:#8c8b84; }
  body { margin:0; background:var(--bg); color:var(--fg); font:15px/1.5 -apple-system, system-ui, sans-serif; }
  main { max-width:900px; margin:0 auto; padding:32px 16px 56px; display:grid; gap:24px; }
  h1 { margin:0; font-size:1.6rem; }
  p { margin:0; color:var(--dim); }
  a { color:#60a5fa; }
  .stats { display:flex; gap:12px; flex-wrap:wrap; }
  .stat { background:var(--panel); border:1px solid var(--line); border-radius:14px; padding:14px 18px; min-width:120px; }
  .stat b { display:block; font-size:1.5rem; font-variant-numeric:tabular-nums; }
  .pct { font-size:.9rem; color:var(--dim); font-weight:500; }
  .kpi { flex:1 1 260px; padding:20px 22px; }
  .kpi b { font-size:2.6rem; line-height:1.1; }
  .kpi small { display:block; color:var(--dim); margin-top:4px; }
  .step { display:inline-block; font-size:.75rem; color:var(--dim); border:1px solid var(--line); border-radius:999px; padding:1px 8px; margin-bottom:6px; }
  .wrap { overflow-x:auto; background:var(--panel); border:1px solid var(--line); border-radius:14px; }
  table { border-collapse:collapse; width:100%; font-variant-numeric:tabular-nums; }
  th, td { padding:10px 12px; text-align:right; white-space:nowrap; border-bottom:1px solid var(--line); }
  thead th { color:var(--dim); font-weight:500; font-size:.85rem; }
  tbody th { text-align:left; font-weight:500; }
  td { background: color-mix(in oklab, #3b82f6 calc(var(--p, 0) * 0.8%), transparent); }
  td.n, td.future { background:none; color:var(--dim); }
  form { background:var(--panel); border:1px solid var(--line); border-radius:14px; padding:18px; display:grid; gap:14px; }
  label { display:flex; gap:10px; align-items:center; }
  input[type=text] { background:var(--bg); color:var(--fg); border:1px solid var(--line); border-radius:8px; padding:8px 10px; }
  button { justify-self:start; background:var(--fg); color:var(--bg); border:0; border-radius:999px; padding:10px 18px; font-weight:600; }
</style></head><body><main>
<div><h1>Crux pulse</h1>
<p>Recordings leave out the tutorial's practice video.</p>
<p>${meSwitch}</p>
<p>Of the phones that recorded their first video in a week, the share that recorded again 1, 2, 3… weeks later.</p></div>
<div class="stats">
  <div class="stat kpi"><span class="step">1</span><b>${pct(tutorials.length, installs.length)}</b>finished the tutorial
    <small>${tutorials.length} of ${installs.length} installs</small></div>
  <div class="stat kpi"><span class="step">2</span><b>${pct(cameBack, tutorials.length)}</b>came back
    <small>${cameBack} of ${tutorials.length} who finished: recorded on a later day</small></div>
</div>
<div class="stats">
  <div class="stat"><b>${installs.length}</b>installed</div>
  <div class="stat"><b>${quizzes.length} ${ofInstalls(quizzes.length)}</b>did the quiz</div>
  <div class="stat"><b>${tutorials.length} ${ofInstalls(tutorials.length)}</b>finished the tutorial</div>
  <div class="stat"><b>${phones.size} ${ofInstalls(phones.size)}</b>recorded</div>
  <div class="stat"><b>${cameBack} ${ofInstalls(cameBack)}</b>came back</div>
</div>
<div class="stats">
  <div class="stat"><b>${recordingsToday}</b>recordings today</div>
  <div class="stat"><b>${recordingsEver}</b>recordings ever</div>
</div>
<div class="wrap"><table>
  <thead><tr><th>Date</th><th>Installs</th><th>Quizzes</th><th>Tutorials</th><th>Recordings</th><th>Phones recording</th><th>Per phone</th></tr></thead>
  <tbody>${dayRows || `<tr><th colspan="7" style="text-align:left;color:var(--dim)">Nothing yet.</th></tr>`}</tbody>
</table></div>
<div class="wrap"><table>
  <thead><tr><th>Started week of</th><th>Phones</th>${head}</tr></thead>
  <tbody>${rows || `<tr><th colspan="${WEEKS + 2}" style="text-align:left;color:var(--dim)">No videos recorded yet.</th></tr>`}</tbody>
</table></div>
<p>Your phone${includeMe ? "" : " (left out of everything above)"}: ${myToday} today, ${myEver} ever, tutorial finished ${myTutorials} ${myTutorials === 1 ? "time" : "times"}.</p>
<form method="post" action="/admin?key=${encodeURIComponent(env.ADMIN_KEY)}">
  <label><input type="checkbox" name="paywall" ${config.paywall ? "checked" : ""}> Paywall on for new installs</label>
  <p>${config.freeBefore ? `Everyone who started before ${config.freeBefore.slice(0, 10)} stays free.` : "The first time it goes on, everyone who started before then stays free."}</p>
  <label>Minimum app version <input type="text" name="minVersion" value="${config.minVersion ?? ""}" placeholder="e.g. 1.2"></label>
  <button>Save</button>
</form>
<form method="post" action="/reset?key=${encodeURIComponent(env.ADMIN_KEY)}"
      onsubmit="return confirm('Delete every recording and tutorial? The switches and your phone mark stay.')">
  <p>Start the numbers over: deletes every recording and tutorial.</p>
  <button style="background:#b91c1c;color:#fff">Reset</button>
</form>
</main></body></html>`;
}
