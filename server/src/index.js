// سيرفر رَسيل (Cloudflare Worker)
// المرحلة ١.٢: الأساس (قاعدة البيانات + صناديق البريد).
// المرحلة ١.٣: التسجيل عبر بوت تيليغرام (register.js).
// المرحلة ١.٤: عمل الحساب ورفع المفاتيح العامة (account.js).
// المرحلة ١.٥: الاتصال الدايم عبر WebSocket (socket.js).
// المرحلة ١.٦أ: جلب المفاتيح (keys.js) وتوصيل الرسائل المشفّرة (mailbox.js).
// المرحلة ١.٦ب: جلب المفاتيح برقم الحساب كمان (لإصلاح جلسة خربانة).
// المرحلة ١.٧ب (0.6.1): الإرسال من الخلفية (علامة «وصلت» فور الاستلام).
// المرحلة ١.٧: الإشعارات («تنبيه فاضي» عبر FCM بـ push.js) وسحب الرسائل (inbox.js).
// الدفعة ٦ (0.12.0): المجموعات لحد ٢٥٦ (group.js) والمكالمات الجماعية.
// قاعدة: ما منسجّل عناوين IP ولا محتوى ولا مين حكى مع مين.

export { Mailbox } from './mailbox.js';
export { GroupBox } from './group.js';
import { groupsKeys, groupsPull } from './groups_http.js';
import { accountCreate, accountDelete } from './account.js';
import { reportUser } from './report.js';
import { admin } from './admin.js';
import { inboxPull } from './inbox.js';
import { media } from './media.js';
import { turnCredentials } from './turn.js';
import { pushReady } from './push.js';
import { keysBundle, keysStatus, keysUpload } from './keys.js';
import { openSocket } from './socket.js';
import { cleanup, ipAllowed, registerStart, registerVerify, setupWebhook, telegramWebhook } from './register.js';

const VERSION = '0.12.1';

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  });
}

/** بيتأكد إنو قاعدة البيانات شغّالة وجداولها موجودة. */
async function checkDb(env) {
  try {
    const row = await env.DB.prepare(
      "SELECT COUNT(*) AS n FROM sqlite_master WHERE type = 'table' AND name IN ('accounts','signed_prekeys','kyber_prekeys','one_time_prekeys','verify_sessions','rate_limits','stats_daily','reports')",
    ).first();
    if (row?.n !== 8) return false;
    // جداول ١.٤ (كلمة سر الجهاز)
    await env.DB.prepare('SELECT auth_hash FROM accounts LIMIT 0').run();
    return true;
  } catch {
    return false;
  }
}

/** بيتأكد إنو صناديق البريد شغّالة (صندوق تجريبي خاص بالفحص). */
async function checkMailbox(env) {
  try {
    const box = env.MAILBOX.get(env.MAILBOX.idFromName('__health__'));
    return await box.selfTest();
  } catch {
    return false;
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === 'GET' && url.pathname === '/health') {
      // الفحص العادي خفيف (قراءة وحدة). فحص الصندوق (كتابة ومسح) بس مع ?deep=1 ومحدود بالعنوان.
      const deep = url.searchParams.get('deep') === '1';
      if (deep && !(await ipAllowed(env, request))) return json({ ok: false, error: 'too_many_requests' }, 429);
      const [db, mailbox] = await Promise.all([checkDb(env), deep ? checkMailbox(env) : Promise.resolve(true)]);
      return json(
        {
          ok: db && mailbox,
          name: 'rasil',
          message: 'أهلاً من سيرفر رَسيل',
          version: VERSION,
          db,
          mailbox,
          deep,
          bot: !!env.TELEGRAM_BOT_TOKEN,
          push: pushReady(env),
          media: !!env.MEDIA,
          turn: !!(env.TURN_KEY_ID && env.TURN_KEY_TOKEN),
          groups: !!env.GROUP,
          time: new Date().toISOString(),
        },
        db && mailbox ? 200 : 503,
      );
    }

    // لوحة التحكم (محمية بـ Cloudflare Access، ومقفولة إذا ما انضبطت)
    if (url.pathname === '/admin' || url.pathname.startsWith('/admin/')) {
      return admin(request, env, url.pathname);
    }

    // الدفعة ٢: الملفات المشفّرة (صور، فيديو، صوتيات) بمخزن R2
    if (url.pathname.startsWith('/v1/media/')) {
      try {
        return await media(request, env, url.pathname.slice('/v1/media/'.length));
      } catch {
        return new Response(JSON.stringify({ ok: false, error: 'server_error' }), {
          status: 500,
          headers: { 'content-type': 'application/json' },
        });
      }
    }

    if (request.method === 'GET' && url.pathname === '/v1/turn') {
      return turnCredentials(request, env);
    }

    if (request.method === 'GET' && url.pathname === '/v1/ws') {
      return openSocket(request, env);
    }

    if (request.method === 'POST') {
      switch (url.pathname) {
        case '/v1/register/start':
          return registerStart(request, env);
        case '/v1/register/verify':
          return registerVerify(request, env);
        case '/v1/account/create':
          return accountCreate(request, env);
        case '/v1/keys/bundle':
          return keysBundle(request, env);
        case '/v1/keys/status':
          return keysStatus(request, env);
        case '/v1/keys/upload':
          return keysUpload(request, env);
        case '/v1/account/delete':
          return accountDelete(request, env);
        case '/v1/report':
          return reportUser(request, env);
        case '/v1/inbox':
          return inboxPull(request, env);
        case '/v1/groups/pull':
          return groupsPull(request, env);
        case '/v1/groups/keys':
          return groupsKeys(request, env);
        case '/tg/webhook':
          return telegramWebhook(request, env);
      }
    }

    // ربط البوت بالسيرفر (بينفتح مرة من المتصفح بعد إضافة التوكن)
    if ((request.method === 'GET' || request.method === 'POST') && url.pathname === '/tg/setup') {
      return setupWebhook(request, env);
    }

    return json({ ok: false, error: 'not_found' }, 404);
  },

  // مرة باليوم: منمسح جلسات التحقق والعدّادات القديمة (بدل ما نمسح مع كل طلب)
  async scheduled(event, env, ctx) {
    ctx.waitUntil(cleanup(env));
  },
};
