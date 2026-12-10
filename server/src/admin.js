// لوحة التحكم (المرحلة ١.١٠، السيرفر 0.10.0).
//
// GET  /admin            صفحة فيها: عدد الحسابات، التسجيلات، النشطين باليوم، والبلاغات
// POST /admin/ban        {target}  حظر حساب (برقم الحساب أو رقم الهاتف)
// POST /admin/unban      {target}  فك الحظر
//
// الحماية: Cloudflare Access (تسجيل دخول بإيميلك قبل ما توصل الصفحة)، والسيرفر بيتأكد بنفسه
// من توقيع Access (JWT) بكل طلب، ما بيكتفي بوجوده. إذا ما انضبطت ACCESS_TEAM_DOMAIN
// وACCESS_AUD، اللوحة مقفولة تماماً (404).
//
// القاعدة الذهبية:
// 1. الأمان: ما في محتوى ولا مين حكى مع مين (السيرفر ما بيعرفهن أصلاً). الحظر بيسكّر اتصال
//    المحظور فوراً وبيمسح رسائله الناطرة.
// 2. عدم الكسر: كل الأرقام من استعلامات عدّ صغيرة، والصفحة ما بتتحدّث لحالها.
// 3. الاستهلاك: فتحة الصفحة = ٦ قراءات بدفعة وحدة.

import { forgetAuth } from './account.js';
import { json, normalizePhone, now } from './register.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
let jwks = null; // {keys, exp}

function b64urlToBytes(s) {
  const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function certs(env, force = false) {
  if (!force && jwks && jwks.exp > Date.now()) return jwks.keys;
  const r = await fetch(`${env.ACCESS_TEAM_DOMAIN}/cdn-cgi/access/certs`);
  const j = await r.json();
  jwks = { keys: Array.isArray(j.keys) ? j.keys : [], exp: Date.now() + 60 * 60 * 1000 };
  return jwks.keys;
}

/** بيتأكد من توقيع Access. بيرجّع الإيميل أو null. */
export async function verifyAccess(request, env) {
  if (!env.ACCESS_TEAM_DOMAIN || !env.ACCESS_AUD) return null;
  const token = request.headers.get('cf-access-jwt-assertion') || '';
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const header = JSON.parse(new TextDecoder().decode(b64urlToBytes(parts[0])));
    const payload = JSON.parse(new TextDecoder().decode(b64urlToBytes(parts[1])));
    if (header.alg !== 'RS256') return null;
    let jwk = (await certs(env)).find((k) => k.kid === header.kid);
    if (!jwk) jwk = (await certs(env, true)).find((k) => k.kid === header.kid);
    if (!jwk) return null;
    const key = await crypto.subtle.importKey(
      'jwk',
      { kty: 'RSA', n: jwk.n, e: jwk.e, alg: 'RS256', ext: true },
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['verify'],
    );
    const ok = await crypto.subtle.verify(
      'RSASSA-PKCS1-v1_5',
      key,
      b64urlToBytes(parts[2]),
      new TextEncoder().encode(parts[0] + '.' + parts[1]),
    );
    if (!ok) return null;
    const aud = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
    if (!aud.includes(env.ACCESS_AUD)) return null;
    if (payload.iss !== env.ACCESS_TEAM_DOMAIN) return null;
    const t = now();
    if (typeof payload.exp !== 'number' || payload.exp < t) return null;
    if (typeof payload.nbf === 'number' && payload.nbf > t + 60) return null;
    return payload.email || payload.sub || 'admin';
  } catch {
    return null;
  }
}

const esc = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

function page(body) {
  return new Response(
    `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>لوحة تحكم رَسيل</title>
<style>
body{font-family:system-ui,sans-serif;margin:0;background:#f6f3ec;color:#1b2340}
main{max-width:760px;margin:auto;padding:16px}
h1{font-size:22px}h2{font-size:17px;margin-top:28px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:10px}
.card{background:#fff;border-radius:12px;padding:14px;box-shadow:0 1px 3px #0001}
.card b{display:block;font-size:26px;margin-top:6px}
table{width:100%;border-collapse:collapse;background:#fff;border-radius:12px;overflow:hidden}
td,th{padding:8px;border-bottom:1px solid #eee;text-align:right;font-size:14px}
code{font-size:12px}
form{display:flex;gap:8px;flex-wrap:wrap}
input{flex:1;min-width:200px;padding:10px;border-radius:8px;border:1px solid #ccc}
button{padding:10px 16px;border-radius:8px;border:0;background:#1b2340;color:#fff}
button.danger{background:#b3261e}
.msg{background:#fff;padding:10px;border-radius:8px;margin:10px 0}
</style></head><body><main>${body}</main></body></html>`,
    {
      headers: {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
        'x-frame-options': 'DENY',
        'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'",
      },
    },
  );
}

