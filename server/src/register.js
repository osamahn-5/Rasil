// التسجيل الحقيقي عبر بوت تيليغرام (المرحلة ١.٣).
//
// الطريقة:
// 1. التطبيق بيبعت الرقم ← منرجّعله رابط للبوت فيه رمز جلسة.
// 2. المستخدم بيفتح البوت وبيضغط «مشاركة رقمي» (زر تيليغرام الرسمي).
// 3. منتأكد إنو الرقم يلي شاركه هو رقمه هو (مو جهة اتصال لغيره)، وإنو نفس الرقم يلي كتبه.
// 4. البوت بيبعت رمز من ٦ أرقام ← المستخدم بيكتبه بالتطبيق.
//
// الأسرار (بـ Cloudflare Secrets، مو بالكود):
//   TELEGRAM_BOT_TOKEN  توكن البوت من @BotFather
// السر يلي بيتأكد إنو الطلبات جاية من تيليغرام بيتولّد من التوكن نفسه، فما في سر تاني.
//
// كل النصوص يلي بتوصل للمستخدم بالفصحى.

const BOT_USERNAME = 'RasilVerifyBot';
const WEBHOOK_PATH = '/tg/webhook';

const SESSION_TTL = 15 * 60; // الجلسة صالحة ربع ساعة لحد ما يشارك رقمه
const CODE_TTL = 10 * 60; // الرمز صالح ١٠ دقايق
export const TICKET_TTL = 60 * 60; // تذكرة التسجيل صالحة ساعة

// حدود المحاولات (من brief.md)
const LIMIT_PHONES_PER_DEVICE = 3; // أرقام مختلفة لكل موبايل خلال ٢٤ ساعة
const LIMIT_CODES_PER_PHONE_DEVICE = 3; // طلبات رمز لكل (رقم + موبايل) بالساعة
const LIMIT_CODES_PER_PHONE = 10; // طلبات رمز لكل رقم بالساعة من كل الموبايلات (ما حدا بيقدر يحرق رقم غيره بـ ٣ طلبات)
const LIMIT_WRONG_CODES = 5; // رمز غلط، وبعدها الرقم بيتقفل ساعة
const HOUR = 3600;
export const DAY = 24 * HOUR;

// ───────────── أدوات صغيرة ─────────────

export const now = () => Math.floor(Date.now() / 1000);

export function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  });
}

export const fail = (error, status = 400, extra = {}) => json({ ok: false, error, ...extra }, status);

export function b64url(bytes) {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function randomToken(n = 24) {
  return b64url(crypto.getRandomValues(new Uint8Array(n)));
}

function hex(buf) {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function sha256(text) {
  return hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text)));
}

export async function hmac(key, text) {
  const k = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(key),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  return hex(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(text)));
}

/**
 * «ملح» السيرفر: بيتولّد من توكن البوت (ما في سر جديد لازم ينحط).
 * منستعمله بدل sha256 العادي للقيم القصيرة (الرقم، معرّف الموبايل، الرمز) لحتى
 * لو حدا شاف القاعدة ما يقدر يجرّب كل الاحتمالات ويعرفها.
 */
let pepperCache = null;
async function pepper(env) {
  const base = env.PEPPER || env.TELEGRAM_BOT_TOKEN || '';
  if (!pepperCache || pepperCache.base !== base) {
    pepperCache = { base, key: await hmac(base || 'rasil-no-secret', 'rasil-pepper-v1') };
  }
  return pepperCache.key;
}

/** hash بالملح (HMAC). */
export async function peppered(env, text) {
  return hmac(await pepper(env), text);
}

/** مفتاح عدّاد للرقم بدون ما ينكتب الرقم نفسه بالقاعدة. */
export async function phoneKey(env, prefix, phone) {
  return `${prefix}:${(await peppered(env, 'phone:' + phone)).slice(0, 32)}`;
}

