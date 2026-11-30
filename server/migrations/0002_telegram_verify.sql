-- المرحلة ١.٣: التسجيل عبر بوت تيليغرام.
-- جلسة التحقق بتنربط بمحادثة البوت لحد ما يخلص التحقق، وبعدين بتنمسح.

-- رقم محادثة تيليغرام (بس لحد ما يوصل الرمز، وبعدين بينمسح مع الجلسة)
ALTER TABLE verify_sessions ADD COLUMN tg_chat_id INTEGER;
-- وقت إرسال الرمز (الرمز صالح ١٠ دقايق من هون)
ALTER TABLE verify_sessions ADD COLUMN code_at INTEGER;
-- وقت نجاح التحقق
ALTER TABLE verify_sessions ADD COLUMN verified_at INTEGER;
-- تذكرة التسجيل بعد النجاح (مخزّنة hash). الموبايل بيستعملها بـ ١.٤ ليعمل الحساب
ALTER TABLE verify_sessions ADD COLUMN ticket_hash TEXT;

CREATE INDEX verify_sessions_chat ON verify_sessions(tg_chat_id);
