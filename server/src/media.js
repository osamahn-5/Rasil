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
// القاعدة الذهبية:
// 1. الأمان: كلمة سر الجهاز لازم لكل طلب، والملف مشفّر من طرف لطرف، ورقمه عشوائي
//    (١٢٢ بت)، وحتى لو حدا عرف الرقم ما بيقدر ينزّله إلا المرسل والمستلم.
// 2. عدم الكسر: الملفات بمخزن لحالها (R2)، فما بتزاحم الرسائل أبداً. حدود حجم وعدد.
// 3. الاستهلاك: الملف بينمسح أول ما ينزل، فالتخزين بيضل شبه فاضي. التنزيل من R2 مجاني.
//    لكل طلب قراءة وحدة من D1 (التأكد من الحساب).

import { authenticate } from './account.js';
import { DAY, fail, json, now } from './register.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const ANY_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const MAX_BYTES = 100 * 1024 * 1024; // صور وفيديو بدقتها الأصلية
const DAILY_BYTES = 2 * 1024 * 1024 * 1024; // ٢ غيغا رفع باليوم لكل حساب (أكتر بكتير من الاستعمال العادي)

export async function media(request, env, id) {
  if (!env.MEDIA) return fail('media_off', 503);
  if (!UUID_RE.test(id)) return fail('bad_id', 400);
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

  const key = 'm/' + id;

  if (request.method === 'PUT') {
    const to = new URL(request.url).searchParams.get('to') || '';
    if (!ANY_UUID.test(to) || to === who.id) return fail('bad_to', 400);
    const len = Number(request.headers.get('content-length') || 0);
    if (!len || len > MAX_BYTES) return fail('too_big', 413);
    if (!request.body) return fail('bad_body', 400);
    // المستلم لازم يكون حساب موجود (ما حدا بيعبّي المخزن لأرقام وهمية)،
    // ومجموع الرفع باليوم محدود. قراءة وحدة وكتابة وحدة لكل ملف.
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
    if (meta.from !== who.id && meta.to !== who.id) return fail('not_found', 404);
    if (request.method === 'DELETE') {
      await env.MEDIA.delete(key);
      return json({ ok: true });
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
