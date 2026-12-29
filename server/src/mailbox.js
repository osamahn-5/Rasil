// صندوق بريد رَسيل: واحد لكل مستخدم (Durable Object).
// الرسائل بتقعد هون مشفّرة لحد ما يستلمها صاحبها، وبعدها بتنمسح فوراً.
// يلي ما بتوصل بتنمسح لحالها بعد ٣٠ يوم.
// الترتيب مضمون: كل رسالة بتاخد رقم تسلسلي (seq) حسب وقت وصولها.
//
// ١.٦أ: الإرسال والاستلام عبر الاتصال الدايم (كلها JSON):
//   موبايل ← سيرفر:  {t:'send', id, to, body}   رسالة مشفّرة لحساب تاني (body = base64)
//                    {t:'ack', ids:[...]}        استلمت هدول: امسحهن
//   سيرفر ← موبايل:  {t:'ready', pending}        بعد الاتصال، وبعدها الرسائل الناطرة بالترتيب
//                    {t:'msg', seq, id, from, body}
//                    {t:'sent', id} / {t:'error', id, error}
// السيرفر ما بيعرف شو جوّا الرسالة: نص؟ تأكيد قراءة؟ تعديل؟ كلها body مشفّر.
//
// ١.٧ الإشعارات:
//   موبايل ← سيرفر:  {t:'push', token}            رمز FCM لهالموبايل (أو '' لإلغائه)
//                    {t:'send', ..., push:false}  رسالة ما بدها تنبيه (علامات وصلت/انقرت)
//   إذا وصلت رسالة وصاحب الصندوق مو متصل: «تنبيه فاضي» واحد بالدقيقة بالكتير.
//   الموبايل بيصحى وبيسحب رسائله بـ POST /v1/inbox (pull هون).
//
// الدفعة ١ (السيرفر 0.7.0): الخصوصية والحضور. ولا شي من هون بينخزّن كرسالة.
//   موبايل ← سيرفر:  {t:'peers', allow:[ids], block:[ids]}  القائمة كاملة (بتنبعت بس إذا تغيّرت)
//                     allow: جهات اتصالي (بيقدروا يشوفوا «عم يكتب» و«آخر ظهور» حسب إعدادي)
//                     block: المحظورين (رسائلهم بتنرمى هون بالسيرفر، بدون ما يعرفوا)
//                    {t:'privacy', seen:'all'|'contacts'|'nobody'}  مين بيشوف آخر ظهوري
//                    {t:'typing', to, on}        «عم يكتب» (بيوصل بس إذا الطرف التاني متصل هلأ)
//                    {t:'presence', of}          متصل؟ آخر ظهور؟
//   سيرفر ← موبايل:  {t:'typing', from, on}
//                    {t:'presence', of, online, seen} أو {t:'presence', of, hidden:true}
//   متل واتساب: يلي مخبّي آخر ظهوره ما بيشوف آخر ظهور غيره.
//
// الدفعة ٣ (السيرفر 0.9.0): المكالمات. السيرفر بس بيمرّر «إشارات» المكالمة،
// وهي مشفّرة من طرف لطرف (body)، والصوت والصورة بيمشوا مباشرة بين الموبايلين.
//   موبايل ← سيرفر:  {t:'call', to, body, ring?, end?}   (بس لجهات اتصالي)
//   سيرفر ← موبايل:  {t:'call', from, body}  /  {t:'call_err', to, error}
//   ring: بداية رنّة. إذا المستلم مش متصل، منحفظها ٤٥ ثانية ومنصحّيه بتنبيه مكالمة.
//   end: انتهت/انلغت. منشيل الرنّة المحفوظة.
//
// السيرفر 0.10.0:
//   موبايل ← سيرفر:  {t:'presence', of, sub:true}   متل قبل + «اشتراك» ١٠ دقايق: لما الشخص يتصل
//                                                 أو يفصل، بيوصلني {t:'presence', of, online, seen}
//                                                 لحالو (بدل ما إسأل كل ٣٠ ثانية). بيتجدد بإعادة الطلب.
//                    {t:'presence', of, sub:false}  إلغاء الاشتراك
//                    {t:'unsend', to, id}           شيل رسالتي من صندوقه إذا لسا ما استلمها
//   سيرفر ← موبايل:  {t:'unsent', id, removed}
//                    {t:'ready', pending, app?:{min, latest, url}}   نسخة التطبيق المطلوبة/الأحدث

// الدفعة ٦ (السيرفر 0.12.0): المجموعات. كل مجموعة إلها صندوق (GroupBox بـ group.js)،
// وصندوقي بيمرّر طلباتي إلو، وبيوصّلني رسائلها:
//   موبايل ← سيرفر:  {t:'gcreate', rid, ids}            مجموعة جديدة (أنا مشرف)
//                    {t:'gsend', id, g, body}            رسالة مشفّرة (Sender Keys) ← {t:'sent'|'error', id}
//                    {t:'gpull', g, after}               الرسائل بعد after ← {t:'gmsgs', g, msgs, more, last}
//                    {t:'gack', g, seq}                  استلمت لهون (لتنظيف السجل)
//                    {t:'ginfo', g}                      الأعضاء ← {t:'ginfo', g, members, last, call}
//                    {t:'gadd'|'gremove'|'gleave'|'grole', rid, g, ...}  ← {t:'gres', rid, ...}
//                    {t:'gcall', rid, g, op:'join'|'leave'|'beat'|'state', video}  ← {t:'gres', rid, ...}
//                    {t:'gsig', g, to, body}             إشارة مكالمة جماعية مشفّرة لمشارك
//   سيرفر ← موبايل:  {t:'gmsg', g, seq, id, from, body} أو {..., sys}   رسالة/حدث (إذا متصل)
//                    {t:'ready', ..., gp:[g]}            مجموعات فيها جديد (لازم gpull)
//                    {t:'gcall', g, op:'joined'|'left'|'sig', ...}
//   إذا مش متصل: منعلّم المجموعة بـ gpend ومنصحّيه (تنبيه واحد بالدقيقة بالكتير).

import { DurableObject } from 'cloudflare:workers';
import { GID_RE, newGid } from './group.js';
import { sendCallWake, sendWake } from './push.js';

