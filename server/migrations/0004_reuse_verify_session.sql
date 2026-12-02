-- إصلاح: الرمز بيضل نفسه ١٠ دقايق.
-- إذا التطبيق انسكّر (موبايل ضعيف) ورجع المستخدم كتب رقمه، منرجّعله نفس الجلسة
-- (ونفس الرمز يلي وصله على تيليغرام) بدل جلسة ورمز جديد. بس من نفس الموبايل.
ALTER TABLE verify_sessions ADD COLUMN device_hash TEXT;
CREATE INDEX verify_sessions_phone ON verify_sessions(phone, created_at);
