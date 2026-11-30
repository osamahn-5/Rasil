-- قاعدة بيانات رَسيل (D1): المرحلة ١.
-- قاعدة: ما في محتوى رسائل هون أبداً، وما في مين حكى مع مين.
-- المفاتيح هون كلها عامة. المفاتيح الخاصة ما بتطلع من الموبايل.

-- الحسابات
CREATE TABLE accounts (
  id              TEXT PRIMARY KEY,          -- رقم عشوائي (UUID)
  phone           TEXT NOT NULL UNIQUE,      -- بصيغة دولية +963...
  registration_id INTEGER NOT NULL,
  identity_key    BLOB NOT NULL,             -- مفتاح الهوية العام
  push_token      TEXT,                      -- رمز FCM (للإشعار الفاضي)
  banned          INTEGER NOT NULL DEFAULT 0,
  created_at      INTEGER NOT NULL,          -- بالثواني
  last_seen_day   TEXT                       -- اليوم بس (YYYY-MM-DD)، مو الوقت
);

-- المفتاح الموقّع (واحد لكل حساب، بيتبدّل كل فترة)
CREATE TABLE signed_prekeys (
  account_id TEXT PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
  key_id     INTEGER NOT NULL,
  public_key BLOB NOT NULL,
  signature  BLOB NOT NULL
);

-- مفاتيح Kyber (ضد الكمبيوترات الكمومية). last_resort = المفتاح الاحتياطي
CREATE TABLE kyber_prekeys (
  account_id  TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  key_id      INTEGER NOT NULL,
  public_key  BLOB NOT NULL,
  signature   BLOB NOT NULL,
  last_resort INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_id, key_id)
);

-- مفاتيح لمرة وحدة (كل وحدة بتنعطى لشخص واحد وبتنمسح)
CREATE TABLE one_time_prekeys (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  key_id     INTEGER NOT NULL,
  public_key BLOB NOT NULL,
  PRIMARY KEY (account_id, key_id)
);

-- جلسات التحقق من الرقم (تيليغرام). بتنمسح بعد ما تخلص أو تنتهي
CREATE TABLE verify_sessions (
  id         TEXT PRIMARY KEY,
  phone      TEXT NOT NULL,
  code_hash  TEXT,                           -- الرمز مخزّن مشفّر (hash)، مو هو نفسه
  attempts   INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE INDEX verify_sessions_phone ON verify_sessions(phone);

-- حدود المحاولات (حماية السيرفر)
CREATE TABLE rate_limits (
  key          TEXT PRIMARY KEY,             -- مثلاً: code:+963...
  count        INTEGER NOT NULL,
  window_start INTEGER NOT NULL
);

-- أرقام عامة للوحة التحكم (عدد بس، بدون أي تفاصيل)
CREATE TABLE stats_daily (
  day      TEXT PRIMARY KEY,                 -- YYYY-MM-DD
  messages INTEGER NOT NULL DEFAULT 0,
  signups  INTEGER NOT NULL DEFAULT 0
);