const MAX_AGE_MS = 30 * 24 * 60 * 60 * 1000; // ٣٠ يوم
const CLEANUP_EVERY_MS = 24 * 60 * 60 * 1000; // تنظيف مرة باليوم
const MAX_BODY_BYTES = 64 * 1024; // رسالة نصية مشفّرة ما بتوصل لهالحجم
const MAX_FRAME = 96 * 1024; // أكبر رسالة JSON عبر الاتصال (base64 بيكبّر الحجم ٣٣٪)
const SEND_BATCH = 50; // كم رسالة ناطرة منبعت دفعة وحدة
const MAX_PEERS = 5000; // حد قائمة جهات الاتصال والمحظورين
const TYPING_EVERY_MS = 2000; // «عم يكتب» مرة كل ثانيتين بالكتير لنفس الشخص
const PEER_ALLOWED = 1;
const PEER_BLOCKED = 2;
const PUSH_EVERY_MS = 60 * 1000;
const RING_MS = 45 * 1000; // الرنّة المحفوظة بتعيش ٤٥ ثانية // تنبيه واحد بالدقيقة بالكتير لنفس الشخص (إذا ما سحب رسائله)
const SOCKET_STALE_MS = 45 * 1000; // الموبايل بيبعت ping كل ٢٥ ثانية: إذا سكت ٤٥ ثانية فالاتصال ميت
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SUB_MS = 10 * 60 * 1000; // اشتراك «متصل/آخر ظهور» بيعيش ١٠ دقايق (الموبايل بيجدده)
const SUB_MAX = 50; // أكتر شي منخبّر هالعدد لما أتصل/أفصل
const UNKNOWN_MS = 10 * 60 * 1000; // حساب مش موجود: ما منرجع نسأل صندوقه ١٠ دقايق
// حدود بالذاكرة (الصندوق نسخة وحدة لكل حساب، فالعدّ دقيق ومجاني)
const LIMITS = {
  presence: 40,
  peers: 6,
  typing: 60,
  unsend: 60,
  // الدفعة ٦: المجموعات
  gcreate: 5,
  gadmin: 30,
  gpull: 120,
  ginfo: 30,
  gcall: 40,
  gsig: 240,
  gack: 120,
};
const GROUPS_PER_DAY = 20; // مجموعات جديدة باليوم لكل حساب
const GL_MAX = 50; // كم مجموعة منتذكّر إنها وصلتني فوراً على هالاتصال (لحد ما أأكّد)

function appInfo(env) {
  const min = Number(env.APP_MIN_BUILD || 0);
  const latest = Number(env.APP_LATEST_BUILD || 0);
  if (!min && !latest) return null;
  return { min, latest, url: env.APP_URL || '' };
}

function toB64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(s);
}

