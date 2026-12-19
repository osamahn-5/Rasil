// الدفعة ٢: الصور والفيديو والرسائل الصوتية (السيرفر 0.8.0).
//
// متل سيغنال:
// 1. الموبايل بيضغط الملف، وبيشفّره بمفتاح جديد خاص فيه (AES-256 + HMAC-SHA256).
// 2. بيرفعه هون وهو مشفّر (PUT). السيرفر ما بيشوف غير بايتات مقفولة.
// 3. المفتاح بيروح للطرف التاني جوّا رسالة مشفّرة عادية (مش من هون).
// 4. الطرف التاني بينزّله (GET)، بيفكّه عنده، وبيمسحه من هون (DELETE).
//    إذا ما حدا نزّله، R2 بيمسحه لحاله بعد ٣٠ يوم (قاعدة بالمخزن نفسه).
//
// PUT    /v1/media/{id}?to={account}   الجسم: الملف المشفّر (١٠٠ ميغا بالكتير)
// GET    /v1/media/{id}                بس للمرسل والمستلم
// DELETE /v1/media/{id}                بس للمرسل والمستلم
//
// 0.11.0: رفع على أجزاء بيكمّل من وين وقف (للفيديو الكبير على نت ضعيف):
// POST /v1/media/{id}/start?to=&size=   → {upload, token, part}  (بيتحسب الحجم من الحصة هون)
// PUT  /v1/media/{id}/part?u=&t=&to=&size=&exp=&n=   الجسم: الجزء رقم n (٨ ميغا، والأخير أقل)
// POST /v1/media/{id}/done?u=&t=&to=&size=&exp=      {parts: [{n, etag}]}
// الملكية بتتأكد بتوقيع (HMAC) بدل قراءة من القاعدة، فالأجزاء ما بتكلّف D1 شي.
// إذا انقطع النت، الموبايل بيعيد بس الأجزاء يلي ما وصلت. R2 بيلغي الرفع الناقص لحاله بعد ٧ أيام.
//
// الدفعة ٦: ملفات المجموعات: to = رقم المجموعة (g…). الرفع والتنزيل بس لأعضائها.
// كل عضو بينزّل الملف بيعمل DELETE متل العادة، بس الملف بينمسح فعلياً لما كل الأعضاء
// ينزّلوه (صندوق المجموعة بيعدّ)، أو لما المرسل يحذفه، أو بعد ٣٠ يوم.
//
// القاعدة الذهبية:
// 1. الأمان: كلمة سر الجهاز لازم لكل طلب، والملف مشفّر من طرف لطرف، ورقمه عشوائي
//    (١٢٢ بت)، وحتى لو حدا عرف الرقم ما بيقدر ينزّله إلا المرسل والمستلم.
// 2. عدم الكسر: الملفات بمخزن لحالها (R2)، فما بتزاحم الرسائل أبداً. حدود حجم وعدد.
// 3. الاستهلاك: الملف بينمسح أول ما ينزل، فالتخزين بيضل شبه فاضي. التنزيل من R2 مجاني.
//    لكل طلب قراءة وحدة من D1 (التأكد من الحساب).

import { authenticate } from './account.js';
import { GID_RE } from './group.js';
import { DAY, fail, json, now, peppered, safeEqual } from './register.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const ANY_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const MAX_BYTES = 100 * 1024 * 1024; // صور وفيديو بدقتها الأصلية
const DAILY_BYTES = 2 * 1024 * 1024 * 1024; // ٢ غيغا رفع باليوم لكل حساب (أكتر بكتير من الاستعمال العادي)
export const PART_BYTES = 8 * 1024 * 1024; // R2: كل الأجزاء نفس الحجم (≥ ٥ ميغا) إلا الأخير
const UPLOAD_TTL = 6 * DAY; // قبل ما R2 يلغي الرفع الناقص (٧ أيام)

