// سحب الرسائل بعد «تنبيه فاضي» (المرحلة ١.٧).
//
// POST /v1/inbox   مع  Authorization: Basic base64(account_id:auth_secret)
//   الطلب:  {ack: [ids], send: [{id, to, body, push}]}
//           ack: يلي استلمتهن وحفظتهن (منمسحهن من الصندوق)
//           send: رسائل من الخلفية (علامة «وصلت» غالباً)، ٥ بالكتير
//   الجواب: {ok, msgs: [{seq, id, from, body}], more, sent: [{id, ok, error}], gp: [مجموعات فيها جديد]}
//
// الموبايل بيصحى من الإشعار وما في اتصال دايم (التطبيق مسكّر)،
// فبيسحب رسائله بطلبين عادة: واحد بيجيب، وواحد بيقول «استلمت».
//
// القاعدة الذهبية:
// 1. الأمان: كلمة سر الجهاز لازم، وكل حساب بيوصل لصندوقه بس.
// 2. عدم الكسر: حد ٣٠ سحبة بالدقيقة لكل حساب، وحجم الطلب محدود.
// 3. الاستهلاك: لكل طلب قراءة وحدة من D1 (التأكد من الحساب) وطلب لصندوقه.

import { authenticate } from './account.js';
import { fail, json } from './register.js';

const MAX_BODY = 512 * 1024; // ٥ رسائل × ٩٦ كيلو بالكتير

export async function inboxPull(request, env) {
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);

  if (env.INBOX_LIMIT) {
    try {
      const { success } = await env.INBOX_LIMIT.limit({ key: 'inbox:' + who.id });
      if (!success) return fail('too_many_requests', 429);
    } catch {
      // منكمّل
    }
  }

  if (Number(request.headers.get('content-length') || 0) > MAX_BODY) return fail('too_big', 413);
  const buf = await request.arrayBuffer();
  if (buf.byteLength > MAX_BODY) return fail('too_big', 413);
  const text = new TextDecoder().decode(buf);
  let ack = [];
  let send = [];
  let calls = [];
  if (text) {
    try {
      const body = JSON.parse(text);
      if (Array.isArray(body?.ack)) {
        ack = body.ack.filter((x) => typeof x === 'string' && x.length <= 64).slice(0, 500);
      }
      if (Array.isArray(body?.call)) {
        calls = body.call.filter((x) => x && typeof x === 'object').slice(0, 3);
      }
      if (Array.isArray(body?.send)) {
        send = body.send.filter((x) => x && typeof x === 'object').slice(0, 5);
      }
    } catch {
      return fail('bad_json', 400);
    }
  }

  const box = env.MAILBOX.get(env.MAILBOX.idFromName(who.id));
  const r = await box.pull(ack, who.id, send, calls);
  return json({ ok: true, msgs: r.msgs, more: r.more, sent: r.sent, ring: r.ring, gp: r.gp || [] });
}
