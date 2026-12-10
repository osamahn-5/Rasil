// أدوات مشتركة للاختبارات: حسابات وهمية، اتصال WebSocket، ومفاتيح بالشكل الصح.
import { env, exports } from 'cloudflare:workers';

export const BASE = 'https://rasil.test';

export function b64(bytes) {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

export function rand(n) {
  return crypto.getRandomValues(new Uint8Array(n));
}

export function ecKey() {
  const k = rand(33);
  k[0] = 0x05;
  return b64(k);
}

export function keyBody(ticket, secret, nOneTime = 20) {
  return {
    ticket,
    auth_secret: secret,
    registration_id: 1234,
    identity_key: ecKey(),
    signed_prekey: { id: 1, public_key: ecKey(), signature: b64(rand(64)) },
    kyber_last_resort: { id: 2, public_key: b64(rand(1569)), signature: b64(rand(64)) },
    one_time_prekeys: Array.from({ length: nOneTime }, (_, i) => ({ id: 100 + i, public_key: ecKey() })),
  };
}

export async function sha256hex(text) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export function randSecret() {
  return b64(rand(32)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

let phoneSeq = 0;
export function newPhone() {
  phoneSeq++;
  return '+9639' + String(10000000 + Math.floor(Math.random() * 80000000) + phoneSeq).slice(0, 8);
}

/** بيعمل تذكرة تسجيل صالحة مباشرة بالقاعدة (كأنو التحقق عبر تيليغرام نجح). */
export async function makeTicket(phone) {
  const ticket = randSecret() + 'AAAAAAAAAA';
  const id = randSecret().slice(0, 32);
  const t = Math.floor(Date.now() / 1000);
  await env.DB.prepare(
    'INSERT INTO verify_sessions (id, phone, attempts, created_at, verified_at, ticket_hash) VALUES (?, ?, 0, ?, ?, ?)',
  )
    .bind(id, phone, t, t, await sha256hex('ticket:' + ticket))
    .run();
  return ticket;
}

let ipSeq = 0;
/** كل طلب من «عنوان شبكة» مختلف (لحتى حد العنوان ما يوقف الاختبارات)، إلا إذا حددنا واحد. */
export function call(path, { method = 'POST', body, auth, headers = {}, ip } = {}) {
  const h = { 'cf-connecting-ip': ip || `10.0.${Math.floor(++ipSeq / 250)}.${ipSeq % 250}`, ...headers };
  if (auth) h.authorization = 'Basic ' + btoa(`${auth.id}:${auth.secret}`);
  let payload;
  if (body !== undefined) {
    payload = typeof body === 'string' || body instanceof Uint8Array ? body : JSON.stringify(body);
    if (!(body instanceof Uint8Array)) h['content-type'] = 'application/json';
    h['content-length'] = String(typeof payload === 'string' ? new TextEncoder().encode(payload).length : payload.length);
  }
  return exports.default.fetch(BASE + path, { method, headers: h, body: payload });
}

/** حساب جديد كامل عبر /v1/account/create. بيرجّع {id, secret, phone}. */
export async function newAccount(phone = newPhone(), nOneTime = 20) {
  const ticket = await makeTicket(phone);
  const secret = randSecret();
  const r = await call('/v1/account/create', { body: keyBody(ticket, secret, nOneTime) });
  const j = await r.json();
  if (!j.ok) throw new Error('create failed: ' + JSON.stringify(j));
  return { id: j.account_id, secret, phone };
}

/** اتصال WebSocket حقيقي لصندوق الحساب. بيجمّع الرسائل الواصلة. */
export async function connect(acc) {
  const r = await exports.default.fetch(BASE + '/v1/ws', {
    headers: { 'cf-connecting-ip': `10.9.${Math.floor(++ipSeq / 250)}.${ipSeq % 250}`, upgrade: 'websocket', authorization: 'Basic ' + btoa(`${acc.id}:${acc.secret}`) },
  });
  if (r.status !== 101) throw new Error('ws status ' + r.status + ' ' + (await r.text()));
  const ws = r.webSocket;
  const frames = [];
  const waiters = [];
  ws.accept();
  ws.addEventListener('message', (e) => {
    const f = JSON.parse(e.data);
    frames.push(f);
    for (const w of [...waiters]) {
      if (w.pred(f)) {
        waiters.splice(waiters.indexOf(w), 1);
        w.resolve(f);
      }
    }
  });
  let closed = null;
  ws.addEventListener('close', (e) => {
    closed = e.code;
  });
  return {
    ws,
    frames,
    get closed() {
      return closed;
    },
    send: (o) => ws.send(JSON.stringify(o)),
    /** بيستنّى أول رسالة بتطابق الشرط (من الماضي أو الجاي). */
    wait(pred, ms = 3000) {
      const old = frames.find(pred);
      if (old) {
        frames.splice(frames.indexOf(old), 1);
        return Promise.resolve(old);
      }
      return new Promise((resolve, reject) => {
        const w = {
          pred,
          resolve: (f) => {
            clearTimeout(timer);
            frames.splice(frames.indexOf(f), 1);
            resolve(f);
          },
        };
        const timer = setTimeout(() => {
          waiters.splice(waiters.indexOf(w), 1);
          reject(new Error('timeout waiting; frames=' + JSON.stringify(frames)));
        }, ms);
        waiters.push(w);
      });
    },
    close: () => ws.close(1000, 'bye'),
  };
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export const tick = () => sleep(30);

export function uuid() {
  return crypto.randomUUID();
}

/** رسالة مشفّرة وهمية (base64) */
export function body(n = 40) {
  return b64(rand(n));
}
