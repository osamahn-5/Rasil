// الاتصال الدايم (المرحلة ١.٥): WebSocket بين الموبايل وصندوق بريده.
//
// GET /v1/ws   مع  Authorization: Basic base64(account_id:auth_secret)
//
// القاعدة الذهبية:
// 1. الأمان: ما في اتصال بدون كلمة سر الجهاز الصحيحة، وكل حساب إلو صندوقه بس.
// 2. عدم الكسر: حد ١٢ محاولة اتصال بالدقيقة لكل عنوان شبكة (بالذاكرة، بدون تخزين).
// 3. الاستهلاك: قراءة وحدة من القاعدة لكل اتصال جديد. بعدها الاتصال «بينام»
//    (Hibernation) بالصندوق، و«ping/pong» كل ٢٥ ثانية بيرد عليه كلاود فلير لحاله
//    بدون ما يصحّي الصندوق، يعني الاتصال المفتوح شبه مجاني.

import { authenticate } from './account.js';
import { fail, sha256 } from './register.js';

const seenToday = new Map(); // id → آخر يوم سجّلناه (بذاكرة هالنسخة)

export async function openSocket(request, env) {
  if ((request.headers.get('upgrade') || '').toLowerCase() !== 'websocket') {
    return fail('expected_websocket', 426);
  }

  if (env.WS_LIMIT) {
    try {
      const ip = request.headers.get('cf-connecting-ip') || 'unknown';
      const { success } = await env.WS_LIMIT.limit({ key: await sha256('ws:' + ip) });
      if (!success) return fail('too_many_requests', 429);
    } catch {
      // إذا الحد ما اشتغل منكمّل (أحسن من قطع الكل)
    }
  }

  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);

  // «نشط اليوم» للوحة التحكم: كتابة وحدة لكل حساب باليوم بالكتير (اليوم بس، مش الوقت)
  const today = new Date().toISOString().slice(0, 10);
  if (seenToday.get(who.id) !== today) {
    if (seenToday.size > 10000) seenToday.clear();
    seenToday.set(who.id, today);
    try {
      await env.DB.prepare(
        'UPDATE accounts SET last_seen_day = ? WHERE id = ? AND (last_seen_day IS NULL OR last_seen_day != ?)',
      )
        .bind(today, who.id, today)
        .run();
    } catch {
      // مش مهم
    }
  }

  // منبعت الطلب لصندوق صاحب الحساب، بدون كلمة السر
  const headers = new Headers(request.headers);
  headers.delete('authorization');
  headers.delete('cookie');
  // رقم الحساب (بعد التأكد منه). منكتبه فوق أي شي بعته الموبايل
  headers.set('x-rasil-account', who.id);
  // بصمة كلمة السر: الصندوق بيرفض أي موبايل قديم بعد إعادة التسجيل (حتى لو ذاكرة السيرفر لسا قديمة)
  headers.set('x-rasil-auth', who.hash);
  const box = env.MAILBOX.get(env.MAILBOX.idFromName(who.id));
  return box.fetch(new Request(request.url, { method: 'GET', headers }));
}
