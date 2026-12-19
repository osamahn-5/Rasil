// اختبارات إصلاحات الأمان والميزات الجديدة (السيرفر 0.10.0).
import { env, exports } from 'cloudflare:workers';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  BASE,
  body,
  call,
  connect,
  keyBody,
  makeTicket,
  newAccount,
  newPhone,
  randSecret,
  sha256hex,
  sleep,
  uuid,
  ecKey,
  b64,
  rand,
} from './helpers.js';

afterEach(() => vi.restoreAllMocks());

async function friends(a, b) {
  const sa = await connect(a);
  await sa.wait((f) => f.t === 'ready');
  sa.send({ t: 'peers', allow: [b.id], block: [] });
  await sa.wait((f) => f.t === 'peers_ok');
  const sb = await connect(b);
  await sb.wait((f) => f.t === 'ready');
  sb.send({ t: 'peers', allow: [a.id], block: [] });
  await sb.wait((f) => f.t === 'peers_ok');
  return { sa, sb };
}

describe('إعادة التسجيل والحذف', () => {
  it('إعادة التسجيل بتسكّر اتصال الموبايل القديم وبتمسح رسائله', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    // رسالة ناطرة لـ a من b
    const sb = await connect(b);
    await sb.wait((f) => f.t === 'ready');
    sa.close();
    await sleep(50);
    sb.send({ t: 'send', id: uuid(), to: a.id, body: body() });
    await sb.wait((f) => f.t === 'sent');
    const old = await connect(a);
    await old.wait((f) => f.t === 'ready');

    const ticket = await makeTicket(a.phone);
    const secret2 = randSecret();
    const r = await call('/v1/account/create', { body: keyBody(ticket, secret2) });
    expect((await r.json()).existing).toBe(true);
    await sleep(100);
    expect(old.closed).toBe(4001);

    const neu = await connect({ id: a.id, secret: secret2 });
    const ready = await neu.wait((f) => f.t === 'ready');
    expect(ready.pending).toBe(0);
    neu.close();
    sb.close();
  });

  it('الموبايل القديم ما بيقدر يتصل بالصندوق ببصمة قديمة حتى لو السيرفر متذكّرو', async () => {
    const a = await newAccount();
    const s1 = await connect(a);
    await s1.wait((f) => f.t === 'ready');
    s1.close();
    const oldHash = await sha256hex('auth:' + a.secret);
    const ticket = await makeTicket(a.phone);
    await call('/v1/account/create', { body: keyBody(ticket, randSecret()) });
    // مباشرة للصندوق، كأنو نسخة تانية من السيرفر لسا متذكّرة كلمة السر القديمة
    const box = env.MAILBOX.get(env.MAILBOX.idFromName(a.id));
    const r = await box.fetch(BASE + '/v1/ws', {
      headers: { upgrade: 'websocket', 'x-rasil-account': a.id, 'x-rasil-auth': oldHash },
    });
    expect(r.status).toBe(401);
  });

  it('حذف الحساب: ما عاد بيقدر يدخل، والرسائل إلو بترجع not_on_rasil، والرقم بيتسجّل من جديد', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const r = await call('/v1/account/delete', { auth: a, body: {} });
    expect((await r.json()).ok).toBe(true);
    expect((await call('/v1/inbox', { auth: a, body: {} })).status).toBe(401);
    const sb = await connect(b);
    await sb.wait((f) => f.t === 'ready');
    sb.send({ t: 'send', id: uuid(), to: a.id, body: body() });
    expect((await sb.wait((f) => f.t === 'error')).error).toBe('not_on_rasil');
    sb.close();
    const again = await newAccount(a.phone);
    expect(again.id).not.toBe(a.id);
  });
});

describe('البلاغات', () => {
  it('بلاغ واحد لكل شخص عن نفس الحساب، وما في بلاغ عن نفسك', async () => {
    const a = await newAccount();
    const b = await newAccount();
    expect((await call('/v1/report', { auth: a, body: { id: b.id } })).status).toBe(200);
    expect((await call('/v1/report', { auth: a, body: { id: b.id } })).status).toBe(200);
    const n = await env.DB.prepare('SELECT COUNT(*) AS n FROM reports WHERE target = ?').bind(b.id).first();
    expect(n.n).toBe(1);
    const row = await env.DB.prepare('SELECT reporter_hash FROM reports WHERE target = ?').bind(b.id).first();
    expect(row.reporter_hash).not.toContain(a.id);
    expect((await call('/v1/report', { auth: a, body: { id: a.id } })).status).toBe(400);
  });
});