function fromB64(str) {
  if (typeof str !== 'string' || str.length === 0 || str.length > MAX_FRAME) return null;
  try {
    const bin = atob(str);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

export class Mailbox extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS messages (
        seq     INTEGER PRIMARY KEY AUTOINCREMENT,
        id      TEXT NOT NULL UNIQUE,   -- الرقم الفريد يلي عطاه المرسل
        body    BLOB NOT NULL,          -- الرسالة مشفّرة (السيرفر ما بيقدر يقراها)
        created INTEGER NOT NULL
      )
    `);
    // ١.٦أ: مين بعت الرسالة (رقم حسابه، لحتى الموبايل يعرف بأي جلسة يفكها)
    try {
      this.sql.exec('SELECT sender FROM messages LIMIT 0');
    } catch {
      this.sql.exec('ALTER TABLE messages ADD COLUMN sender TEXT');
    }
    this.sql.exec('CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT)');
    // الدفعة ١: جهات اتصال صاحب الصندوق (1) والمحظورين (2)
    this.sql.exec('CREATE TABLE IF NOT EXISTS peers (id TEXT PRIMARY KEY, st INTEGER NOT NULL)');
    // 0.10.0: مين مشترك بـ «متصل/آخر ظهور» تبعي (لحد until)
    this.sql.exec('CREATE TABLE IF NOT EXISTS subs (id TEXT PRIMARY KEY, until INTEGER NOT NULL)');
    // الدفعة ٦: مجموعات فيها رسائل جديدة وصاحب الصندوق مش متصل (لازم يسحبها)
    this.sql.exec('CREATE TABLE IF NOT EXISTS gpend (g TEXT PRIMARY KEY, at INTEGER NOT NULL)');
    // آخر «عم يكتب» لكل شخص (بالذاكرة بس، مش بالقاعدة)
    this.typingAt = new Map();
    this.counters = new Map(); // نوع → {n, start}
    this.unknown = new Map(); // حسابات مش موجودة → لأيمتى منتذكّر
    // «ping» من الموبايل بيرد عليه كلاود فلير بـ «pong» لحاله، بدون ما يصحّي الصندوق
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
  }

  // ───────────── الاتصال الدايم (١.٥) ─────────────

  /** فتح WebSocket (بيوصل لهون بس بعد ما الـ Worker يتأكد من الحساب). */
  async fetch(request) {
    if ((request.headers.get('upgrade') || '').toLowerCase() !== 'websocket') {
      return new Response('expected websocket', { status: 426 });
    }
    const me = request.headers.get('x-rasil-account') || '';
    if (!UUID_RE.test(me)) return new Response('no account', { status: 400 });
    // بصمة كلمة السر: موبايل قديم (قبل إعادة التسجيل) ما بيقدر يتصل، حتى لو السيرفر لسا متذكّره
    const auth = request.headers.get('x-rasil-auth') || '';
    if (auth) {
      const known = this.#getMeta('auth');
      if (!known) {
        this.#setMeta('auth', auth);
      } else if (known !== auth) {
        // مين الصح؟ القاعدة بتحكم (قراءة وحدة، بس لما يختلفوا)
        const row = await this.env.DB.prepare('SELECT auth_hash, banned FROM accounts WHERE id = ?')
          .bind(me)
          .first();
        if (!row || row.banned || row.auth_hash !== auth) return new Response('stale', { status: 401 });
        // إعادة التسجيل صارت بس الصندوق ما عرف (طلب الإعادة فشل): منكمّلها هلأ
        this.#wipe('reregister');
        this.#setMeta('auth', auth);
      }
    }
    // اتصال واحد بس لكل حساب: القديم (غالباً ميت) بيتسكّر
    for (const old of this.ctx.getWebSockets()) {
      // رسائل مجموعات وصلته فوراً وما أكّدها: يمكن ضاعت مع الخط الميت، منرجّع نعلّمها
      this.#keepLive(old);
      try {
        old.close(4000, 'replaced');
      } catch {
        // مسكّر أصلاً
      }
    }
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    // acceptWebSocket (مو accept): بيخلّي الصندوق ينام والاتصال مفتوح
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ me, at: Date.now() });
    this.#setMeta('active', '1');
    this.#setMeta('me', me);
    this.#delMeta('push_at'); // صار متصل: التنبيه الجاي (إذا راح) بيطلع فوراً
    const pending = this.sql.exec('SELECT COUNT(*) AS n FROM messages').one().n;
    const app = appInfo(this.env);
    const ready = { t: 'ready', pending };
    if (app) ready.app = app;
    const gp = this.#gpendList();
    if (gp.length > 0) ready.gp = gp;
    server.send(JSON.stringify(ready));
    this.#notifySubs(me, true);
    // الدفعة ٣: في حدا عم يرن عليه؟ (صحي من تنبيه المكالمة)
    const ring = this.#takeRing();
    if (ring) server.send(JSON.stringify({ t: 'call', from: ring.from, body: ring.body }));
    this.#flush(server);
    return new Response(null, { status: 101, webSocket: client });
  }

  /**
   * بيبعت الرسائل الناطرة بالترتيب، يلي لسا ما انبعتت على هالاتصال بس
   * (منتذكّر آخر رقم تسلسلي انبعت جوّا الاتصال نفسه). دفعة ٥٠، والباقي بعد الـ ack.
   */
  #flush(ws) {
    const att = ws.deserializeAttachment() || {};
    const last = att.last || 0;
    const rows = this.sql
      .exec('SELECT seq, id, sender, body FROM messages WHERE seq > ? ORDER BY seq LIMIT ?', last, SEND_BATCH)
      .toArray();
    if (rows.length === 0) return;
    for (const r of rows) {
      ws.send(
        JSON.stringify({
          t: 'msg',
          seq: r.seq,
          id: r.id,
          from: r.sender,
          body: toB64(new Uint8Array(r.body)),
        }),
      );
    }
    ws.serializeAttachment({ ...att, last: rows[rows.length - 1].seq });
  }

  /** أحدث اتصال مفتوح (القديم يلي عم يتسكّر ما بينحسب). */
  #socket() {
    let best = null;
    let bestAt = -1;
    for (const ws of this.ctx.getWebSockets()) {
      if (ws.readyState !== WebSocket.OPEN) continue;
      const at = ws.deserializeAttachment()?.at || 0;
      if (at > bestAt) {
        best = ws;
        bestAt = at;
      }
    }
    return best;
  }

  /** حد بسيط بالذاكرة لكل نوع طلب (بالدقيقة). */
  #allow(kind) {
    const max = LIMITS[kind];
    const t = Date.now();
    let c = this.counters.get(kind);
    if (!c || t - c.start >= 60 * 1000) {
      c = { n: 0, start: t };
      this.counters.set(kind, c);
    }
    c.n++;
    return c.n <= max;
  }

  /**
   * هل صاحب الصندوق متصل فعلاً؟ الاتصال ممكن يكون ميت بدون ما ينسكّر (النت راح فجأة).
   * منعرف من آخر «pong» ردّ عليه كلاود فلير لحاله (بدون ما يصحّي الصندوق).
   */
  #liveSocket() {
    const ws = this.#socket();
    if (!ws) return null;
    let last = ws.deserializeAttachment()?.at || 0;
    try {
      const pinged = this.ctx.getWebSocketAutoResponseTimestamp(ws);
      if (pinged) last = Math.max(last, pinged.getTime());
    } catch {
      // منكمّل بوقت الاتصال
    }
    return Date.now() - last < SOCKET_STALE_MS ? ws : null;
  }

  #delMeta(k) {
    if (this.#getMeta(k) !== null) this.sql.exec('DELETE FROM meta WHERE k = ?', k);
  }

  /**
   * «تنبيه فاضي» لموبايل صاحب الصندوق، إذا مو متصل وما نبّهناه بآخر دقيقة.
   * بيشتغل بالخلفية (ما بيأخّر جواب «انبعتت» للمرسل).
   */
  #maybeWake() {
    if (!this.env.FCM_SERVICE_ACCOUNT) return;
    const token = this.#getMeta('push_token');
    if (!token) return;
    const last = Number(this.#getMeta('push_at') || 0);
    if (Date.now() - last < PUSH_EVERY_MS) return;
    this.#setMeta('push_at', String(Date.now()));
    this.ctx.waitUntil(
      sendWake(this.env, token).then((r) => {
        // التطبيق انمسح أو الرمز تغيّر: منشيله (بيرجع يبعت الجديد أول ما يتصل)
        if (r === 'gone' && this.#getMeta('push_token') === token) this.#delMeta('push_token');
      }),
    );
  }

  #getMeta(k) {
    const row = this.sql.exec('SELECT v FROM meta WHERE k = ?', k).toArray()[0];
    return row ? row.v : null;
  }

  #setMeta(k, v) {
    if (this.#getMeta(k) !== v) {
      this.sql.exec('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', k, v);
    }
  }

  /**
   * هل هالصندوق لحساب حقيقي؟ (قبل ما نخزّن فيه رسالة من حدا)
   * أول مرة منسأل قاعدة البيانات (قراءة وحدة) ومنحفظ الجواب هون.
   */
  async #isActive(myId) {
    if (this.#getMeta('active') === '1') return true;
    const row = await this.env.DB.prepare('SELECT banned FROM accounts WHERE id = ?')
      .bind(myId)
      .first();
    if (!row || row.banned) return false;
    this.#setMeta('active', '1');
    return true;
  }

  /**
   * رسالة جاية من حساب تاني (من صندوقه، RPC). بتنحفظ بالترتيب،
   * وإذا صاحب الصندوق متصل هلأ بتوصله فوراً.
   */
  async deliver(myId, from, id, body, push = true) {
    if (!UUID_RE.test(myId) || !UUID_RE.test(from)) return { ok: false, error: 'bad_account' };
    if (!(await this.#isActive(myId))) return { ok: false, error: 'not_on_rasil' };
    // محظور: منرمي الرسالة بصمت (هو بيشوفها «انبعتت» بس، متل واتساب)
    if (this.#peerState(from) === PEER_BLOCKED) return { ok: true };
    let stored;
    try {
      stored = this.#store(id, from, body);
    } catch (e) {
      // ما منرجّع تفاصيل الخطأ الداخلية للموبايل
      return { ok: false, error: e?.message === 'bad_id' || e?.message === 'bad_body' ? e.message : 'bad_message' };
    }
    await this.#ensureAlarm();
    if (!stored) return { ok: true }; // نفس الرسالة مرة تانية: ولا شي جديد
    // منبعتها عالاتصال إذا موجود (حتى لو شكله ميت: ما منخسر شي إذا فشل)
    const ws = this.#socket();
    let flushed = false;
    if (ws) {
      try {
        this.#flush(ws); // بالترتيب، حتى لو في رسائل أقدم لسا ما انبعتت
        flushed = true;
      } catch {
        // الاتصال مات: الرسالة محفوظة
      }
    }
    // منصحّي الموبايل بس إذا ما في اتصال حي فعلاً
    if (push && !(flushed && this.#liveSocket())) this.#maybeWake();
    return { ok: true };
  }

  #store(id, from, body) {
    if (typeof id !== 'string' || id.length < 8 || id.length > 64) throw new Error('bad_id');
    if (body.byteLength === 0 || body.byteLength > MAX_BODY_BYTES) throw new Error('bad_body');
    const cursor = this.sql.exec(
      'INSERT OR IGNORE INTO messages (id, sender, body, created) VALUES (?, ?, ?, ?)',
      id,
      from,
      body,
      Date.now(),
    );
    return cursor.rowsWritten > 0;
  }

  async #handle(ws, msg) {
    const me = ws.deserializeAttachment()?.me;
    if (!me) return ws.close(1008, 'no_account');

    if (msg.t === 'send') {
      const id = msg.id;
      const r = await this.#sendOne(me, msg);
      return ws.send(JSON.stringify(r.ok ? { t: 'sent', id } : { t: 'error', id, error: r.error }));
    }

    if (msg.t === 'push') {
      // رمز FCM لهالموبايل. منكتبه بس إذا تغيّر (كتابة وحدة نادراً)
      const token = msg.token;
      if (token === '') {
        this.#delMeta('push_token');
      } else if (typeof token === 'string' && token.length >= 20 && token.length <= 4096 && /^[\x21-\x7e]+$/.test(token)) {
        this.#setMeta('push_token', token);
      }
      return;
    }

    if (msg.t === 'peers') {
      if (!this.#allow('peers')) return ws.send(JSON.stringify({ t: 'error', error: 'too_many_requests' }));
      this.#setPeers(msg.allow, msg.block);
      return ws.send(JSON.stringify({ t: 'peers_ok' }));
    }

    if (msg.t === 'privacy') {
      if (['all', 'contacts', 'nobody'].includes(msg.seen)) this.#setMeta('seen_policy', msg.seen);
      return;
    }

    if (msg.t === 'typing') {
      const to = msg.to;
      if (typeof to !== 'string' || !UUID_RE.test(to) || to === me) return;
      // ما منبعت «عم يكتب» إلا لجهات اتصالي (ومش للمحظورين)
      if (this.#peerState(to) !== PEER_ALLOWED) return;
      if (!this.#allow('typing')) return;
      const on = msg.on === true;
      if (on) {
        const last = this.typingAt.get(to) || 0;
        if (Date.now() - last < TYPING_EVERY_MS) return;
        this.typingAt.set(to, Date.now());
      } else {
        this.typingAt.delete(to);
      }
      try {
        const box = this.env.MAILBOX.get(this.env.MAILBOX.idFromName(to));
        // a: 'voice' = عم يسجّل رسالة صوتية (بدل «يكتب»)
        await box.ephemeral(me, { t: 'typing', from: me, on, ...(msg.a === 'voice' ? { a: 'voice' } : {}) });
      } catch {
        // مش مهم: «عم يكتب» ما بينخزّن
      }
      return;
    }

    if (msg.t === 'call') {
      const r = await this.#callOut(me, msg);
      if (!r.ok) ws.send(JSON.stringify({ t: 'call_err', to: msg.to, error: r.error, ...(msg.live === true ? { live: true } : {}) }));
      return;
    }

    if (msg.t === 'presence') {
      const of = msg.of;
      if (typeof of !== 'string' || !UUID_RE.test(of) || of === me) return;
      const hidden = { t: 'presence', of, hidden: true };
      if (msg.sub === false) {
        // إلغاء الاشتراك: بيخلص لحاله خلال ١٠ دقايق، ما في داعي لطلب لصندوقه
        return;
      }
      if (!this.#allow('presence')) return ws.send(JSON.stringify(hidden));
      // متل واتساب: إذا أنا مخبّي آخر ظهوري، ما بشوف آخر ظهور غيري
      if (this.#getMeta('seen_policy') === 'nobody' || this.#peerState(of) === PEER_BLOCKED) {
        return ws.send(JSON.stringify(hidden));
      }
      let r = null;
      try {
        const box = this.env.MAILBOX.get(this.env.MAILBOX.idFromName(of));
        r = await box.presenceFor(me, msg.sub === true);
      } catch {
        r = null;
      }
      return ws.send(JSON.stringify(r ? { t: 'presence', of, online: r.online, seen: r.seen } : hidden));
    }

    if (msg.t === 'unsend') {
      // المرسل حذف رسالة لسا ما وصلت: منشيلها من صندوق المستلم (بس إذا هو مرسلها)
      const to = msg.to;
      const id = msg.id;
      if (typeof to !== 'string' || !UUID_RE.test(to) || typeof id !== 'string' || !UUID_RE.test(id)) return;
      if (!this.#allow('unsend')) return;
      let removed = 0;
      try {
        const box = this.env.MAILBOX.get(this.env.MAILBOX.idFromName(to));
        removed = (await box.remove(id, me)).removed;
      } catch {
        removed = 0;
      }
      return ws.send(JSON.stringify({ t: 'unsent', id, removed }));
    }

    if (typeof msg.t === 'string' && msg.t.startsWith('g')) {
      return this.#groupOp(ws, me, msg);
    }

    if (msg.t === 'ack') {
      await this.ack(msg.ids);
      // إذا لسا في رسائل ناطرة ما انبعتت، منبعت الدفعة الجاية
      this.#flush(ws);
      return;
    }
  }

  /**
   * رسالة من صاحب هالصندوق لحساب تاني (عبر الاتصال الدايم، أو من الخلفية بـ pull).
   * {id, to, body, push}
   */
  async #sendOne(me, msg) {
    const id = msg?.id;
    if (typeof id !== 'string' || !UUID_RE.test(id)) return { ok: false, error: 'bad_id' };
    if (typeof msg.to !== 'string' || !UUID_RE.test(msg.to) || msg.to === me) {
      return { ok: false, error: 'bad_to' };
    }
    if (this.env.SEND_LIMIT) {
      try {
        const { success } = await this.env.SEND_LIMIT.limit({ key: 'send:' + me });
        if (!success) return { ok: false, error: 'too_many_requests' };
      } catch {
        // منكمّل
      }
    }
    const body = fromB64(msg.body);
    if (!body) return { ok: false, error: 'bad_body' };
    // حساب عرفنا من شوي إنو مش موجود: ما منصحّي صندوقه كل مرة
    const unknownUntil = this.unknown.get(msg.to);
    if (unknownUntil && unknownUntil > Date.now()) return { ok: false, error: 'not_on_rasil' };
    const box = this.env.MAILBOX.get(this.env.MAILBOX.idFromName(msg.to));
    try {
      const r = await box.deliver(msg.to, me, id, body, msg.push !== false);
      if (r?.error === 'not_on_rasil') {
        if (this.unknown.size > 1000) this.unknown.clear();
        this.unknown.set(msg.to, Date.now() + UNKNOWN_MS);
      }
      return r;
    } catch {
      return { ok: false, error: 'retry' };
    }
  }

  /** رسائل من الموبايل عبر الاتصال. */
  async webSocketMessage(ws, message) {
    // أي شي كبير أو مو نص منسكّر الاتصال عليه
    if (typeof message !== 'string' || message.length > MAX_FRAME) {
      return ws.close(1009, 'too_big');
    }
    let msg;
    try {
      msg = JSON.parse(message);
    } catch {
      return;
    }
    if (msg && typeof msg === 'object') await this.#handle(ws, msg);
  }

  async webSocketClose(ws, code) {
    try {
      ws.close(code === 1005 || code === 1006 ? 1000 : code, 'bye');
    } catch {
      // مسكّر أصلاً
    }
    this.#wentOffline(ws);
  }

  async webSocketError(ws) {
    try {
      ws.close(1011, 'error');
    } catch {
      // مسكّر أصلاً
    }
    this.#wentOffline(ws);
  }

  /** اتصال سكّر: إذا ما في غيره مفتوح، منسجّل آخر ظهور ومنخبّر المشتركين. */
  #wentOffline(ws) {
    this.#keepLive(ws);
    if (this.#socket()) return; // في اتصال أحدث (الموبايل رجع اتصل): لسا متصل
    this.#setMeta('seen_at', String(Date.now())); // آخر ظهور
    const me = ws.deserializeAttachment()?.me || this.#getMeta('me');
    if (me && UUID_RE.test(me)) this.#notifySubs(me, false);
  }

  /** بيحط رسالة بالصندوق. إذا نفس الرقم الفريد موجود، ما بتتكرر. */
  async put(id, body) {
    if (typeof id !== 'string' || id.length < 8 || id.length > 64) {
      throw new Error('bad_id');
    }
    const bytes = body instanceof Uint8Array ? body : new Uint8Array(body);
    if (bytes.byteLength === 0 || bytes.byteLength > MAX_BODY_BYTES) {
      throw new Error('bad_body');
    }
    const cursor = this.sql.exec(
      'INSERT OR IGNORE INTO messages (id, body, created) VALUES (?, ?, ?)',
      id,
      bytes,
      Date.now(),
    );
    await this.#ensureAlarm();
    return { stored: cursor.rowsWritten > 0 };
  }

  /** بيجيب الرسائل يلي ناطرة، بالترتيب. */
  async list(limit = 100) {
    const n = Math.max(1, Math.min(500, Number(limit) || 100));
    return this.sql
      .exec('SELECT seq, id, body FROM messages ORDER BY seq LIMIT ?', n)
      .toArray()
      .map((r) => ({ seq: r.seq, id: r.id, body: new Uint8Array(r.body) }));
  }

  /**
   * الموبايل صحي من تنبيه (١.٧) وعم يسحب رسائله بدون اتصال دايم.
   * بيمسح يلي استلمها (ack)، وبيرجّع الدفعة الجاية بالترتيب.
   */
  async pull(ackIds, me = null, sends = [], calls = []) {
    if (Array.isArray(ackIds) && ackIds.length > 0) await this.ack(ackIds);
    // الموبايل صحي بالخلفية وعنده شي يبعته (غالباً علامة «وصلت»): وحدة ورا التانية
    const sent = [];
    if (me && UUID_RE.test(me) && Array.isArray(sends)) {
      for (const m of sends.slice(0, 5)) {
        const r = await this.#sendOne(me, m);
        sent.push(r.ok ? { id: m?.id, ok: true } : { id: m?.id, ok: false, error: r.error });
        if (!r.ok) break; // الترتيب مضمون: إذا وحدة فشلت ما منبعت يلي بعدها
      }
    }
    // الدفعة ٣: رد على مكالمة من الخلفية (مثلاً «رفض» من الإشعار)
    if (me && UUID_RE.test(me) && Array.isArray(calls)) {
      for (const c of calls.slice(0, 3)) await this.#callOut(me, c);
    }
    const ring = this.#takeRing();
    this.#delMeta('push_at'); // سحب رسائله: الرسالة الجاية بتنبّهه فوراً
    const rows = this.sql
      .exec('SELECT seq, id, sender, body FROM messages ORDER BY seq LIMIT ?', SEND_BATCH + 1)
      .toArray();
    const more = rows.length > SEND_BATCH;
    return {
      ring: ring ? { from: ring.from, body: ring.body } : null,
      gp: this.#gpendList(),
      sent,
      msgs: rows.slice(0, SEND_BATCH).map((r) => ({
        seq: r.seq,
        id: r.id,
        from: r.sender,
        body: toB64(new Uint8Array(r.body)),
      })),
      more,
    };
  }

  /** صاحب الصندوق أكّد إنو استلمها: منمسحها فوراً. */
  async ack(ids) {
    if (!Array.isArray(ids)) return { removed: 0 };
    let removed = 0;
    for (const id of ids.slice(0, 500)) {
      removed += this.sql.exec('DELETE FROM messages WHERE id = ?', String(id)).rowsWritten;
    }
    return { removed };
  }

  // ───────────── الدفعة ٣: المكالمات ─────────────

  /** إشارة مكالمة من صاحب الصندوق لحدا تاني. */
  async #callOut(me, msg) {
    const to = msg?.to;
    if (typeof to !== 'string' || !UUID_RE.test(to) || to === me) return { ok: false, error: 'bad_to' };
    if (typeof msg.body !== 'string' || msg.body.length === 0 || msg.body.length > MAX_FRAME) {
      return { ok: false, error: 'bad_body' };
    }
    // بس لجهات اتصالي (ما حدا بيرن على غريب، ولا على محظور)
    if (this.#peerState(to) !== PEER_ALLOWED) return { ok: false, error: 'not_contact' };
    if (this.env.CALL_LIMIT) {
      try {
        const { success } = await this.env.CALL_LIMIT.limit({ key: 'call:' + me });
        if (!success) return { ok: false, error: 'too_many_requests' };
      } catch {
        // منكمّل
      }
    }
    try {
      const box = this.env.MAILBOX.get(this.env.MAILBOX.idFromName(to));
      return await box.callIn(me, {
        body: msg.body,
        ring: msg.ring === true,
        end: msg.end === true,
        live: msg.live === true,
      });
    } catch {
      return { ok: false, error: 'retry' };
    }
  }

  /** إشارة مكالمة جاية من حساب تاني (RPC). */
  async callIn(from, f) {
    if (!UUID_RE.test(from)) return { ok: false, error: 'bad_from' };
    // محظور أو مش من جهات اتصالي: ما بترن (والمتصل ما بيعرف ليش)
    if (this.#peerState(from) !== PEER_ALLOWED) return { ok: true };
    const ws = this.#liveSocket();
    if (ws) {
      try {
        ws.send(JSON.stringify({ t: 'call', from, body: f.body }));
        return { ok: true };
      } catch {
        // الاتصال مات: منكمّل كأنو مش متصل
      }
    }
    if (f.ring || f.end) {
      // مش متصل: منحفظ الرنّة (أو إنهاءها، ليوقف الرنين عنده) ومنصحّيه
      // (بدون حد الدقيقة تبع الرسائل)
      // دعوة سبورة/مشاهدة (live) ما بتدعس على مكالمة ناطرة
      if (f.live && this.#callWaiting()) return { ok: true };
      this.#setMeta('ring', JSON.stringify({ from, body: f.body, at: Date.now(), ...(f.live ? { live: 1 } : {}) }));
      const token = this.#getMeta('push_token');
      if (token && this.env.FCM_SERVICE_ACCOUNT) {
        this.ctx.waitUntil(sendCallWake(this.env, token));
      }
    }
    return { ok: true };
  }

  /** في مكالمة (مش دعوة) لسا ناطرة؟ */
  #callWaiting() {
    try {
      const r = JSON.parse(this.#getMeta('ring') || 'null');
      return !!r && !r.live && Date.now() - r.at < RING_MS;
    } catch {
      return false;
    }
  }

  /** الرنّة المحفوظة (إذا لسا جديدة). بتنمسح أول ما تنقرا. */
  #takeRing() {
    const raw = this.#getMeta('ring');
    if (!raw) return null;
    this.#delMeta('ring');
    try {
      const r = JSON.parse(raw);
      return Date.now() - r.at < RING_MS ? r : null;
    } catch {
      return null;
    }
  }

  // ───────────── الدفعة ١: جهات الاتصال، الحظر، الحضور ─────────────

  #peerState(id) {
    const row = this.sql.exec('SELECT st FROM peers WHERE id = ?', id).toArray()[0];
    return row ? row.st : 0;
  }

  /** القائمة كاملة من الموبايل. منكتب بس الفرق (أقل كتابة ممكنة). */
  #setPeers(allow, block) {
    const clean = (a) =>
      Array.isArray(a) ? [...new Set(a.filter((x) => typeof x === 'string' && UUID_RE.test(x)))].slice(0, MAX_PEERS) : [];
    const want = new Map();
    for (const id of clean(allow)) want.set(id, PEER_ALLOWED);
    for (const id of clean(block)) want.set(id, PEER_BLOCKED); // الحظر أقوى
    const have = new Map(this.sql.exec('SELECT id, st FROM peers').toArray().map((r) => [r.id, r.st]));
    for (const [id] of have) {
      if (!want.has(id)) this.sql.exec('DELETE FROM peers WHERE id = ?', id);
    }
    for (const [id, st] of want) {
      if (have.get(id) !== st) this.sql.exec('INSERT OR REPLACE INTO peers (id, st) VALUES (?, ?)', id, st);
    }
  }

  /** «عم يكتب» من حساب تاني (RPC). بيوصل بس إذا أنا متصل هلأ، وما بينخزّن. */
  async ephemeral(from, frame) {
    if (!UUID_RE.test(from) || this.#peerState(from) !== PEER_ALLOWED) return;
    const ws = this.#liveSocket();
    if (!ws) return;
    try {
      ws.send(JSON.stringify(frame));
    } catch {
      // الاتصال مات
    }
  }

  /** هل مسموح لهالشخص يشوف «متصل/آخر ظهور» تبعي؟ (حسب إعدادي) */
  #canSee(asker) {
    const st = this.#peerState(asker);
    if (st === PEER_BLOCKED) return false;
    const policy = this.#getMeta('seen_policy') || 'contacts';
    if (policy === 'nobody') return false;
    if (policy === 'contacts' && st !== PEER_ALLOWED) return false;
    return true;
  }

  /** حالتي هلأ: متصل؟ وآخر ظهور. */
  #myPresence() {
    const live = this.#liveSocket();
    let seen = Number(this.#getMeta('seen_at') || 0);
    const ws = this.#socket();
    if (ws) {
      try {
        const t = this.ctx.getWebSocketAutoResponseTimestamp(ws);
        if (t) seen = Math.max(seen, t.getTime());
      } catch {
        // منكمّل
      }
    }
    return { online: !!live, seen: seen || null };
  }

  /**
   * حساب تاني بدو يعرف إذا أنا متصل وآخر ظهوري (RPC). حسب إعدادي.
   * sub: كمان خبّرو لحالك لما أتصل أو أفصل (١٠ دقايق).
   */
  async presenceFor(asker, sub = false) {
    if (!UUID_RE.test(asker)) return null;
    if (!this.#canSee(asker)) return null;
    if (sub) {
      const until = Date.now() + SUB_MS;
      const row = this.sql.exec('SELECT until FROM subs WHERE id = ?', asker).toArray()[0];
      // منكتب بس إذا الاشتراك جديد أو قرب يخلص (أقل كتابة)
      if (!row || row.until - Date.now() < SUB_MS / 2) {
        this.sql.exec('INSERT OR REPLACE INTO subs (id, until) VALUES (?, ?)', asker, until);
      }
    }
    return this.#myPresence();
  }

  /** خبّر المشتركين (يلي لسا مسموحلهم) إنو حالتي تغيّرت. بالخلفية. */
  #notifySubs(me, online) {
    const t = Date.now();
    const rows = this.sql.exec('SELECT id, until FROM subs').toArray();
    if (rows.length === 0) return;
    const live = [];
    for (const r of rows) {
      if (r.until <= t) this.sql.exec('DELETE FROM subs WHERE id = ?', r.id);
      else if (live.length < SUB_MAX && this.#canSee(r.id)) live.push(r.id);
    }
    if (live.length === 0) return;
    const p = online ? { online: true, seen: t } : this.#myPresence();
    const frame = { t: 'presence', of: me, online: !!p.online, seen: p.seen };
    for (const id of live) {
      this.ctx.waitUntil(
        this.env.MAILBOX.get(this.env.MAILBOX.idFromName(id))
          .presencePush(me, frame)
          .catch(() => {}),
      );
    }
  }

  /** حالة حدا أنا مشترك فيه تغيّرت (RPC). بتوصل بس إذا أنا متصل هلأ. */
  async presencePush(from, frame) {
    if (!UUID_RE.test(from)) return;
    // متل واتساب: إذا أنا مخبّي آخر ظهوري ما بشوف تبع غيري، والمحظور ما بشوفه
    if (this.#getMeta('seen_policy') === 'nobody' || this.#peerState(from) === PEER_BLOCKED) return;
    const ws = this.#liveSocket();
    if (!ws) return;
    try {
      ws.send(JSON.stringify(frame));
    } catch {
      // الاتصال مات
    }
  }

  /** المرسل حذف رسالة لسا ما وصلت: منشيلها من الصندوق (بس إذا هو فعلاً مرسلها). */
  async remove(id, from = null) {
    if (from === null) {
      return { removed: this.sql.exec('DELETE FROM messages WHERE id = ?', String(id)).rowsWritten };
    }
    return {
      removed: this.sql.exec('DELETE FROM messages WHERE id = ? AND sender = ?', String(id), String(from)).rowsWritten,
    };
  }

  // ───────────── الدفعة ٦: المجموعات ─────────────

  #group(g) {
    return this.env.GROUP.get(this.env.GROUP.idFromName(g));
  }

  #gpendList() {
    return this.sql.exec('SELECT g FROM gpend ORDER BY at LIMIT 200').toArray().map((r) => r.g);
  }

  #gpendAdd(g) {
    this.sql.exec('INSERT OR IGNORE INTO gpend (g, at) VALUES (?, ?)', g, Date.now());
  }

  /** اتصال سكّر: المجموعات يلي وصلته منها رسائل فوراً وما أكّدها، منعلّمها للسحب. */
  #keepLive(ws) {
    let att;
    try {
      att = ws.deserializeAttachment() || {};
    } catch {
      return;
    }
    const gl = att.gl || {};
    const keys = Object.keys(gl);
    if (keys.length === 0) return;
    for (const g of keys) if (GID_RE.test(g)) this.#gpendAdd(g);
    try {
      ws.serializeAttachment({ ...att, gl: {} });
    } catch {
      // مسكّر
    }
  }

  /**
   * رسالة أو حدث من مجموعة (RPC من GroupBox). إذا أنا متصل: بتوصلني فوراً (live).
   * إذا لا: منعلّم المجموعة ومنصحّيني. المجموعة بتوقف تبعتلي لحتى إسحب.
   */
  async gdeliver(myId, g, frame, push = true) {
    if (!UUID_RE.test(myId) || !GID_RE.test(g) || typeof frame !== 'string') return { live: false };
    if (!(await this.#isActive(myId))) return { live: false, gone: true };
    const ws = this.#liveSocket();
    if (ws) {
      try {
        ws.send(frame);
        const att = ws.deserializeAttachment() || {};
        const gl = { ...(att.gl || {}) };
        if (!(g in gl) && Object.keys(gl).length >= GL_MAX) {
          // كتير: منعلّم هي للسحب بدل ما نتذكّرها
          this.#gpendAdd(g);
        } else {
          gl[g] = 1;
          ws.serializeAttachment({ ...att, gl });
        }
        return { live: true };
      } catch {
        // الاتصال مات: متل المسكّر
      }
    }
    this.#gpendAdd(g);
    if (push) this.#maybeWake();
    return { live: false };
  }

  /** هالشخص بيقدر يضيفني لمجموعة؟ (لازم يكون من جهات اتصالي، ومش محظور) */
  async groupAllowed(myId, by) {
    if (!UUID_RE.test(myId) || !UUID_RE.test(by)) return false;
    if (!(await this.#isActive(myId))) return false;
    return this.#peerState(by) === PEER_ALLOWED;
  }

  /** خبر مكالمة جماعية (RPC من GroupBox). بيوصل بس إذا أنا متصل هلأ. */
  async gcallIn(myId, g, payload) {
    if (!UUID_RE.test(myId) || !GID_RE.test(g)) return;
    const ws = this.#liveSocket();
    if (!ws) return;
    try {
      ws.send(JSON.stringify({ t: 'gcall', g, ...payload }));
    } catch {
      // الاتصال مات
    }
  }

  /** سحب رسائل مجموعة من الخلفية (POST /v1/groups/pull، بعد التنبيه). */
  async gpullFor(me, g, after) {
    if (!UUID_RE.test(me) || !GID_RE.test(g)) return { ok: false, error: 'bad_request' };
    let r;
    try {
      r = await this.#group(g).pull(me, after);
    } catch {
      return { ok: false, error: 'retry' };
    }
    if (!r.ok || !r.more) this.sql.exec('DELETE FROM gpend WHERE g = ?', g);
    return r;
  }

  #groupsToday() {
    const day = new Date().toISOString().slice(0, 10);
    const raw = this.#getMeta('gcreated') || '';
    const [d, n] = raw.split(':');
    return { day, n: d === day ? Number(n) || 0 : 0 };
  }

  async #groupOp(ws, me, msg) {
    const reply = (o) => {
      try {
        ws.send(JSON.stringify(o));
      } catch {
        // مسكّر
      }
    };
    const rid = typeof msg.rid === 'string' && msg.rid.length <= 64 ? msg.rid : null;
    const g = msg.g;

    if (msg.t === 'gcreate') {
      if (!this.#allow('gcreate')) return reply({ t: 'gres', rid, ok: false, error: 'too_many_requests' });
      const today = this.#groupsToday();
      if (today.n >= GROUPS_PER_DAY) return reply({ t: 'gres', rid, ok: false, error: 'too_many_requests' });
      const gid = newGid();
      let r;
      try {
        r = await this.#group(gid).create(gid, me, msg.ids);
      } catch {
        return reply({ t: 'gres', rid, ok: false, error: 'retry' });
      }
      if (r.ok) this.#setMeta('gcreated', `${today.day}:${today.n + 1}`);
      return reply({ t: 'gres', rid, ...r });
    }

    if (typeof g !== 'string' || !GID_RE.test(g)) {
      return reply(msg.t === 'gsend' ? { t: 'error', id: msg.id, error: 'bad_to' } : { t: 'gres', rid, ok: false, error: 'bad_group' });
    }

    if (msg.t === 'gsend') {
      const id = msg.id;
      if (typeof id !== 'string' || !UUID_RE.test(id)) return reply({ t: 'error', id, error: 'bad_id' });
      if (this.env.SEND_LIMIT) {
        try {
          const { success } = await this.env.SEND_LIMIT.limit({ key: 'send:' + me });
          if (!success) return reply({ t: 'error', id, error: 'too_many_requests' });
        } catch {
          // منكمّل
        }
      }
      const body = fromB64(msg.body);
      if (!body) return reply({ t: 'error', id, error: 'bad_body' });
      let r;
      try {
        r = await this.#group(g).post(me, id, body, msg.push !== false);
      } catch {
        return reply({ t: 'error', id, error: 'retry' });
      }
      return reply(r.ok ? { t: 'sent', id, g, seq: r.seq } : { t: 'error', id, error: r.error || 'retry' });
    }

    if (msg.t === 'gpull') {
      if (!this.#allow('gpull')) return reply({ t: 'gmsgs', g, ok: false, error: 'too_many_requests' });
      const r = await this.gpullFor(me, g, msg.after);
      // ما بقى عليّ شي من هالمجموعة على هالاتصال
      if (r.ok && !r.more) {
        const att = ws.deserializeAttachment() || {};
        if (att.gl && g in att.gl) {
          const gl = { ...att.gl };
          delete gl[g];
          ws.serializeAttachment({ ...att, gl });
        }
      }
      return reply({ t: 'gmsgs', g, ...r });
    }

    if (msg.t === 'gack') {
      // استلمت لهون: المجموعة بتقدر تنظّف، وما عاد لازم سحب إذا انقطع الخط
      const att = ws.deserializeAttachment() || {};
      if (att.gl && g in att.gl) {
        const gl = { ...att.gl };
        delete gl[g];
        ws.serializeAttachment({ ...att, gl });
      }
      if (!this.#allow('gack')) return;
      try {
        await this.#group(g).ack(me, msg.seq);
      } catch {
        // مش مهم: التنظيف بيصير بعدين
      }
      return;
    }

    if (msg.t === 'ginfo') {
      if (!this.#allow('ginfo')) return reply({ t: 'ginfo', g, ok: false, error: 'too_many_requests' });
      try {
        return reply({ t: 'ginfo', g, ...(await this.#group(g).info(me)) });
      } catch {
        return reply({ t: 'ginfo', g, ok: false, error: 'retry' });
      }
    }

    if (msg.t === 'gsig') {
      if (!this.#allow('gsig')) return;
      try {
        const r = await this.#group(g).callSignal(me, msg.to, msg.body);
        if (!r.ok) reply({ t: 'gcall', g, op: 'sig_err', to: msg.to, error: r.error });
      } catch {
        reply({ t: 'gcall', g, op: 'sig_err', to: msg.to, error: 'retry' });
      }
      return;
    }

    if (msg.t === 'gcall') {
      if (!this.#allow('gcall')) return reply({ t: 'gres', rid, ok: false, error: 'too_many_requests' });
      const box = this.#group(g);
      let r;
      try {
        if (msg.op === 'join') r = await box.callJoin(me, msg.video === true);
        else if (msg.op === 'leave') r = await box.callLeave(me);
        else if (msg.op === 'beat') r = await box.callBeat(me);
        else if (msg.op === 'state') r = await box.callState(me);
        else r = { ok: false, error: 'bad_request' };
      } catch {
        r = { ok: false, error: 'retry' };
      }
      return reply({ t: 'gres', rid, g, op: msg.op, ...r });
    }

    if (['gadd', 'gremove', 'gleave', 'grole'].includes(msg.t)) {
      if (!this.#allow('gadmin')) return reply({ t: 'gres', rid, ok: false, error: 'too_many_requests' });
      const box = this.#group(g);
      let r;
      try {
        if (msg.t === 'gadd') r = await box.add(me, msg.ids);
        else if (msg.t === 'gremove') r = await box.remove(me, msg.id);
        else if (msg.t === 'gleave') r = await box.remove(me, me);
        else r = await box.setRole(me, msg.id, msg.role === 1 ? 1 : 0);
      } catch {
        r = { ok: false, error: 'retry' };
      }
      if (msg.t === 'gleave' && r.ok) this.sql.exec('DELETE FROM gpend WHERE g = ?', g);
      return reply({ t: 'gres', rid, g, ...r });
    }
  }

  /**
   * الحساب تغيّر (RPC من السيرفر):
   *  'reregister': موبايل جديد لنفس الرقم. authHash = بصمة كلمة سر الموبايل الجديد.
   *  'delete': المستخدم حذف حسابه.   'ban': الحساب انحظر من لوحة التحكم.
   * منسكّر كل الاتصالات، ومنمسح الرسائل ورمز الإشعارات وجهات الاتصال والرنّة.
   */
  async reset(kind, authHash = null) {
    for (const ws of this.ctx.getWebSockets()) {
      try {
        ws.close(4001, kind === 'reregister' ? 'replaced' : 'gone');
      } catch {
        // مسكّر أصلاً
      }
    }
    this.#wipe(kind);
    if (kind === 'reregister' && authHash) this.#setMeta('auth', authHash);
    return { ok: true };
  }

  #wipe(kind) {
    this.sql.exec('DELETE FROM messages');
    this.sql.exec('DELETE FROM peers');
    this.sql.exec('DELETE FROM subs');
    // إعادة تسجيل: المجموعات يلي فيها جديد بتضل معلّمة. السيرفر وقّف يبعتله لحتى يسحب (wake = 1)،
    // فبلا هالعلامة الموبايل الجديد ما بيعرف إنه لازم يسحب، وبيضل ما يوصله شي من المجموعة.
    if (kind !== 'reregister') this.sql.exec('DELETE FROM gpend');
    for (const k of ['push_token', 'push_at', 'ring', 'seen_policy', 'auth']) this.#delMeta(k);
    if (kind !== 'reregister') this.#delMeta('active');
    this.typingAt.clear();
  }

  /** موبايل جديد لنفس الحساب: الرسائل القديمة ما عاد حدا بيقدر يفكها، فمنمسحها كلها. */
  async clear() {
    return { removed: this.sql.exec('DELETE FROM messages').rowsWritten };
  }

  /** عدد الرسائل الناطرة. */
  async count() {
    return this.sql.exec('SELECT COUNT(*) AS n FROM messages').one().n;
  }

  /** فحص سريع للسيرفر: بيحط رسالة وهمية، بيقراها، وبيمسحها. */
  async selfTest() {
    const id = 'health-' + crypto.randomUUID();
    await this.put(id, new Uint8Array([1, 2, 3]));
    const found = (await this.list(500)).some((m) => m.id === id);
    const { removed } = await this.ack([id]);
    return found && removed === 1;
  }

  /** التنظيف اليومي: مسح يلي صارلها أكتر من ٣٠ يوم. */
  async alarm() {
    this.sql.exec('DELETE FROM messages WHERE created < ?', Date.now() - MAX_AGE_MS);
    const left = this.sql.exec('SELECT COUNT(*) AS n FROM messages').one().n;
    if (left > 0) {
      await this.ctx.storage.setAlarm(Date.now() + CLEANUP_EVERY_MS);
    }
  }

  async #ensureAlarm() {
    if ((await this.ctx.storage.getAlarm()) === null) {
      await this.ctx.storage.setAlarm(Date.now() + CLEANUP_EVERY_MS);
    }
  }
}