/** مقارنة بدون ما يبيّن الوقت قديش الحروف متطابقة. */
export function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** رمز من ٦ أرقام، عشوائي بالتساوي. */
function sixDigits() {
  const max = 4_294_000_000; // أكبر مضاعف لمليون أصغر من 2^32
  let x;
  do {
    x = crypto.getRandomValues(new Uint32Array(1))[0];
  } while (x >= max);
  return String(x % 1_000_000).padStart(6, '0');
}

/** بيرتّب الرقم بالصيغة الدولية +963...، أو null إذا مو رقم صالح. */
export function normalizePhone(input) {
  if (typeof input !== 'string') return null;
  let s = input.trim().replace(/[\s\-().]/g, '');
  if (s.startsWith('00')) s = '+' + s.slice(2);
  if (!s.startsWith('+')) s = '+' + s;
  return /^\+[1-9]\d{7,14}$/.test(s) ? s : null;
}

async function readJson(request) {
  try {
    const len = Number(request.headers.get('content-length') || 0);
    if (len > 4096) return null;
    return await request.json();
  } catch {
    return null;
  }
}

// ───────────── حدود المحاولات (جدول rate_limits) ─────────────

export async function getLimit(env, key, windowSec) {
  const row = await env.DB.prepare('SELECT count, window_start FROM rate_limits WHERE key = ?')
    .bind(key)
    .first();
  if (!row || row.window_start + windowSec <= now()) return { count: 0, until: 0 };
  return { count: row.count, until: row.window_start + windowSec };
}

/** أمر زيادة العدّاد (بينفع لحاله أو جوّا batch). */
export function bumpStmt(env, key, windowSec) {
  return env.DB.prepare(
    `INSERT INTO rate_limits (key, count, window_start) VALUES (?1, 1, ?2)
     ON CONFLICT(key) DO UPDATE SET
       count = CASE WHEN window_start + ?3 <= ?2 THEN 1 ELSE count + 1 END,
       window_start = CASE WHEN window_start + ?3 <= ?2 THEN ?2 ELSE window_start END
     RETURNING count`,
  ).bind(key, now(), windowSec);
}

/** بيزيد العدّاد (بخطوة وحدة، فما في سباق بين طلبين). بيرجّع العدد الجديد. */
export async function bump(env, key, windowSec) {
  const row = await bumpStmt(env, key, windowSec).first();
  return row.count;
}

/** إذا الرقم مقفول (٥ رموز غلط)، بيرجّع لأيمتى. */
async function lockedUntil(env, phone) {
  const l = await getLimit(env, await phoneKey(env, 'wrong', phone), HOUR);
  return l.count >= LIMIT_WRONG_CODES ? l.until : 0;
}

/** حد عنوان الشبكة من كلاود فلير (ما منخزّن العنوان أبداً). */
export async function ipAllowed(env, request) {
  if (!env.IP_LIMIT) return true;
  try {
    const ip = request.headers.get('cf-connecting-ip') || 'unknown';
    const { success } = await env.IP_LIMIT.limit({ key: await sha256('ip:' + ip) });
    return success;
  } catch {
    return true;
  }
}

/** حد رسائل البوت لكل محادثة تيليغرام. */
async function chatAllowed(env, chatId) {
  if (!env.BOT_LIMIT) return true;
  try {
    const { success } = await env.BOT_LIMIT.limit({ key: 'chat:' + chatId });
    return success;
  } catch {
    return true;
  }
}

/** تنظيف الجلسات والعدّادات القديمة. بيشتغل مرة باليوم (Cron)، مو مع كل طلب. */
export async function cleanup(env) {
  const t = now();
  await env.DB.batch([
    env.DB.prepare('DELETE FROM verify_sessions WHERE created_at < ?').bind(t - DAY),
    env.DB.prepare('DELETE FROM rate_limits WHERE window_start < ?').bind(t - 2 * DAY),
    env.DB.prepare('DELETE FROM reports WHERE created < ?').bind(t - 90 * DAY),
  ]);
}

