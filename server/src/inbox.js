// سحب الرسائل بعد «تنبيه فاضي» (المرحلة ١.٧).
//
// POST /v1/inbox   مع  Authorization: Basic base64(account_id:auth_secret)
//   الطلب:  {ack: [ids]}           يلي استلمتهن وحفظتهن (منمسحهن من الصندوق)
//   الجواب: {ok, msgs: [{seq, id, from, body}], more}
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

const MAX_BODY = 32 * 1024;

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

  const text = await request.text();
  if (text.length > MAX_BODY) return fail('too_big', 413);
  let ack = [];
  if (text) {
    try {
      const body = JSON.parse(text);
      if (Array.isArray(body?.ack)) {
        ack = body.ack.filter((x) => typeof x === 'string' && x.length <= 64).slice(0, 500);
      }
    } catch {
      return fail('bad_json', 400);
    }
  }

  const box = env.MAILBOX.get(env.MAILBOX.idFromName(who.id));
  const r = await box.pull(ack);
  return json({ ok: true, msgs: r.msgs, more: r.more });
}
