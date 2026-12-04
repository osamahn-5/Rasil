// الإشعارات (المرحلة ١.٧): «تنبيه فاضي» عبر Firebase Cloud Messaging (FCM).
//
// السيرفر ما بيبعت أي محتوى بالإشعار: لا نص، لا اسم، لا مين بعت.
// بس {t:'m'} يعني «في شي جديد». الموبايل بيصحى، بيجيب الرسائل من صندوقه
// (POST /v1/inbox)، بيفكّها على الموبايل نفسه، وبيعرض الإشعار هو.
//
// القاعدة الذهبية:
// 1. الأمان: ملف حساب الخدمة بـ Cloudflare Secrets بس (FCM_SERVICE_ACCOUNT)،
//    والإشعار فاضي، فـ Google ما بتعرف شي عن الرسائل.
// 2. عدم الكسر: إذا FCM وقع، الرسائل بتضل محفوظة بالصندوق وبتوصل لما يفتح التطبيق.
// 3. الاستهلاك: مفتاح الدخول لـ Google بيتجدد مرة بالساعة بس (محفوظ بالذاكرة)،
//    والصندوق ما بيبعت أكتر من تنبيه بالدقيقة لنفس الشخص (mailbox.js).

const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';

// مفتاح الدخول لـ Google: بالذاكرة، مشترك بين كل الصناديق بنفس النسخة
let cached = null; // { token, exp, project }

function b64url(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function readAccount(env) {
  try {
    const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT || '');
    if (sa && sa.client_email && sa.private_key && sa.project_id) return sa;
  } catch {
    // مو JSON صالح
  }
  return null;
}

/** هل ملف حساب الخدمة موجود وشكله صح؟ (لفحص /health، بدون ما نكشف شي منه) */
export function pushReady(env) {
  return readAccount(env) !== null;
}

async function accessToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.exp - 300 > now) return cached;
  const sa = readAccount(env);
  if (!sa) throw new Error('no_service_account');

  const enc = (o) => b64url(new TextEncoder().encode(JSON.stringify(o)));
  const input =
    enc({ alg: 'RS256', typ: 'JWT' }) +
    '.' +
    enc({ iss: sa.client_email, scope: SCOPE, aud: TOKEN_URL, iat: now, exp: now + 3600 });

  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    der,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(input)),
  );

  const r = await fetch(TOKEN_URL, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body:
      'grant_type=' +
      encodeURIComponent('urn:ietf:params:oauth:grant-type:jwt-bearer') +
      '&assertion=' +
      input +
      '.' +
      b64url(sig),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok || !j.access_token) throw new Error('oauth_failed');
  cached = { token: j.access_token, exp: now + (Number(j.expires_in) || 3600), project: sa.project_id };
  return cached;
}

/**
 * «تنبيه مكالمة» فاضي (الدفعة ٣): بيصحّي الموبايل ليجيب المكالمة المشفّرة من صندوقه.
 * مدته ٤٠ ثانية بس (مكالمة قديمة ما إلها معنى).
 */
export async function sendCallWake(env, fcmToken) {
  return sendWake(env, fcmToken, { t: 'c' }, '40s', 'call');
}

/**
 * بيبعت «تنبيه فاضي» لموبايل.
 * بيرجّع: 'ok' أو 'gone' (الرمز ما عاد صالح: التطبيق انمسح) أو 'off' أو 'retry'.
 */
export async function sendWake(env, fcmToken, data = { t: 'm' }, ttl = '86400s', collapse = 'rasil') {
  if (!env.FCM_SERVICE_ACCOUNT) return 'off';
  let t;
  try {
    t = await accessToken(env);
  } catch {
    return 'retry';
  }
  let r;
  try {
    r = await fetch(`https://fcm.googleapis.com/v1/projects/${t.project}/messages:send`, {
      method: 'POST',
      headers: { authorization: 'Bearer ' + t.token, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          token: fcmToken,
          // فاضي عن قصد: ولا نص ولا اسم ولا رقم
          data,
          android: {
            priority: 'HIGH', // بيصحّي الموبايل حتى لو مقفول
            ttl, // إذا الموبايل طافي، التنبيه بيستنّى (يوم للرسائل، ٤٠ ثانية للمكالمات)
            collapse_key: collapse, // إذا تجمّعوا، بيوصل واحد بس
          },
        },
      }),
    });
  } catch {
    return 'retry';
  }
  if (r.ok) return 'ok';
  if (r.status === 401) cached = null; // المفتاح انتهى: منجدّده المرة الجاية
  const j = await r.json().catch(() => ({}));
  const codes = JSON.stringify(j.error?.details || []);
  if (r.status === 404 || codes.includes('UNREGISTERED')) return 'gone';
  return 'retry';
}
