-- One row per phone per day it recorded a video, with how many. Nothing else is kept.
CREATE TABLE IF NOT EXISTS pings (
  id  TEXT NOT NULL,                -- random per install, made on the phone
  day TEXT NOT NULL,                -- the phone's local date, YYYY-MM-DD
  n   INTEGER NOT NULL DEFAULT 1,   -- videos recorded that day
  PRIMARY KEY (id, day)
);

-- Installs: each phone once, the day it first opened the app.
CREATE TABLE IF NOT EXISTS installs (
  id  TEXT PRIMARY KEY,
  day TEXT NOT NULL
);

-- Phones that answered the check-in quiz: the first day they did.
CREATE TABLE IF NOT EXISTS quizzes (
  id  TEXT PRIMARY KEY,
  day TEXT NOT NULL
);

-- Phones that finished the tutorial: the first day they did, and how many times.
CREATE TABLE IF NOT EXISTS tutorials (
  id  TEXT PRIMARY KEY,
  day TEXT NOT NULL,
  n   INTEGER NOT NULL DEFAULT 1
);

-- Andrew's own phones (any that ever ran a build from the Mac): kept out of the numbers.
CREATE TABLE IF NOT EXISTS devs (
  id TEXT PRIMARY KEY
);

-- The remote switches the app reads on launch.
CREATE TABLE IF NOT EXISTS config (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

INSERT OR IGNORE INTO config (key, value) VALUES ('paywall', 'off');
