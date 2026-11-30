-- المرحلة ١.٤: عمل الحساب ورفع المفاتيح العامة.

-- كلمة سر الجهاز (مخزّنة hash بس). الموبايل بيولّدها لحاله وما بتطلع منه إلا مع الطلبات
ALTER TABLE accounts ADD COLUMN auth_hash TEXT;

-- منلاقي التذكرة بسرعة (بدل ما نقرا كل الجلسات)
CREATE INDEX verify_sessions_ticket ON verify_sessions(ticket_hash);