describe('تعبئة المفاتيح وتدويرها', () => {
  it('الحالة والرفع، والحد ٢٠٠، والمفتاح الموقّع الجديد بيوصل للناس', async () => {
    const a = await newAccount(newPhone(), 5);
    const b = await newAccount();
    let st = await (await call('/v1/keys/status', { auth: a, body: {} })).json();
    expect(st).toMatchObject({ one_time: 5, signed_id: 1 });
    const keys = Array.from({ length: 100 }, (_, i) => ({ id: 1000 + i, public_key: ecKey() }));
    const sp = { id: 7, public_key: ecKey(), signature: b64(rand(64)) };
    expect((await call('/v1/keys/upload', { auth: a, body: { one_time_prekeys: keys, signed_prekey: sp } })).status).toBe(200);
    const keys2 = Array.from({ length: 100 }, (_, i) => ({ id: 2000 + i, public_key: ecKey() }));
    await call('/v1/keys/upload', { auth: a, body: { one_time_prekeys: keys2 } });
    st = await (await call('/v1/keys/status', { auth: a, body: {} })).json();
    expect(st.one_time).toBe(200);
    expect(st.signed_id).toBe(7);
    const bundle = await (await call('/v1/keys/bundle', { auth: b, body: { id: a.id } })).json();
    expect(bundle.signed_prekey.id).toBe(7);
    expect(bundle.signed_prekey.public_key).toBe(sp.public_key);
  });

  it('مفتاح بشكل غلط مرفوض', async () => {
    const a = await newAccount();
    const r = await call('/v1/keys/upload', { auth: a, body: { one_time_prekeys: [{ id: 1, public_key: 'AAAA' }] } });
    expect((await r.json()).error).toBe('bad_prekeys');
  });

  it('نفس الشخص ما بيقدر يخلّص مفاتيح حدا (٣ بالدقيقة)', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const codes = [];
    for (let i = 0; i < 4; i++) codes.push((await call('/v1/keys/bundle', { auth: a, body: { id: b.id } })).status);
    expect(codes).toEqual([200, 200, 200, 429]);
  });
});

describe('اشتراك متصل/آخر ظهور', () => {
  it('المشترك بيعرف لحالو لما الشخص يفصل ويرجع يتصل', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const { sa, sb } = await friends(a, b);
    sa.send({ t: 'presence', of: b.id, sub: true });
    expect(await sa.wait((f) => f.t === 'presence')).toMatchObject({ of: b.id, online: true });
    sb.close();
    const off = await sa.wait((f) => f.t === 'presence' && f.online === false);
    expect(off.of).toBe(b.id);
    expect(off.seen).toBeGreaterThan(0);
    const sb2 = await connect(b);
    const on = await sa.wait((f) => f.t === 'presence' && f.online === true);
    expect(on.of).toBe(b.id);
    sa.close();
    sb2.close();
  });

  it('بدون sub ما بيوصل شي لحالو (متل النسخ القديمة)', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const { sa, sb } = await friends(a, b);
    sa.send({ t: 'presence', of: b.id });
    await sa.wait((f) => f.t === 'presence');
    sb.close();
    await sleep(150);
    expect(sa.frames.some((f) => f.t === 'presence')).toBe(false);
    sa.close();
  });

  it('إذا خبّى آخر ظهوره بعد الاشتراك، ما بيوصل شي', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const { sa, sb } = await friends(a, b);
    sa.send({ t: 'presence', of: b.id, sub: true });
    await sa.wait((f) => f.t === 'presence');
    sb.send({ t: 'privacy', seen: 'nobody' });
    await sleep(50);
    sb.close();
    await sleep(150);
    expect(sa.frames.some((f) => f.t === 'presence')).toBe(false);
    sa.close();
  });
});

describe('سحب رسالة لسا ما وصلت', () => {
  it('المرسل بس بيقدر يشيلها', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const c = await newAccount();
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    const id = uuid();
    sa.send({ t: 'send', id, to: b.id, body: body() });
    await sa.wait((f) => f.t === 'sent');
    const sc = await connect(c);
    await sc.wait((f) => f.t === 'ready');
    sc.send({ t: 'unsend', to: b.id, id });
    expect((await sc.wait((f) => f.t === 'unsent')).removed).toBe(0);
    sa.send({ t: 'unsend', to: b.id, id });
    expect((await sa.wait((f) => f.t === 'unsent')).removed).toBe(1);
    const sb = await connect(b);
    expect((await sb.wait((f) => f.t === 'ready')).pending).toBe(0);
    sa.close();
    sb.close();
    sc.close();
  });
});