async function resolveTarget(env, raw) {
  const s = String(raw || '').trim();
  if (UUID_RE.test(s)) return env.DB.prepare('SELECT id, phone, banned FROM accounts WHERE id = ?').bind(s).first();
  const phone = normalizePhone(s);
  if (!phone) return null;
  return env.DB.prepare('SELECT id, phone, banned FROM accounts WHERE phone = ?').bind(phone).first();
}

async function setBan(env, raw, banned) {
  const acc = await resolveTarget(env, raw);
  if (!acc) return 'الحساب غير موجود.';
  await env.DB.prepare('UPDATE accounts SET banned = ? WHERE id = ?').bind(banned ? 1 : 0, acc.id).run();
  forgetAuth(acc.id);
  if (banned) {
    try {
      await env.MAILBOX.get(env.MAILBOX.idFromName(acc.id)).reset('ban');
    } catch {
      // الاتصال بيوقف لحاله: كلمة سره ما عاد بتنقبل
    }
  }
  return banned ? `تم حظر ${acc.phone}.` : `تم فك حظر ${acc.phone}.`;
}

async function dashboard(env, message = '') {
  const db = env.DB;
  const today = new Date().toISOString().slice(0, 10);
  const week = new Date(Date.now() - 6 * 86400 * 1000).toISOString().slice(0, 10);
  const [total, banned, active, signupsToday, signupsWeek, reports] = await db.batch([
    db.prepare('SELECT COUNT(*) AS n FROM accounts'),
    db.prepare('SELECT COUNT(*) AS n FROM accounts WHERE banned = 1'),
    db.prepare('SELECT COUNT(*) AS n FROM accounts WHERE last_seen_day = ?').bind(today),
    db.prepare('SELECT COALESCE(SUM(signups),0) AS n FROM stats_daily WHERE day = ?').bind(today),
    db.prepare('SELECT COALESCE(SUM(signups),0) AS n FROM stats_daily WHERE day >= ?').bind(week),
    db.prepare(
      `SELECT r.target, COUNT(*) AS n, MAX(r.created) AS last, a.phone, a.banned
       FROM reports r LEFT JOIN accounts a ON a.id = r.target
       GROUP BY r.target ORDER BY n DESC, last DESC LIMIT 50`,
    ),
  ]);
  const n = (r) => r.results?.[0]?.n ?? 0;
  const rows = (reports.results || [])
    .map(
      (r) => `<tr><td>${esc(r.phone || '—')}<br><code>${esc(r.target)}</code></td><td>${r.n}</td>
<td>${esc(new Date(r.last * 1000).toISOString().slice(0, 16).replace('T', ' '))}</td>
<td>${r.banned ? 'محظور' : r.phone ? 'نشط' : 'محذوف'}</td></tr>`,
    )
    .join('');
  return page(`<h1>لوحة تحكم رَسيل</h1>
${message ? `<div class="msg">${esc(message)}</div>` : ''}
<div class="cards">
<div class="card">الحسابات<b>${n(total)}</b></div>
<div class="card">النشطون اليوم<b>${n(active)}</b></div>
<div class="card">تسجيلات اليوم<b>${n(signupsToday)}</b></div>
<div class="card">تسجيلات ٧ أيام<b>${n(signupsWeek)}</b></div>
<div class="card">المحظورون<b>${n(banned)}</b></div>
</div>
<h2>حظر أو فك حظر</h2>
<form method="post" action="/admin/ban"><input name="target" placeholder="رقم الهاتف أو رقم الحساب" required>
<button class="danger">حظر</button><button formaction="/admin/unban">فك الحظر</button></form>
<h2>البلاغات (آخر ٩٠ يوماً)</h2>
<table><tr><th>الحساب</th><th>البلاغات</th><th>آخر بلاغ</th><th>الحالة</th></tr>${rows || '<tr><td colspan="4">لا توجد بلاغات.</td></tr>'}</table>
<p style="font-size:12px;color:#666">لا تعرض هذه اللوحة أي محتوى ولا من راسل من. الخادم لا يملك هذه المعلومات أصلاً.</p>`);
}

export async function admin(request, env, path) {
  const who = await verifyAccess(request, env);
  if (!who) return json({ ok: false, error: 'not_found' }, 404);

  if (request.method === 'GET' && path === '/admin') return dashboard(env);

  if (request.method === 'POST' && (path === '/admin/ban' || path === '/admin/unban')) {
    // ضد طلبات من مواقع تانية (المتصفح بيبعت كوكي Access معها)
    const origin = request.headers.get('origin');
    if (origin && origin !== new URL(request.url).origin) return json({ ok: false, error: 'bad_origin' }, 403);
    const form = await request.formData().catch(() => null);
    const msg = await setBan(env, form?.get('target'), path === '/admin/ban');
    return dashboard(env, msg);
  }
  return json({ ok: false, error: 'not_found' }, 404);
}