/** المستلم موجود ومش محظور، وحصة اليوم بتساع. قراءة وكتابة وحدة (batch). */
async function admit(env, who, to, len, mid) {
  if (GID_RE.test(to)) {
    // مجموعة: لازم أكون عضو فيها (صندوق المجموعة بيسجّل الملف لحتى يعدّ مين نزّله)
    const r = await groupBox(env, to).mediaPut(who.id, mid);
    if (!r.ok) return fail('not_member', 404);
    const used = await env.DB.prepare(
      `INSERT INTO rate_limits (key, count, window_start) VALUES (?1, ?3, ?2)
       ON CONFLICT(key) DO UPDATE SET
         count = CASE WHEN window_start + ?4 <= ?2 THEN ?3 ELSE count + ?3 END,
         window_start = CASE WHEN window_start + ?4 <= ?2 THEN ?2 ELSE window_start END
       RETURNING count`,
    )
      .bind('mediabytes:' + who.id, now(), len, DAY)
      .first();
    if ((used?.count || 0) > DAILY_BYTES) return fail('quota', 429);
    return null;
  }
  const [dest, used] = await env.DB.batch([
    env.DB.prepare('SELECT banned FROM accounts WHERE id = ?').bind(to),
    env.DB.prepare(
      `INSERT INTO rate_limits (key, count, window_start) VALUES (?1, ?3, ?2)
       ON CONFLICT(key) DO UPDATE SET
         count = CASE WHEN window_start + ?4 <= ?2 THEN ?3 ELSE count + ?3 END,
         window_start = CASE WHEN window_start + ?4 <= ?2 THEN ?2 ELSE window_start END
       RETURNING count`,
    ).bind('mediabytes:' + who.id, now(), len, DAY),
  ]);
  const d = dest.results?.[0];
  if (!d || d.banned) return fail('not_on_rasil', 404);
  if ((used.results?.[0]?.count || 0) > DAILY_BYTES) return fail('quota', 429);
  return null;
}

function groupBox(env, g) {
  return env.GROUP.get(env.GROUP.idFromName(g));
}

const validTo = (to) => ANY_UUID.test(to) || GID_RE.test(to);

/** توقيع رفع على أجزاء: مربوط بالملف والرفع والمرسل والمستلم والحجم والمدة. */
function uploadToken(env, id, upload, from, to, size, exp) {
  return peppered(env, `mp1|${id}|${upload}|${from}|${to}|${size}|${exp}`);
}

/** بيقرا معاملات الرفع وبيتأكد من التوقيع. null إذا أي شي غلط. */
async function checkUpload(env, url, id, who) {
  const q = url.searchParams;
  const upload = q.get('u') || '';
  const token = q.get('t') || '';
  const to = q.get('to') || '';
  const size = Number(q.get('size'));
  const exp = Number(q.get('exp'));
  if (!upload || upload.length > 1024 || !/^[0-9a-f]{64}$/.test(token)) return null;
  if (!validTo(to) || !Number.isInteger(size) || size <= PART_BYTES || size > MAX_BYTES) return null;
  if (!Number.isInteger(exp) || exp < now()) return null;
  const want = await uploadToken(env, id, upload, who.id, to, size, exp);
  if (!safeEqual(want, token)) return null;
  return { upload, to, size, exp, count: Math.ceil(size / PART_BYTES) };
}

async function multipart(request, env, id, who, action) {
  const url = new URL(request.url);
  const key = 'm/' + id;

  if (action === 'start' && request.method === 'POST') {
    const to = url.searchParams.get('to') || '';
    const size = Number(url.searchParams.get('size'));
    if (!validTo(to) || to === who.id) return fail('bad_to', 400);
    // الصغير بيرتفع بطلب واحد (PUT العادي): أرخص
    if (!Number.isInteger(size) || size <= PART_BYTES || size > MAX_BYTES) return fail('bad_size', 400);
    const old = await env.MEDIA.head(key);
    if (old) {
      if (old.customMetadata?.from === who.id && old.size === size) return json({ ok: true, done: true });
      return fail('exists', 409);
    }
    const no = await admit(env, who, to, size, id);
    if (no) return no;
    const up = await env.MEDIA.createMultipartUpload(key, {
      customMetadata: { from: who.id, to },
      httpMetadata: { contentType: 'application/octet-stream' },
    });
    const exp = now() + UPLOAD_TTL;
    const token = await uploadToken(env, id, up.uploadId, who.id, to, size, exp);
    return json({ ok: true, upload: up.uploadId, token, exp, part: PART_BYTES });
  }

  const u = await checkUpload(env, url, id, who);
  if (!u) return fail('bad_upload', 400);
  const up = env.MEDIA.resumeMultipartUpload(key, u.upload);

  if (action === 'part' && request.method === 'PUT') {
    const n = Number(url.searchParams.get('n'));
    if (!Number.isInteger(n) || n < 1 || n > u.count) return fail('bad_part', 400);
    const want = n < u.count ? PART_BYTES : u.size - (u.count - 1) * PART_BYTES;
    const len = Number(request.headers.get('content-length') || 0);
    if (len !== want || !request.body) return fail('bad_part', 400);
    const { readable, writable } = new FixedLengthStream(len);
    request.body.pipeTo(writable).catch(() => {});
    try {
      const part = await up.uploadPart(n, readable);
      return json({ ok: true, n, etag: part.etag });
    } catch {
      // الرفع انلغى أو خلص (أو انقطع الجسم): الموبايل بيبلّش من جديد
      return fail('upload_gone', 410);
    }
  }

  if (action === 'done' && request.method === 'POST') {
    let body;
    try {
      body = await request.json();
    } catch {
      return fail('bad_request', 400);
    }
    const parts = Array.isArray(body?.parts) ? body.parts : null;
    if (!parts || parts.length !== u.count) return fail('bad_parts', 400);
    const list = [];
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i];
      if (!p || p.n !== i + 1 || typeof p.etag !== 'string' || !p.etag || p.etag.length > 200) {
        return fail('bad_parts', 400);
      }
      list.push({ partNumber: p.n, etag: p.etag });
    }
    try {
      const obj = await up.complete(list);
      if (obj.size !== u.size) {
        await env.MEDIA.delete(key);
        return fail('bad_parts', 400);
      }
    } catch {
      // ممكن خلص قبل (الجواب ضاع بالطريق): منتأكد
      const head = await env.MEDIA.head(key);
      if (head && head.customMetadata?.from === who.id && head.size === u.size) return json({ ok: true });
      return fail('upload_gone', 410);
    }
    return json({ ok: true });
  }

  return fail('method_not_allowed', 405);
}