describe('الوسائط', () => {
  it('ملف لحساب مش موجود مرفوض', async () => {
    const a = await newAccount();
    const r = await call(`/v1/media/${crypto.randomUUID()}?to=${uuid()}`, {
      method: 'PUT',
      auth: a,
      body: rand(100),
    });
    expect(r.status).toBe(404);
  });

  it('حد الرفع اليومي', async () => {
    const a = await newAccount();
    const b = await newAccount();
    await env.DB.prepare('INSERT INTO rate_limits (key, count, window_start) VALUES (?, ?, ?)')
      .bind('mediabytes:' + a.id, 2 * 1024 * 1024 * 1024 - 10, Math.floor(Date.now() / 1000))
      .run();
    const r = await call(`/v1/media/${crypto.randomUUID()}?to=${b.id}`, { method: 'PUT', auth: a, body: rand(100) });
    expect(r.status).toBe(429);
  });
});

describe('التسجيل', () => {
  it('حد الرموز لكل (رقم + موبايل) ٣، وموبايل تاني لسا بيقدر', async () => {
    const phone = newPhone();
    const dev1 = 'device-one-' + randSecret();
    const dev2 = 'device-two-' + randSecret();
    const res = [];
    for (let i = 0; i < 4; i++) {
      res.push((await call('/v1/register/start', { body: { phone, device_id: dev1, resend: true } })).status);
    }
    expect(res).toEqual([200, 200, 200, 429]);
    expect((await call('/v1/register/start', { body: { phone, device_id: dev2 } })).status).toBe(200);
    // الرقم نفسه ما بيتخزّن بمفاتيح العدّادات
    const leak = await env.DB.prepare("SELECT COUNT(*) AS n FROM rate_limits WHERE key LIKE ?").bind('%' + phone + '%').first();
    expect(leak.n).toBe(0);
  });

  it('٣ أرقام لكل موبايل باليوم', async () => {
    const dev = 'device-x-' + randSecret();
    const res = [];
    for (let i = 0; i < 4; i++) {
      res.push((await call('/v1/register/start', { body: { phone: newPhone(), device_id: dev } })).status);
    }
    expect(res).toEqual([200, 200, 200, 429]);
  });

  it('التسجيل كامل عبر البوت: start ← /start ← مشاركة الرقم ← الرمز ← تذكرة', async () => {
    const sent = [];
    const realFetch = globalThis.fetch;
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = typeof input === 'string' ? input : input.url;
      if (url.startsWith('https://api.telegram.org/')) {
        sent.push({ method: url.split('/').pop(), body: JSON.parse(init.body) });
        return new Response(JSON.stringify({ ok: true, result: {} }));
      }
      return realFetch(input, init);
    });
    const phone = newPhone();
    const st = await (await call('/v1/register/start', { body: { phone, device_id: 'dev-' + randSecret() } })).json();
    const secret = await hmacHex(env.TELEGRAM_BOT_TOKEN, 'rasil-webhook-v1');
    const hook = (update) =>
      exports.default.fetch(BASE + '/tg/webhook', {
        method: 'POST',
        headers: { 'x-telegram-bot-api-secret-token': secret, 'content-type': 'application/json' },
        body: JSON.stringify(update),
      });
    const from = { id: 555, is_bot: false };
    await hook({ message: { chat: { id: 555, type: 'private' }, from, text: '/start ' + st.session_id } });
    await hook({
      message: { chat: { id: 555, type: 'private' }, from, contact: { user_id: 555, phone_number: phone } },
    });
    const codeMsg = sent.find((m) => m.method === 'sendMessage' && m.body.text.startsWith('رمز التحقق'));
    const code = /(\d{6})/.exec(codeMsg.body.text)[1];
    // الرمز مخزّن HMAC، مش sha256 عادي
    const row = await env.DB.prepare('SELECT code_hash FROM verify_sessions WHERE id = ?').bind(st.session_id).first();
    expect(row.code_hash).not.toBe(await sha256hex(`${st.session_id}:${code}`));
    const wrong = await call('/v1/register/verify', { body: { session_id: st.session_id, code: code === '000000' ? '111111' : '000000' } });
    expect((await wrong.json()).error).toBe('wrong_code');
    const v = await (await call('/v1/register/verify', { body: { session_id: st.session_id, code } })).json();
    expect(v.ok).toBe(true);
    expect(v.ticket.length).toBeGreaterThan(40);
  });

  it('/tg/setup ما بيغيّر شي إذا البوت مربوط صح', async () => {
    const calls = [];
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = typeof input === 'string' ? input : input.url;
      const method = url.split('/').pop();
      calls.push(method);
      if (method === 'getWebhookInfo') {
        return new Response(
          JSON.stringify({ ok: true, result: { url: BASE + '/tg/webhook', allowed_updates: ['message'] } }),
        );
      }
      return new Response(JSON.stringify({ ok: true }));
    });
    const r = await exports.default.fetch(BASE + '/tg/setup', { method: 'POST', headers: { 'cf-connecting-ip': '10.200.0.1' } });
    expect((await r.json()).changed).toBe(false);
    expect(calls).toEqual(['getWebhookInfo']);
  });
});

