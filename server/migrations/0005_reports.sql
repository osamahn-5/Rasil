-- السيرفر 0.10.0: البلاغات عن مستخدمين (للوحة التحكم).
-- ما في محتوى رسائل أبداً: بس مين انبلّغ عنه، وبصمة المبلّغ (HMAC، مش رقم حسابه)
-- لحتى نفس الشخص ما يبلّغ عن نفس الحساب أكتر من مرة.
CREATE TABLE reports (
  target        TEXT NOT NULL,      -- رقم حساب المبلَّغ عنه
  reporter_hash TEXT NOT NULL,      -- HMAC لرقم حساب المبلّغ
  created       INTEGER NOT NULL,   -- بالثواني
  PRIMARY KEY (target, reporter_hash)
);
CREATE INDEX reports_created ON reports(created);
