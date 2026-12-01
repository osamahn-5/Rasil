// صندوق بريد رَسيل: واحد لكل مستخدم (Durable Object).
// الرسائل بتقعد هون مشفّرة لحد ما يستلمها صاحبها، وبعدها بتنمسح فوراً.
// يلي ما بتوصل بتنمسح لحالها بعد ٣٠ يوم.
// الترتيب مضمون: كل رسالة بتاخد رقم تسلسلي (seq) حسب وقت وصولها.

import { DurableObject } from 'cloudflare:workers';

const MAX_AGE_MS = 30 * 24 * 60 * 60 * 1000; // ٣٠ يوم
const CLEANUP_EVERY_MS = 24 * 60 * 60 * 1000; // تنظيف مرة باليوم
const MAX_BODY_BYTES = 64 * 1024; // رسالة نصية مشفّرة ما بتوصل لهالحجم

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
    // «ping» من الموبايل بيرد عليه كلاود فلير بـ «pong» لحاله، بدون ما يصحّي الصندوق
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));
  }

  // ───────────── الاتصال الدايم (١.٥) ─────────────

  /** فتح WebSocket (بيوصل لهون بس بعد ما الـ Worker يتأكد من الحساب). */
  async fetch(request) {
    if ((request.headers.get('upgrade') || '').toLowerCase() !== 'websocket') {
      return new Response('expected websocket', { status: 426 });
    }
    // اتصال واحد بس لكل حساب: القديم (غالباً ميت) بيتسكّر
    for (const old of this.ctx.getWebSockets()) {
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
    const pending = this.sql.exec('SELECT COUNT(*) AS n FROM messages').one().n;
    server.send(JSON.stringify({ t: 'ready', pending }));
    return new Response(null, { status: 101, webSocket: client });
  }

  /** رسائل من الموبايل عبر الاتصال (الإرسال والاستلام بيجوا بـ ١.٦). */
  async webSocketMessage(ws, message) {
    // أي شي كبير أو مو نص منسكّر الاتصال عليه
    if (typeof message !== 'string' || message.length > 1024) {
      ws.close(1009, 'too_big');
    }
  }

  async webSocketClose(ws, code) {
    try {
      ws.close(code === 1005 || code === 1006 ? 1000 : code, 'bye');
    } catch {
      // مسكّر أصلاً
    }
  }

  async webSocketError(ws) {
    try {
      ws.close(1011, 'error');
    } catch {
      // مسكّر أصلاً
    }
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

  /** صاحب الصندوق أكّد إنو استلمها: منمسحها فوراً. */
  async ack(ids) {
    if (!Array.isArray(ids)) return { removed: 0 };
    let removed = 0;
    for (const id of ids.slice(0, 500)) {
      removed += this.sql.exec('DELETE FROM messages WHERE id = ?', String(id)).rowsWritten;
    }
    return { removed };
  }

  /** المرسل حذف رسالة لسا ما وصلت: منشيلها من الصندوق. */
  async remove(id) {
    return { removed: this.sql.exec('DELETE FROM messages WHERE id = ?', String(id)).rowsWritten };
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
