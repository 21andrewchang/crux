"""Reads each attempt's route tag with Claude Haiku.
Crops 260px around the start hands from the clear frame (data/starts.json), zooms 3x,
marks the hands, and asks for {grade, color}. Results go to data/tags.json.
usage: python3 tools/tagread.py"""
import base64, json, os, re, subprocess, urllib.request

key = next(l.split('=', 1)[1].strip() for l in open('.env') if l.startswith('ANTHROPIC_API_KEY='))
starts = json.load(open('data/starts.json'))['starts']
os.makedirs('data/tagcrops', exist_ok=True)
out = json.load(open('data/tags.json')) if os.path.exists('data/tags.json') else {}
PROMPT = ('Bouldering wall, zoomed in. Route tags are small dark grey diamonds: a coloured dot on top, '
          'a grade like V3 below. The yellow box marks where the climber\'s hands start. Read the tag '
          'nearest the yellow box. Reply only JSON, no prose: {"grade":"V?","color":"<dot colour>"}, '
          'nulls if unreadable.')
tokens = 0
for s in starts:
    name = s['name']
    if name in out: continue
    hx, hy = s['hand']
    img = f'data/tagcrops/{name}.jpg'
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-ss', str(s['tCrop']), '-i', f'data/videos/{name}.mov',
                    '-frames:v', '1', '-vf',
                    f"crop=260:260:max(0\\,min(iw-260\\,{hx}*iw-130)):max(0\\,min(ih-260\\,{hy}*ih-130)),"
                    "scale=780:780:flags=lanczos,drawbox=x=360:y=360:w=60:h=60:color=yellow:t=4",
                    '-strict', 'unofficial', img], check=True)
    body = {'model': 'claude-haiku-4-5-20251001', 'max_tokens': 40, 'messages': [{'role': 'user', 'content': [
        {'type': 'image', 'source': {'type': 'base64', 'media_type': 'image/jpeg', 'data': base64.b64encode(open(img, 'rb').read()).decode()}},
        {'type': 'text', 'text': PROMPT}]}]}
    req = urllib.request.Request('https://api.anthropic.com/v1/messages', json.dumps(body).encode(),
                                 {'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json'})
    r = json.load(urllib.request.urlopen(req))
    tokens += r['usage']['input_tokens'] + 5 * r['usage']['output_tokens']
    text = r['content'][0]['text']
    m = re.search(r'\{.*?\}', text, re.S)
    try: tag = json.loads(m.group(0)) if m else {}
    except json.JSONDecodeError: tag = {}
    out[name] = {'grade': tag.get('grade'), 'color': tag.get('color')}
    json.dump(out, open('data/tags.json', 'w'), indent=1)
    print(name, out[name])
print(f'~${tokens / 1e6:.3f} spent this run')
