// جلب مفاتيح شخص لنبلّش محادثة مشفّرة معه (المرحلة ١.٦أ).
//
// POST /v1/keys/bundle   {phone} أو {id}   مع Authorization: Basic ...
// {id} (١.٦ب): لما الموبايل ما بيقدر يفك رسالة من حساب منعرفه (واحد منا رجع سجّل)،
// بيجيب مفاتيحه برقم حسابه ليعمل جلسة جديدة ويطلب إعادة الرسائل. ما بيرجّع رقم الهاتف.
// بيرجّع: رقم حسابه، ومفاتيحه العامة (الهوية، الموقّع، Kyber، وواحد لمرة وحدة).
// إذا الرقم مو على رَسيل: 404 not_on_rasil.
//
// القاعدة الذهبية:
// 1. الأمان: بس لحساب مسجّل. المفتاح «لمرة وحدة» بينعطى مرة وحدة وبينمسح.
//    ما منقول إذا الرقم محظور (بيبين متل «مو على رَسيل»).
// 2. عدم الكسر: حد ٣٠ طلب بالدقيقة لكل حساب (بالذاكرة)، حتى ما حدا يفحص أرقام
//    الناس بالجملة أو يخلّص مفاتيح حدا.
// 3. الاستهلاك: الموبايل بيطلب هاد مرة وحدة بس لكل شخص (أول محادثة)، وبعدها
//    بيحفظ الجلسة عنده. الكلفة: طلب واحد، قراءة الحساب، وبعدها دفعة وحدة
//    (٣ قراءات وكتابة وحدة).

import { authenticate } from './account.js';
import { fail, json, normalizePhone, sha256 } from './register.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

function b64(buf) {
  const bytes = new Uint8Array(buf);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

export async function keysBundle(request, env) {
  const me = await authenticate(request, env);
  if (!me) return fail('unauthorized', 401);

  if (env.KEYS_LIMIT) {
    try {
      const { success } = await env.KEYS_LIMIT.limit({ key: await sha256('keys:' + me.id) });
      if (!success) return fail('too_many_requests', 429);
    } catch {
      // منكمّل
    }
  }

  let body = null;
  try {
    if (Number(request.headers.get('content-length') || 0) <= 1024) body = await request.json();
  } catch {
    body = null;
  }
  let acc;
  if (typeof body?.id === 'string') {
    if (!UUID_RE.test(body.id)) return fail('bad_id');
    if (body.id === me.id) return fail('self');
    acc = await env.DB.prepare('SELECT id, registration_id, identity_key, banned FROM accounts WHERE id = ?')
      .bind(body.id)
      .first();
  } else {
    const phone = normalizePhone(body?.phone);
    if (!phone) return fail('bad_phone');
    if (phone === me.phone) return fail('self');
    acc = await env.DB.prepare('SELECT id, registration_id, identity_key, banned FROM accounts WHERE phone = ?')
      .bind(phone)
      .first();
  }
  if (!acc || acc.banned) return fail('not_on_rasil', 404);

  const db = env.DB;
  const [signed, kyber, oneTime] = await db.batch([
    db
      .prepare('SELECT key_id, public_key, signature FROM signed_prekeys WHERE account_id = ?')
      .bind(acc.id),
    // Kyber لمرة وحدة إذا في، وإلا الاحتياطي (last_resort)
    db
      .prepare(
        `SELECT key_id, public_key, signature, last_resort FROM kyber_prekeys
         WHERE account_id = ? ORDER BY last_resort ASC, key_id ASC LIMIT 1`,
      )
      .bind(acc.id),
    // المفتاح لمرة وحدة: منعطيه ومنمسحه بنفس الخطوة
    db
      .prepare(
        `DELETE FROM one_time_prekeys WHERE rowid = (
           SELECT rowid FROM one_time_prekeys WHERE account_id = ? ORDER BY key_id LIMIT 1
         ) RETURNING key_id, public_key`,
      )
      .bind(acc.id),
  ]);

  const s = signed.results?.[0];
  const k = kyber.results?.[0];
  if (!s || !k) return fail('not_on_rasil', 404);

  // Kyber لمرة وحدة (مو الاحتياطي) كمان بينمسح بعد ما ينعطى
  if (!k.last_resort) {
    await db
      .prepare('DELETE FROM kyber_prekeys WHERE account_id = ? AND key_id = ?')
      .bind(acc.id, k.key_id)
      .run();
  }

  const o = oneTime.results?.[0];
  return json({
    ok: true,
    account_id: acc.id,
    registration_id: acc.registration_id,
    device_id: 1,
    identity_key: b64(acc.identity_key),
    signed_prekey: { id: s.key_id, public_key: b64(s.public_key), signature: b64(s.signature) },
    kyber_prekey: { id: k.key_id, public_key: b64(k.public_key), signature: b64(k.signature) },
    one_time_prekey: o ? { id: o.key_id, public_key: b64(o.public_key) } : null,
  });
}