// ───────────── تيليغرام ─────────────

async function tg(env, method, body) {
  const res = await fetch(`https://api.telegram.org/bot${env.TELEGRAM_BOT_TOKEN}/${method}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify(body),
  });
  return res.json().catch(() => ({ ok: false }));
}

const webhookSecret = (env) => hmac(env.TELEGRAM_BOT_TOKEN, 'rasil-webhook-v1');

const say = (env, chatId, text, extra = {}) =>
  tg(env, 'sendMessage', { chat_id: chatId, text, ...extra });

const SHARE_KEYBOARD = {
  reply_markup: {
    keyboard: [[{ text: '📱 مشاركة رقمي', request_contact: true }]],
    resize_keyboard: true,
    one_time_keyboard: true,
  },
};
const NO_KEYBOARD = { reply_markup: { remove_keyboard: true } };

/** بيربط البوت بالسيرفر (مرة وحدة بعد إضافة التوكن، وبعد كل رفع). */
// أي حدا بيقدر يفتح هالرابط، فما بيعمل شي إلا إذا البوت فعلاً مش مربوط صح،
// وما بيمسح رسائل تيليغرام الناطرة أبداً.
export async function setupWebhook(request, env) {
  if (!env.TELEGRAM_BOT_TOKEN) return fail('bot_token_missing', 503);
  if (!(await ipAllowed(env, request))) return fail('too_many_requests', 429);
  const url = new URL(request.url);
  const hookUrl = `https://${url.host}${WEBHOOK_PATH}`;
  const info = await tg(env, 'getWebhookInfo', {});
  const allowed = info.result?.allowed_updates;
  const already =
    info.ok &&
    info.result?.url === hookUrl &&
    Array.isArray(allowed) &&
    allowed.length === 1 &&
    allowed[0] === 'message';
  let ok = already;
  if (!already) {
    const r = await tg(env, 'setWebhook', {
      url: hookUrl,
      secret_token: await webhookSecret(env),
      allowed_updates: ['message'],
    });
    ok = !!r.ok;
  }
  return json({ ok, webhook: ok, changed: !already }, ok ? 200 : 502);
}

/** الرسائل يلي بتجي من تيليغرام. */
export async function telegramWebhook(request, env) {
  if (!env.TELEGRAM_BOT_TOKEN) return new Response('no', { status: 503 });
  const got = request.headers.get('x-telegram-bot-api-secret-token') || '';
  if (!safeEqual(got, await webhookSecret(env))) return new Response('no', { status: 401 });

  // تيليغرام بيستنى 200 دايماً، وإلا بيرجع يبعت نفس الرسالة.
  // كل شي ما إلو قيمة منسكت عنه: ما منرد، وما منفتح قاعدة البيانات.
  const OK = new Response('ok');
  if (Number(request.headers.get('content-length') || 0) > 16 * 1024) return OK;
  const update = await request.json().catch(() => null);
  const msg = update?.message;
  if (!msg || msg.chat?.type !== 'private' || msg.from?.is_bot) return OK;
  const chatId = msg.chat.id;

  // منفهم بس شغلتين: «/start» ومشاركة الرقم. غير هيك سكوت.
  const isContact = !!msg.contact;
  const isStart = typeof msg.text === 'string' && /^\/start(\s|$)/.test(msg.text);
  if (!isContact && !isStart) return OK;

  // حد لكل محادثة: ٥ رسائل بالدقيقة، وبعدها سكوت (كلاود فلير بيعدّ بالذاكرة، ببلاش)
  if (!(await chatAllowed(env, chatId))) return OK;

  try {
    if (isContact) {
      await onContact(env, msg, chatId);
    } else {
      await onStart(env, msg.text.slice(6).trim(), chatId);
    }
  } catch (e) {
    await say(env, chatId, 'حدث خطأ مؤقت. يرجى المحاولة مرة أخرى بعد قليل.').catch(() => {});
  }
  return new Response('ok');
}

async function onStart(env, sessionId, chatId) {
  if (!/^[A-Za-z0-9_-]{16,64}$/.test(sessionId)) {
    await say(env, chatId, 'لبدء التحقق، افتح تطبيق رَسيل واكتب رقمك، ثم اضغط «فتح تيليغرام».');
    return;
  }
  const s = await env.DB.prepare(
    'SELECT id, phone, created_at, verified_at FROM verify_sessions WHERE id = ?',
  )
    .bind(sessionId)
    .first();
  if (!s || s.verified_at || s.created_at + SESSION_TTL < now()) {
    await say(env, chatId, 'انتهت صلاحية هذا الرابط. ارجع إلى التطبيق واطلب رابطاً جديداً.', NO_KEYBOARD);
    return;
  }
  await env.DB.prepare('UPDATE verify_sessions SET tg_chat_id = ? WHERE id = ?')
    .bind(chatId, s.id)
    .run();
  await say(
    env,
    chatId,
    `للتحقق من الرقم ${s.phone}\nاضغط زر «مشاركة رقمي» في الأسفل.`,
    SHARE_KEYBOARD,
  );
}

async function onContact(env, msg, chatId) {
  const c = msg.contact;
  // لازم يكون رقمه هو، مو جهة اتصال لحدا تاني
  if (!c.user_id || c.user_id !== msg.from?.id) {
    await say(env, chatId, 'يرجى مشاركة رقمك أنت عبر زر «مشاركة رقمي» فقط.', SHARE_KEYBOARD);
    return;
  }
  const s = await env.DB.prepare(
    `SELECT id, phone, created_at, code_at, code_hash FROM verify_sessions
     WHERE tg_chat_id = ? AND verified_at IS NULL
     ORDER BY created_at DESC LIMIT 1`,
  )
    .bind(chatId)
    .first();
  if (!s || s.created_at + SESSION_TTL < now()) {
    await say(env, chatId, 'لا يوجد طلب تحقق حالي. ارجع إلى التطبيق واطلب رابطاً جديداً.', NO_KEYBOARD);
    return;
  }
  // إذا انبعتله رمز ولسا صالح، ما منغيّره: نفس الرمز بيضل ١٠ دقايق
  if (s.code_at && s.code_hash && s.code_at + CODE_TTL > now()) {
    if (s.code_at + 60 > now()) return; // لسا هلأ بعتناه (سكوت)
    const mins = Math.max(1, Math.ceil((s.code_at + CODE_TTL - now()) / 60));
    await say(
      env,
      chatId,
      `أُرسل إليك رمز التحقق في رسالة سابقة هنا، وما زال صالحاً لمدة ${mins} دقيقة تقريباً.\nارجع إلى رَسيل واكتبه. إن أردت رمزاً جديداً فاضغط «إعادة الإرسال» في التطبيق.`,
      NO_KEYBOARD,
    );
    return;
  }
  const shared = normalizePhone(String(c.phone_number || ''));
  if (shared !== s.phone) {
    await say(
      env,
      chatId,
      'الرقم المرتبط بحسابك في تيليغرام لا يطابق الرقم الذي كتبته في التطبيق.\nتأكد من الرقم في التطبيق ثم أعد المحاولة.',
      NO_KEYBOARD,
    );
    return;
  }
  const until = await lockedUntil(env, s.phone);
  if (until) {
    await say(env, chatId, 'تم إيقاف التحقق لهذا الرقم مؤقتاً بسبب محاولات كثيرة. حاول بعد ساعة.', NO_KEYBOARD);
    return;
  }
  const code = sixDigits();
  await env.DB.prepare(
    'UPDATE verify_sessions SET code_hash = ?, code_at = ?, attempts = 0 WHERE id = ?',
  )
    .bind(await peppered(env, `code:${s.id}:${code}`), now(), s.id)
    .run();
  await say(
    env,
    chatId,
    `رمز التحقق في رَسيل: ${code}\n\nالرمز صالح لمدة ١٠ دقائق. لا تشاركه مع أي أحد، فرَسيل لن يطلبه منك أبداً.`,
    NO_KEYBOARD,
  );
}

// ───────────── طلبات التطبيق ─────────────

/**
 * POST /v1/register/start  { phone, device_id }
 * بيرجّع رابط البوت فيه رمز الجلسة.
 */
export async function registerStart(request, env) {
  if (!env.TELEGRAM_BOT_TOKEN) return fail('bot_not_ready', 503);
  if (!(await ipAllowed(env, request))) return fail('too_many_requests', 429);

  const body = await readJson(request);
  const phone = normalizePhone(body?.phone);
  const deviceId = typeof body?.device_id === 'string' ? body.device_id : '';
  if (!phone) return fail('bad_phone');
  if (deviceId.length < 16 || deviceId.length > 128) return fail('bad_device');

  const account = await env.DB.prepare('SELECT banned FROM accounts WHERE phone = ?')
    .bind(phone)
    .first();
  if (account?.banned) return fail('banned', 403);

  const locked = await lockedUntil(env, phone);
  if (locked) return fail('phone_locked', 429, { retry_after: locked - now() });

  const dev = (await peppered(env, 'dev:' + deviceId)).slice(0, 40);

  // نفس الرقم من نفس الموبايل وفي جلسة لسا صالحة: منرجّع نفسها (والرمز يلي وصله بيضل صالح).
  // «إعادة إرسال» (resend) بس بتعمل جلسة ورمز جديد. ما بتنحسب من حدود المحاولات.
  if (body?.resend !== true) {
    const old = await env.DB.prepare(
      `SELECT id, created_at, code_at, code_hash FROM verify_sessions
       WHERE phone = ? AND device_hash = ? AND verified_at IS NULL
       ORDER BY created_at DESC LIMIT 1`,
    )
      .bind(phone, dev)
      .first();
    const t = now();
    const alive =
      old &&
      (old.code_at
        ? old.code_hash && old.code_at + CODE_TTL > t
        : old.created_at + SESSION_TTL > t);
    if (alive) {
      return json({
        ok: true,
        session_id: old.id,
        phone,
        bot_url: `https://t.me/${BOT_USERNAME}?start=${old.id}`,
        code_sent: !!old.code_at,
        expires_in: old.code_at ? old.code_at + CODE_TTL - t : old.created_at + SESSION_TTL - t,
      });
    }
  }

  // ٣ أرقام مختلفة لكل موبايل خلال ٢٤ ساعة.
  // العدّادات بتزيد وبترجّع العدد بخطوة وحدة (طلبين سوا ما بيقدروا يعدّوا الحد).
  const pairKey = `devphone:${dev}:${(await peppered(env, 'phone:' + phone)).slice(0, 32)}`;
  const pair = await getLimit(env, pairKey, DAY);
  if (!pair.count) {
    const phones = await bump(env, `devphones:${dev}`, DAY);
    if (phones > LIMIT_PHONES_PER_DEVICE) {
      const l = await getLimit(env, `devphones:${dev}`, DAY);
      return fail('device_limit', 429, { retry_after: l.until - now() });
    }
    await bump(env, pairKey, DAY);
  }

  // ٣ طلبات رمز لكل (رقم + موبايل) بالساعة، و١٠ لكل رقم من كل الموبايلات
  const devCodesKey = `code:${dev}:${(await peppered(env, 'phone:' + phone)).slice(0, 32)}`;
  const devCodes = await bump(env, devCodesKey, HOUR);
  if (devCodes > LIMIT_CODES_PER_PHONE_DEVICE) {
    const l = await getLimit(env, devCodesKey, HOUR);
    return fail('phone_limit', 429, { retry_after: l.until - now() });
  }
  const codesKey = await phoneKey(env, 'code', phone);
  const codes = await bump(env, codesKey, HOUR);
  if (codes > LIMIT_CODES_PER_PHONE) {
    const l = await getLimit(env, codesKey, HOUR);
    return fail('phone_limit', 429, { retry_after: l.until - now() });
  }

  const id = randomToken(24); // 32 حرف، بيتسع برابط تيليغرام
  await env.DB.prepare(
    'INSERT INTO verify_sessions (id, phone, attempts, created_at, device_hash) VALUES (?, ?, 0, ?, ?)',
  )
    .bind(id, phone, now(), dev)
    .run();

  return json({
    ok: true,
    session_id: id,
    phone,
    bot_url: `https://t.me/${BOT_USERNAME}?start=${id}`,
    code_sent: false,
    expires_in: SESSION_TTL,
  });
}

/**
 * POST /v1/register/verify  { session_id, code }
 * إذا الرمز صح، بيرجّع تذكرة التسجيل (بتنستعمل بـ ١.٤ لعمل الحساب ورفع المفاتيح).
 */
export async function registerVerify(request, env) {
  if (!(await ipAllowed(env, request))) return fail('too_many_requests', 429);

  const body = await readJson(request);
  const sid = typeof body?.session_id === 'string' ? body.session_id : '';
  const code = typeof body?.code === 'string' ? body.code.trim() : '';
  if (!/^[A-Za-z0-9_-]{16,64}$/.test(sid)) return fail('bad_session');
  if (!/^\d{6}$/.test(code)) return fail('bad_code');

  const s = await env.DB.prepare(
    'SELECT id, phone, code_hash, code_at, attempts, verified_at FROM verify_sessions WHERE id = ?',
  )
    .bind(sid)
    .first();
  if (!s || s.verified_at) return fail('session_expired', 410);
  const locked = await lockedUntil(env, s.phone);
  if (locked) return fail('phone_locked', 429, { retry_after: locked - now() });

  if (!s.code_hash) return fail('code_not_sent', 409);

  if (s.code_at + CODE_TTL < now()) return fail('code_expired', 410);

  // الرموز يلي انبعتت قبل التحديث كانت sha256 عادي: منقبلها كمان لحد ما تنتهي (١٠ دقايق)
  const ok =
    safeEqual(await peppered(env, `code:${s.id}:${code}`), s.code_hash) ||
    safeEqual(await sha256(`${s.id}:${code}`), s.code_hash);
  if (!ok) {
    const wrong = await bump(env, await phoneKey(env, 'wrong', s.phone), HOUR);
    await env.DB.prepare('UPDATE verify_sessions SET attempts = attempts + 1 WHERE id = ?')
      .bind(s.id)
      .run();
    const left = Math.max(0, LIMIT_WRONG_CODES - wrong);
    if (left === 0) {
      // انقفل: منمسح الرمز كمان
      await env.DB.prepare('UPDATE verify_sessions SET code_hash = NULL WHERE id = ?')
        .bind(s.id)
        .run();
      return fail('phone_locked', 429, { retry_after: HOUR });
    }
    return fail('wrong_code', 400, { attempts_left: left });
  }

  const ticket = randomToken(32);
  await env.DB.prepare(
    `UPDATE verify_sessions
     SET verified_at = ?, ticket_hash = ?, code_hash = NULL, tg_chat_id = NULL
     WHERE id = ?`,
  )
    .bind(now(), await sha256('ticket:' + ticket), s.id)
    .run();
  await env.DB.prepare('DELETE FROM rate_limits WHERE key = ?')
    .bind(await phoneKey(env, 'wrong', s.phone))
    .run();

  const existing = await env.DB.prepare('SELECT 1 AS x FROM accounts WHERE phone = ?')
    .bind(s.phone)
    .first();

  return json({
    ok: true,
    phone: s.phone,
    ticket,
    ticket_expires_in: TICKET_TTL,
    existing_account: !!existing,
  });
}
