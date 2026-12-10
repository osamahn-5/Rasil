// البلاغ عن مستخدم (السيرفر 0.10.0).
//
// POST /v1/report   {id}   مع Authorization: Basic ...
// السيرفر ما بيشوف المحتوى أبداً، فالبلاغ هو بس «هالحساب مزعج». لوحة التحكم بتعرض
// عدد البلاغات لكل حساب (بدون مين بلّغ)، وصاحب اللوحة بيقرر يحظر أو لا.
//
// القاعدة الذهبية:
// 1. الأمان: ما منخزّن رقم حساب المبلّغ (بصمة HMAC بس)، ونفس الشخص ما بيقدر يكرّر.
// 2. عدم الكسر: ٢٠ بلاغ باليوم لكل حساب.
// 3. الاستهلاك: قراءة الحساب، وكتابتين بدفعة وحدة.

import { authenticate } from './account.js';
import { DAY, bumpStmt, fail, json, now, peppered } from './register.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const LIMIT_PER_DAY = 20;

export async function reportUser(request, env) {
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);
  let body = null;
  try {
    if (Number(request.headers.get('content-length') || 0) <= 1024) body = await request.json();
  } catch {
    body = null;
  }
  const target = body?.id;
  if (typeof target !== 'string' || !UUID_RE.test(target) || target === who.id) return fail('bad_id');
  const reporter = (await peppered(env, 'reporter:' + who.id)).slice(0, 40);
  const [count] = await env.DB.batch([
    bumpStmt(env, 'reports:' + reporter, DAY),
    env.DB.prepare('INSERT OR IGNORE INTO reports (target, reporter_hash, created) VALUES (?, ?, ?)').bind(
      target,
      reporter,
      now(),
    ),
  ]);
  if ((count.results?.[0]?.count || 0) > LIMIT_PER_DAY) {
    // تجاوز الحد: منشيل البلاغ الأخير (ما بينحسب)
    await env.DB.prepare('DELETE FROM reports WHERE target = ? AND reporter_hash = ? AND created >= ?')
      .bind(target, reporter, now() - 5)
      .run();
    return fail('too_many_requests', 429);
  }
  return json({ ok: true });
}
