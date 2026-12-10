// عمل الحساب ورفع المفاتيح العامة (المرحلة ١.٤).
//
// بعد ما الرقم يتأكد (١.٣)، الموبايل معه «تذكرة تسجيل» صالحة ساعة.
// الموبايل بيولّد مفاتيحه بـ libsignal، وبيبعت العامة منها بس مع التذكرة.
// المفاتيح الخاصة ما بتطلع من الموبايل أبداً.
//
// كمان الموبايل بيولّد «كلمة سر الجهاز» (٣٢ بايت عشوائية) وبيبعتها مرة وحدة هون.
// السيرفر بيخزّنها hash بس، وبتنستعمل بعدين ليثبت الموبايل إنو هو صاحب الحساب.
//
// القاعدة الذهبية:
// 1. الأمان: التذكرة بتنستعمل مرة وحدة، وكل مفتاح بينفحص شكله وحجمه.
// 2. عدم الكسر: حد عنوان الشبكة، وحد ٣ مرات عمل حساب لنفس الرقم باليوم، وحجم الطلب محدود.
// 3. الاستهلاك: الفحص الرخيص أول (الشكل)، وبعدين ٣ قراءات، وبعدين كل الكتابة بدفعة وحدة.
//    كلفة الضغطة: طلب واحد، ٣ قراءات، وحوالي ٢٦ كتابة (مع ٢٠ مفتاح لمرة وحدة).

import {
  DAY,
  TICKET_TTL,
  bump,
  fail,
  ipAllowed,
  json,
  now,
  phoneKey,
  safeEqual,
  sha256,
} from './register.js';

const LIMIT_CREATES_PER_PHONE = 3; // عمل/إعادة عمل حساب لنفس الرقم باليوم
const MAX_ONE_TIME_PREKEYS = 100;
const MAX_BODY = 32 * 1024;

// أحجام مفاتيح libsignal (بالبايت، مع بايت النوع بالأول)
const EC_KEY_LEN = 33; // Curve25519: 0x05 + 32
const EC_TYPE = 0x05;
const SIG_LEN = 64;
const KYBER_KEY_LEN = 1569; // Kyber1024: بايت النوع + 1568

// ───────────── أدوات الفحص ─────────────