describe('الاتصال', () => {
  it('ready فيه نسخة التطبيق', async () => {
    const a = await newAccount();
    const s = await connect(a);
    const ready = await s.wait((f) => f.t === 'ready');
    expect(ready.app).toMatchObject({ min: 0, latest: 11 });
    s.close();
  });

  it('الاتصال الجديد بياخد مكان القديم والرسائل بتروح للجديد', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const s1 = await connect(a);
    await s1.wait((f) => f.t === 'ready');
    const s2 = await connect(a);
    await s2.wait((f) => f.t === 'ready');
    await sleep(50);
    expect(s1.closed).toBe(4000);
    const sb = await connect(b);
    await sb.wait((f) => f.t === 'ready');
    const id = uuid();
    sb.send({ t: 'send', id, to: a.id, body: body() });
    expect((await s2.wait((f) => f.t === 'msg')).id).toBe(id);
    s2.close();
    sb.close();
  });

  it('health العادي خفيف وما بيكتب بالصندوق', async () => {
    const r = await exports.default.fetch(BASE + '/health');
    const j = await r.json();
    expect(j.deep).toBe(false);
    expect(j.version).toBe('0.12.0');
  });
});

async function hmacHex(key, text) {
  const k = await crypto.subtle.importKey('raw', new TextEncoder().encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, [
    'sign',
  ]);
  const s = await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(text));
  return [...new Uint8Array(s)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

describe('لوحة التحكم', () => {
  async function accessSetup() {
    const kp = await crypto.subtle.generateKey(
      { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
      true,
      ['sign', 'verify'],
    );
    const jwk = await crypto.subtle.exportKey('jwk', kp.publicKey);
    const team = 'https://rasil-team.cloudflareaccess.com';
    const kid = 'k-' + crypto.randomUUID();
    env.ACCESS_TEAM_DOMAIN = team;
    env.ACCESS_AUD = 'aud-123';
    const realFetch = globalThis.fetch;
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = typeof input === 'string' ? input : input.url;
      if (url === team + '/cdn-cgi/access/certs') return new Response(JSON.stringify({ keys: [{ ...jwk, kid }] }));
      return realFetch(input, init);
    });
    const enc = (o) => btoa(JSON.stringify(o)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    const sign = async (payload, key = kp.privateKey) => {
      const h = enc({ alg: 'RS256', kid, typ: 'JWT' });
      const p = enc(payload);
      const sig = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(h + '.' + p)));
      let s = '';
      for (const b of sig) s += String.fromCharCode(b);
      return h + '.' + p + '.' + btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    };
    const t = Math.floor(Date.now() / 1000);
    const good = { aud: ['aud-123'], iss: team, exp: t + 600, iat: t, email: 'owner@example.com' };
    return { sign, good, team };
  }

  it('بدون توقيع Access صحيح: مقفولة', async () => {
    const { sign, good } = await accessSetup();
    const open = (tok) => exports.default.fetch(BASE + '/admin', { headers: tok ? { 'cf-access-jwt-assertion': tok } : {} });
    expect((await open(null)).status).toBe(404);
    expect((await open(await sign({ ...good, aud: ['other'] }))).status).toBe(404);
    expect((await open(await sign({ ...good, exp: 1 }))).status).toBe(404);
    const other = await crypto.subtle.generateKey(
      { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
      true,
      ['sign'],
    );
    expect((await open(await sign(good, other.privateKey))).status).toBe(404);
    const ok = await open(await sign(good));
    expect(ok.status).toBe(200);
    expect(await ok.text()).toContain('لوحة تحكم رَسيل');
  });

  it('الحظر من اللوحة بيسكّر اتصال المحظور وبيمنعه', async () => {
    const { sign, good } = await accessSetup();
    const a = await newAccount();
    const s = await connect(a);
    await s.wait((f) => f.t === 'ready');
    const form = new FormData();
    form.set('target', a.phone);
    const r = await exports.default.fetch(BASE + '/admin/ban', {
      method: 'POST',
      body: form,
      headers: { 'cf-access-jwt-assertion': await sign(good), origin: BASE },
    });
    expect(await r.text()).toContain('تم حظر');
    await sleep(100);
    expect(s.closed).toBe(4001);
    expect((await call('/v1/inbox', { auth: a, body: {} })).status).toBe(401);
    const bad = await exports.default.fetch(BASE + '/admin/unban', {
      method: 'POST',
      body: form,
      headers: { 'cf-access-jwt-assertion': await sign(good), origin: 'https://evil.example' },
    });
    expect(bad.status).toBe(403);
  });
});
