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

const MAX_ONE_TIME = 200; // أكتر شي مخزّن لكل حساب
const MAX_UPLOAD = 100; // بالطلب الواحد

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

  // نفس الشخص ما بيقدر يخلّص مفاتيح حدا: ٣ طلبات بالدقيقة لكل (طالب، مطلوب)
  if (env.KEYPAIR_LIMIT) {
    try {
      const { success } = await env.KEYPAIR_LIMIT.limit({ key: await sha256(`pair:${me.id}:${acc.id}`) });
      if (!success) return fail('too_many_requests', 429);
    } catch {
      // منكمّل
    }
  }

  const db = env.DB;
  const [signed, kyberOne, oneTime, kyberLast] = await db.batch([
    db
      .prepare('SELECT key_id, public_key, signature FROM signed_prekeys WHERE account_id = ?')
      .bind(acc.id),
    // Kyber لمرة وحدة إذا في (بينعطى وبينمسح بنفس الخطوة)، وإلا الاحتياطي (last_resort)
    db
      .prepare(
        `DELETE FROM kyber_prekeys WHERE rowid = (
           SELECT rowid FROM kyber_prekeys WHERE account_id = ? AND last_resort = 0 ORDER BY key_id LIMIT 1
         ) RETURNING key_id, public_key, signature, last_resort`,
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
    db
      .prepare(
        'SELECT key_id, public_key, signature, last_resort FROM kyber_prekeys WHERE account_id = ? AND last_resort = 1 LIMIT 1',
      )
      .bind(acc.id),
  ]);

  const s = signed.results?.[0];
  const k = kyberOne.results?.[0] || kyberLast.results?.[0];
  if (!s || !k) return fail('not_on_rasil', 404);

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

// ───────────── تعبئة المفاتيح وتدويرها (السيرفر 0.10.0) ─────────────

function unb64(str, max = 4096) {
  if (typeof str !== 'string' || str.length === 0 || str.length > max) return null;
  if (!/^[A-Za-z0-9+/_-]+={0,2}$/.test(str)) return null;
  try {
    const bin = atob(str.replace(/-/g, '+').replace(/_/g, '/'));
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}
const isKeyId = (n) => Number.isInteger(n) && n >= 0 && n <= 0xffffff;
const ecKey = (s) => {
  const k = unb64(s);
  return k && k.length === 33 && k[0] === 0x05 ? k : null;
};
const sig = (s) => {
  const k = unb64(s);
  return k && k.length === 64 ? k : null;
};
const kyberKey = (s) => {
  const k = unb64(s);
  return k && k.length === 1569 ? k : null;
};

async function readSmall(request, max) {
  if (Number(request.headers.get('content-length') || 0) > max) return null;
  try {
    const buf = await request.arrayBuffer();
    if (buf.byteLength > max) return null;
    return buf.byteLength ? JSON.parse(new TextDecoder().decode(buf)) : {};
  } catch {
    return null;
  }
}

async function keysAllowed(env, me) {
  if (!env.KEYS_LIMIT) return true;
  try {
    const { success } = await env.KEYS_LIMIT.limit({ key: await sha256('keys:' + me.id) });
    return success;
  } catch {
    return true;
  }
}

/**
 * POST /v1/keys/status  {}  ← {ok, one_time, kyber_one_time, signed_id}
 * الموبايل بيسأل مرة كل كم يوم: إذا المفاتيح لمرة وحدة قلّت، بيرفع غيرها.
 * الكلفة: قراءة الحساب ودفعة من ٣ قراءات.
 */
export async function keysStatus(request, env) {
  const me = await authenticate(request, env);
  if (!me) return fail('unauthorized', 401);
  if (!(await keysAllowed(env, me))) return fail('too_many_requests', 429);
  const db = env.DB;
  const [one, ky, signed] = await db.batch([
    db.prepare('SELECT COUNT(*) AS n FROM one_time_prekeys WHERE account_id = ?').bind(me.id),
    db.prepare('SELECT COUNT(*) AS n FROM kyber_prekeys WHERE account_id = ? AND last_resort = 0').bind(me.id),
    db.prepare('SELECT key_id FROM signed_prekeys WHERE account_id = ?').bind(me.id),
  ]);
  return json({
    ok: true,
    one_time: one.results?.[0]?.n || 0,
    kyber_one_time: ky.results?.[0]?.n || 0,
    signed_id: signed.results?.[0]?.key_id ?? null,
  });
}

/**
 * POST /v1/keys/upload
 * {one_time_prekeys?: [{id, public_key}] (لحد ١٠٠), signed_prekey?: {id, public_key, signature}}
 * بيضيف مفاتيح لمرة وحدة (لحد ٢٠٠ مخزّن)، وبيبدّل المفتاح الموقّع (تدوير).
 * التوقيع بيتفحص عند الطرف التاني (libsignal بيرفض أي مفتاح توقيعه غلط).
 */
export async function keysUpload(request, env) {
  const me = await authenticate(request, env);
  if (!me) return fail('unauthorized', 401);
  if (!(await keysAllowed(env, me))) return fail('too_many_requests', 429);
  const body = await readSmall(request, 32 * 1024);
  if (!body || typeof body !== 'object') return fail('bad_request');

  const list = body.one_time_prekeys ?? [];
  if (!Array.isArray(list) || list.length > MAX_UPLOAD) return fail('bad_prekeys');
  const seen = new Set();
  const oneTime = [];
  for (const p of list) {
    const key = p && ecKey(p.public_key);
    if (!key || !isKeyId(p.id) || seen.has(p.id)) return fail('bad_prekeys');
    seen.add(p.id);
    oneTime.push({ id: p.id, key });
  }
  let signed = null;
  if (body.signed_prekey !== undefined) {
    const sp = body.signed_prekey;
    signed = sp && { id: sp.id, key: ecKey(sp.public_key), sig: sig(sp.signature) };
    if (!signed || !isKeyId(signed.id) || !signed.key || !signed.sig) return fail('bad_signed_prekey');
  }
  if (!signed && oneTime.length === 0) return fail('nothing');

  const db = env.DB;
  const steps = [];
  if (signed) {
    steps.push(
      db
        .prepare(
          'INSERT OR REPLACE INTO signed_prekeys (account_id, key_id, public_key, signature) VALUES (?, ?, ?, ?)',
        )
        .bind(me.id, signed.id, signed.key.buffer, signed.sig.buffer),
    );
  }
  if (oneTime.length) {
    const have = await db
      .prepare('SELECT COUNT(*) AS n FROM one_time_prekeys WHERE account_id = ?')
      .bind(me.id)
      .first();
    const room = Math.max(0, MAX_ONE_TIME - (have?.n || 0));
    for (const k of oneTime.slice(0, room)) {
      steps.push(
        db
          .prepare('INSERT OR IGNORE INTO one_time_prekeys (account_id, key_id, public_key) VALUES (?, ?, ?)')
          .bind(me.id, k.id, k.key.buffer),
      );
    }
  }
  if (steps.length) await db.batch(steps);
  return json({ ok: true });
}