/** بيفك base64 (عادي أو للروابط). بيرجّع null إذا مو صالح. */
function unb64(s) {
  if (typeof s !== 'string' || s.length === 0 || s.length > 4096) return null;
  if (!/^[A-Za-z0-9+/_-]+={0,2}$/.test(s)) return null;
  try {
    const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/'));
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

const isKeyId = (n) => Number.isInteger(n) && n >= 0 && n <= 0xffffff;

function ecKey(s) {
  const k = unb64(s);
  return k && k.length === EC_KEY_LEN && k[0] === EC_TYPE ? k : null;
}

function signature(s) {
  const k = unb64(s);
  return k && k.length === SIG_LEN ? k : null;
}

function kyberKey(s) {
  const k = unb64(s);
  return k && k.length === KYBER_KEY_LEN ? k : null;
}

async function readBody(request) {
  const len = Number(request.headers.get('content-length') || 0);
  if (len > MAX_BODY) return null;
  try {
    const buf = await request.arrayBuffer();
    if (buf.byteLength > MAX_BODY) return null;
    return JSON.parse(new TextDecoder().decode(buf));
  } catch {
    return null;
  }
}

/** بيفحص كل الطلب بدون ما يلمس قاعدة البيانات. بيرجّع {error} أو المفاتيح جاهزة. */
export function parseCreate(body) {
  if (!body || typeof body !== 'object') return { error: 'bad_request' };

  const ticket = body.ticket;
  if (typeof ticket !== 'string' || !/^[A-Za-z0-9_-]{40,64}$/.test(ticket)) {
    return { error: 'bad_ticket' };
  }
  const secret = body.auth_secret;
  if (typeof secret !== 'string' || !/^[A-Za-z0-9_-]{43,64}$/.test(secret)) {
    return { error: 'bad_secret' };
  }
  const regId = body.registration_id;
  if (!Number.isInteger(regId) || regId < 1 || regId > 16380) return { error: 'bad_registration_id' };

  const identity = ecKey(body.identity_key);
  if (!identity) return { error: 'bad_identity_key' };

  const sp = body.signed_prekey;
  const signed = sp && {
    id: sp.id,
    key: ecKey(sp.public_key),
    sig: signature(sp.signature),
  };
  if (!signed || !isKeyId(signed.id) || !signed.key || !signed.sig) return { error: 'bad_signed_prekey' };

  const kp = body.kyber_last_resort;
  const kyber = kp && {
    id: kp.id,
    key: kyberKey(kp.public_key),
    sig: signature(kp.signature),
  };
  if (!kyber || !isKeyId(kyber.id) || !kyber.key || !kyber.sig) return { error: 'bad_kyber_prekey' };

  const list = body.one_time_prekeys ?? [];
  if (!Array.isArray(list) || list.length > MAX_ONE_TIME_PREKEYS) return { error: 'bad_prekeys' };
  const seen = new Set();
  const oneTime = [];
  for (const p of list) {
    const key = p && ecKey(p.public_key);
    if (!key || !isKeyId(p.id) || seen.has(p.id)) return { error: 'bad_prekeys' };
    seen.add(p.id);
    oneTime.push({ id: p.id, key });
  }

  return { ticket, secret, regId, identity, signed, kyber, oneTime };
}

// ───────────── عمل الحساب ─────────────

/**
 * POST /v1/account/create
 * {
 *   ticket, auth_secret, registration_id, identity_key,
 *   signed_prekey: {id, public_key, signature},
 *   kyber_last_resort: {id, public_key, signature},
 *   one_time_prekeys: [{id, public_key}, ...]   // لحد ١٠٠
 * }
 * المفاتيح base64. إذا الرقم إلو حساب من قبل (موبايل جديد أو إعادة تثبيت):
 * المفاتيح القديمة بتنمسح وبتنحط الجديدة، والرسائل الناطرة بتنمسح (ما عاد حدا بيقدر يفكها).
 */
export async function accountCreate(request, env) {
  if (!(await ipAllowed(env, request))) return fail('too_many_requests', 429);

  const p = parseCreate(await readBody(request));
  if (p.error) return fail(p.error);

  // ١) التذكرة: لازم تكون صالحة (قراءة وحدة بالفهرس)
  const ticketHash = await sha256('ticket:' + p.ticket);
  const s = await env.DB.prepare(
    'SELECT id, phone, verified_at FROM verify_sessions WHERE ticket_hash = ?',
  )
    .bind(ticketHash)
    .first();
  if (!s || !s.verified_at || s.verified_at + TICKET_TTL < now()) return fail('ticket_expired', 410);
  const phone = s.phone;

  // ٢) حد عمل الحساب لنفس الرقم باليوم (بيزيد ويتفحّص بخطوة وحدة)
  const creates = await bump(env, await phoneKey(env, 'create', phone), DAY);
  if (creates > LIMIT_CREATES_PER_PHONE) return fail('create_limit', 429, { retry_after: DAY });

  // ٣) الحساب القديم (إذا في)
  const old = await env.DB.prepare('SELECT id, banned FROM accounts WHERE phone = ?')
    .bind(phone)
    .first();
  if (old?.banned) return fail('banned', 403);

  // ٤) منستهلك التذكرة قبل أي كتابة (مرة وحدة بس، حتى لو وصل طلبين سوا)
  const claimed = await env.DB.prepare(
    'DELETE FROM verify_sessions WHERE id = ? AND ticket_hash = ? RETURNING id',
  )
    .bind(s.id, ticketHash)
    .first();
  if (!claimed) return fail('ticket_expired', 410);

  // ٥) كل الكتابة بدفعة وحدة (يا بتنجح كلها يا ولا شي)
  const t = now();
  const today = new Date(t * 1000).toISOString().slice(0, 10);
  const accountId = old?.id || crypto.randomUUID();
  const authHash = await sha256('auth:' + p.secret);
  const db = env.DB;
  const steps = [];

  if (old) {
    steps.push(
      db
        .prepare(
          `UPDATE accounts SET registration_id = ?, identity_key = ?, auth_hash = ?,
           push_token = NULL, created_at = ?, last_seen_day = ? WHERE id = ?`,
        )
        .bind(p.regId, p.identity.buffer, authHash, t, today, accountId),
      db.prepare('DELETE FROM signed_prekeys WHERE account_id = ?').bind(accountId),
      db.prepare('DELETE FROM kyber_prekeys WHERE account_id = ?').bind(accountId),
      db.prepare('DELETE FROM one_time_prekeys WHERE account_id = ?').bind(accountId),
    );
  } else {
    steps.push(
      db
        .prepare(
          `INSERT INTO accounts (id, phone, registration_id, identity_key, auth_hash, created_at, last_seen_day)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
        )
        .bind(accountId, phone, p.regId, p.identity.buffer, authHash, t, today),
      db
        .prepare(
          `INSERT INTO stats_daily (day, signups) VALUES (?, 1)
           ON CONFLICT(day) DO UPDATE SET signups = signups + 1`,
        )
        .bind(today),
    );
  }

  steps.push(
    db
      .prepare('INSERT INTO signed_prekeys (account_id, key_id, public_key, signature) VALUES (?, ?, ?, ?)')
      .bind(accountId, p.signed.id, p.signed.key.buffer, p.signed.sig.buffer),
    db
      .prepare(
        'INSERT INTO kyber_prekeys (account_id, key_id, public_key, signature, last_resort) VALUES (?, ?, ?, ?, 1)',
      )
      .bind(accountId, p.kyber.id, p.kyber.key.buffer, p.kyber.sig.buffer),
    ...p.oneTime.map((k) =>
      db
        .prepare('INSERT INTO one_time_prekeys (account_id, key_id, public_key) VALUES (?, ?, ?)')
        .bind(accountId, k.id, k.key.buffer),
    ),
  );

  await db.batch(steps);

  forgetAuth(accountId);

  // ٦) موبايل جديد لنفس الرقم: الرسائل الناطرة انبعتت للمفاتيح القديمة، فمنمسحها،
  // ومنسكّر اتصال الموبايل القديم ومنشيل رمز إشعاراته وجهات اتصاله (الجديد بيبعتهن من جديد).
  if (old) {
    try {
      await env.MAILBOX.get(env.MAILBOX.idFromName(accountId)).reset('reregister', authHash);
    } catch {
      // مو مشكلة: الرسائل بتنمسح لحالها بعد ٣٠ يوم، والاتصال القديم ما عاد بيقدر يرجع يتصل
    }
  }

  return json({ ok: true, account_id: accountId, phone, existing: !!old });
}

// ───────────── التأكد من هوية الموبايل ─────────────
//
// ذاكرة صغيرة بكل نسخة من السيرفر: الحساب يلي تأكدنا منه ما منرجع نقرا القاعدة
// لمدة دقيقة (أغلب الطلبات بتيجي ورا بعض: سحب، تنزيل، مسح). الحظر وإعادة التسجيل
// والحذف بيمسحوه فوراً بنفس النسخة، وبالنسخ التانية بيخلص لحاله خلال دقيقة.
// ومحاولات الدخول الغلط لكل عنوان شبكة محدودة: بعد ٢٠ غلطة بالدقيقة منرفض بدون ما نقرا القاعدة.

const AUTH_TTL_MS = 60 * 1000;
const AUTH_CACHE_MAX = 5000;
const authCache = new Map(); // id → {hash, phone, exp}
const badIps = new Map(); // hash العنوان → لأيمتى ممنوع

export function forgetAuth(id) {
  authCache.delete(id);
}

async function ipKey(request) {
  return sha256('authip:' + (request.headers.get('cf-connecting-ip') || 'unknown'));
}

async function noteFailure(request, env) {
  if (!env.AUTH_FAIL_LIMIT) return;
  try {
    const key = await ipKey(request);
    const { success } = await env.AUTH_FAIL_LIMIT.limit({ key });
    if (!success) {
      if (badIps.size > AUTH_CACHE_MAX) badIps.clear();
      badIps.set(key, Date.now() + 60 * 1000);
    }
  } catch {
    // منكمّل
  }
}

/**
 * بيتأكد من هوية الموبايل بالطلبات الجاية (١.٥ وبعد):
 * Authorization: Basic base64(account_id:auth_secret)
 * بيرجّع {id, phone} أو null.
 */
export async function authenticate(request, env) {
  const h = request.headers.get('authorization') || '';
  const m = /^Basic ([A-Za-z0-9+/=]{20,200})$/.exec(h);
  if (!m) return null;
  let id, secret;
  try {
    [id, secret] = atob(m[1]).split(':');
  } catch {
    return null;
  }
  if (!/^[0-9a-f-]{36}$/.test(id || '') || !/^[A-Za-z0-9_-]{43,64}$/.test(secret || '')) return null;
  const given = await sha256('auth:' + secret);

  const c = authCache.get(id);
  if (c && c.exp > Date.now()) {
    if (safeEqual(given, c.hash)) return { id, phone: c.phone, hash: c.hash };
    // ممكن الحساب انعمل من جديد بنسخة تانية: منرجع نقرا القاعدة
  }

  if (badIps.size > 0) {
    const until = badIps.get(await ipKey(request));
    if (until && until > Date.now()) return null;
  }

  const row = await env.DB.prepare('SELECT id, phone, auth_hash, banned FROM accounts WHERE id = ?')
    .bind(id)
    .first();
  if (!row || row.banned || !row.auth_hash || !safeEqual(given, row.auth_hash)) {
    await noteFailure(request, env);
    return null;
  }
  if (authCache.size >= AUTH_CACHE_MAX) authCache.clear();
  authCache.set(id, { hash: row.auth_hash, phone: row.phone, exp: Date.now() + AUTH_TTL_MS });
  return { id: row.id, phone: row.phone, hash: row.auth_hash };
}

// ───────────── حذف الحساب ─────────────

/**
 * POST /v1/account/delete   {}   مع Authorization: Basic ...
 * بيمسح الحساب ومفاتيحه العامة من القاعدة، وكل شي بصندوقه (رسائل، جهات اتصال، رمز إشعارات)،
 * وبيسكّر اتصاله. الرقم بيصير حر (بيقدر يسجّل من جديد).
 * الكلفة: قراءة وحدة (التأكد)، ٥ كتابات بدفعة وحدة، وطلب للصندوق.
 */
export async function accountDelete(request, env) {
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);
  const db = env.DB;
  await db.batch([
    db.prepare('DELETE FROM one_time_prekeys WHERE account_id = ?').bind(who.id),
    db.prepare('DELETE FROM kyber_prekeys WHERE account_id = ?').bind(who.id),
    db.prepare('DELETE FROM signed_prekeys WHERE account_id = ?').bind(who.id),
    db.prepare('DELETE FROM accounts WHERE id = ? AND banned = 0').bind(who.id),
  ]);
  forgetAuth(who.id);
  try {
    await env.MAILBOX.get(env.MAILBOX.idFromName(who.id)).reset('delete');
  } catch {
    // الحساب انمسح: الصندوق ما عاد بيقبل رسائل (بيسأل القاعدة)، والباقي بينمسح لحاله
  }
  return json({ ok: true });
}