export async function media(request, env, path) {
  if (!env.MEDIA) return fail('media_off', 503);
  const [id, action, extra] = path.split('/');
  if (!UUID_RE.test(id) || extra !== undefined) return fail('bad_id', 400);
  if (action !== undefined && !['start', 'part', 'done'].includes(action)) return fail('not_found', 404);
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);

  if (env.MEDIA_LIMIT) {
    try {
      const { success } = await env.MEDIA_LIMIT.limit({ key: 'media:' + who.id });
      if (!success) return fail('too_many_requests', 429);
    } catch {
      // منكمّل
    }
  }

  if (action) return multipart(request, env, id, who, action);

  const key = 'm/' + id;

  if (request.method === 'PUT') {
    const to = new URL(request.url).searchParams.get('to') || '';
    if (!validTo(to) || to === who.id) return fail('bad_to', 400);
    const len = Number(request.headers.get('content-length') || 0);
    if (!len || len > MAX_BYTES) return fail('too_big', 413);
    if (!request.body) return fail('bad_body', 400);
    // المستلم لازم يكون حساب موجود (ما حدا بيعبّي المخزن لأرقام وهمية)،
    // ومجموع الرفع باليوم محدود. قراءة وحدة وكتابة وحدة لكل ملف.
    const no = await admit(env, who, to, len, id);
    if (no) return no;
    // نفس الرقم مرتين؟ (ما لازم يصير أبداً، بس ما منكتب فوق ملف حدا)
    const old = await env.MEDIA.head(key);
    if (old) {
      if (old.customMetadata?.from === who.id && old.size === len) return json({ ok: true });
      return fail('exists', 409);
    }
    // منمرّر الجسم كما هو (ما منقراه بالذاكرة)
    const { readable, writable } = new FixedLengthStream(len);
    request.body.pipeTo(writable).catch(() => {});
    await env.MEDIA.put(key, readable, {
      customMetadata: { from: who.id, to },
      httpMetadata: { contentType: 'application/octet-stream' },
    });
    return json({ ok: true });
  }

  if (request.method === 'GET' || request.method === 'DELETE') {
    const head = await env.MEDIA.head(key);
    if (!head) return fail('not_found', 404);
    const meta = head.customMetadata || {};
    if (GID_RE.test(meta.to || '')) {
      // ملف مجموعة: بس للأعضاء
      const box = groupBox(env, meta.to);
      if (request.method === 'DELETE') {
        const r = await box.mediaSeen(who.id, id);
        if (!r.ok) return fail('not_found', 404);
        if (r.all) await env.MEDIA.delete(key);
        return json({ ok: true });
      }
      const can = await box.mediaCan(who.id, id);
      if (!can.ok) return fail('not_found', 404);
    } else {
      if (meta.from !== who.id && meta.to !== who.id) return fail('not_found', 404);
      if (request.method === 'DELETE') {
        await env.MEDIA.delete(key);
        return json({ ok: true });
      }
    }
    const obj = await env.MEDIA.get(key);
    if (!obj) return fail('not_found', 404);
    return new Response(obj.body, {
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': String(obj.size),
        'cache-control': 'no-store',
      },
    });
  }

  return fail('method_not_allowed', 405);
}
