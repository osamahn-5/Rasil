// الدفعة ٦ (السيرفر 0.12.0): المجموعات لحد ٢٥٦ عضو، والمكالمات الجماعية.
//
// لكل مجموعة «صندوق» واحد (Durable Object) فيه:
//   - الأعضاء ودورهم (عضو / مشرف).
//   - سجل مرتّب: كل رسالة بتاخد رقم تسلسلي (seq)، فالترتيب نفسه عند كل الأعضاء.
//   - أحداث المجموعة (إنشاء، إضافة، إزالة، خروج، مشرف، مكالمة) جوّا نفس السجل، فبتوصل
//     بالترتيب الصح مع الرسائل.
//
// التشفير (على الموبايلات بس): كل عضو إلو «مفتاح مرسل» (Sender Keys من libsignal) بيوصل
// لكل عضو مرة وحدة بجلسة سيغنال الثنائية. بعدها كل رسالة بتنشفّر مرة وحدة، والسيرفر
// بيشوف بايتات مقفولة بس. حتى اسم المجموعة مشفّر (رسالة جوّا المجموعة).
// السيرفر بيعرف مين بالمجموعة (لازم ليوصّل الرسائل)، متل واتساب.
//
// التوصيل (القاعدة الذهبية ٢ و٣):
//   - العضو المتصل: الرسالة بتوصله فوراً عبر صندوقه (طلب واحد).
//   - العضو المسكّر: صندوقه بيعلّم «في جديد بهالمجموعة» وبيصحّيه بتنبيه فاضي، والمجموعة
//     بتوقف تبعتله (wake = 1) لحتى يسحب. يعني ١٠٠ رسالة لعضو مسكّر = طلب واحد، مش ١٠٠.
//   - السحب: دفعة ١٠٠ رسالة بطلب واحد، من بعد آخر رقم عنده.
//   - التنظيف: الرسائل بتنمسح لما كل الأعضاء يستلموها (acked)، أو بعد ٣٠ يوم.
//
// المكالمات الجماعية: مباشرة بين الموبايلات (WebRTC بين كل اتنين)، لحد ٨ أشخاص.
// السيرفر بيعرف بس مين بالمكالمة هلأ، وبيمرّر إشاراتها المشفّرة من طرف لطرف.

import { DurableObject } from 'cloudflare:workers';

export const GID_RE = /^g[0-9a-f]{32}$/;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

export const MAX_MEMBERS = 256;
export const MAX_CALL = 8;
const MAX_BODY_BYTES = 64 * 1024;
const MAX_AGE_MS = 30 * 24 * 60 * 60 * 1000;
const CLEANUP_EVERY_MS = 24 * 60 * 60 * 1000;
const PULL_MAX = 100;
const FANOUT_PARALLEL = 16;
const CALL_STALE_MS = 75 * 1000; // الموبايل بيقول «لسا هون» كل ٣٠ ثانية
const ROLE_GONE = -1; // انطرد أو طلع: بيوصله حدث خروجه بس، وبعدها بينمسح
const ROLE_MEMBER = 0;
const ROLE_ADMIN = 1;

function toB64(bytes) {
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(s);
}

export function newGid() {
  const b = crypto.getRandomValues(new Uint8Array(16));
  return 'g' + [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
}

function cleanIds(list, max) {
  if (!Array.isArray(list)) return [];
  return [...new Set(list.filter((x) => typeof x === 'string' && UUID_RE.test(x)))].slice(0, max);
}

export class GroupBox extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS members (
        id     TEXT PRIMARY KEY,
        role   INTEGER NOT NULL DEFAULT 0,
        since  INTEGER NOT NULL,           -- أول رسالة بيحقله يقراها
        acked  INTEGER NOT NULL DEFAULT 0, -- آخر رسالة أكّد إنو استلمها
        wake   INTEGER NOT NULL DEFAULT 0, -- 1 = صحّيناه، ما منبعتله لحتى يسحب
        until  INTEGER NOT NULL DEFAULT 0  -- للمطرود: آخر رسالة إلو (حدث خروجه)
      )
    `);
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS log (
        seq     INTEGER PRIMARY KEY AUTOINCREMENT,
        id      TEXT NOT NULL UNIQUE,
        sender  TEXT,
        body    BLOB,
        sys     TEXT,
        push    INTEGER NOT NULL DEFAULT 1,
        created INTEGER NOT NULL
      )
    `);
    this.sql.exec('CREATE TABLE IF NOT EXISTS meta (k TEXT PRIMARY KEY, v TEXT)');
    // ملفات المجموعة: بتنمسح من R2 لما كل الأعضاء ينزّلوها
    this.sql.exec('CREATE TABLE IF NOT EXISTS media (mid TEXT PRIMARY KEY, sender TEXT NOT NULL, need INTEGER NOT NULL, created INTEGER NOT NULL)');
    this.sql.exec('CREATE TABLE IF NOT EXISTS media_seen (mid TEXT NOT NULL, id TEXT NOT NULL, PRIMARY KEY (mid, id))');
    // المكالمة الجماعية الشغّالة: مين فيها هلأ
    this.sql.exec('CREATE TABLE IF NOT EXISTS call (id TEXT PRIMARY KEY, at INTEGER NOT NULL, video INTEGER NOT NULL DEFAULT 0)');
    this.chain = Promise.resolve(); // التوزيع بالدور، فالترتيب ما بيتلخبط عند الأعضاء
  }

  // ───────────── أدوات ─────────────

  #getMeta(k) {
    const row = this.sql.exec('SELECT v FROM meta WHERE k = ?', k).toArray()[0];
    return row ? row.v : null;
  }

  #setMeta(k, v) {
    if (this.#getMeta(k) !== v) this.sql.exec('INSERT OR REPLACE INTO meta (k, v) VALUES (?, ?)', k, v);
  }

  #member(id) {
    return this.sql.exec('SELECT id, role, since, acked, wake, until FROM members WHERE id = ?', id).toArray()[0] || null;
  }

  #isMember(id) {
    const m = this.#member(id);
    return !!m && m.role >= ROLE_MEMBER;
  }

  #isAdmin(id) {
    const m = this.#member(id);
    return !!m && m.role === ROLE_ADMIN;
  }

  #count() {
    return this.sql.exec('SELECT COUNT(*) AS n FROM members WHERE role >= 0').one().n;
  }

  #box(id) {
    return this.env.MAILBOX.get(this.env.MAILBOX.idFromName(id));
  }

  async #ensureAlarm() {
    if ((await this.ctx.storage.getAlarm()) === null) {
      await this.ctx.storage.setAlarm(Date.now() + CLEANUP_EVERY_MS);
    }
  }

  /** بيحط حدث أو رسالة بالسجل. بيرجّع الرقم التسلسلي (أو null إذا نفس الرقم الفريد موجود). */
  #append(id, sender, body, sys, push) {
    // (rowsWritten مش مضمون مع INSERT OR IGNORE، فمنفحص قبل)
    if (this.sql.exec('SELECT 1 FROM log WHERE id = ?', id).toArray().length > 0) return null;
    const cur = this.sql.exec(
      'INSERT OR IGNORE INTO log (id, sender, body, sys, push, created) VALUES (?, ?, ?, ?, ?, ?)',
      id,
      sender,
      body,
      sys ? JSON.stringify(sys) : null,
      push ? 1 : 0,
      Date.now(),
    );
    if (cur.rowsWritten === 0) return null;
    return this.sql.exec('SELECT seq FROM log WHERE id = ?', id).one().seq;
  }

  /** حدث من السيرفر نفسه (مش مشفّر: السيرفر بيعرفه أصلاً). */
  #event(sys, { push = true, extra = [] } = {}) {
    const id = 'sys-' + crypto.randomUUID();
    const seq = this.#append(id, null, null, sys, push);
    this.#spread(seq, null, extra, push);
    return seq;
  }

  #frame(row) {
    const f = { t: 'gmsg', g: this.#getMeta('gid'), seq: row.seq, id: row.id };
    if (row.sys) f.sys = JSON.parse(row.sys);
    else {
      f.from = row.sender;
      f.body = toB64(new Uint8Array(row.body));
    }
    return f;
  }

  /**
   * بيوزّع رسالة على الأعضاء (بالخلفية، وبالدور). للمتصل: فوراً. للمسكّر: صندوقه
   * بيعلّم «في جديد» وبيصحّيه مرة، ومنوقف نبعتله لحتى يسحب (wake = 1).
   * extra: حسابات زيادة بتوصلها (المطرود بيوصله حدث خروجه).
   */
  #spread(seq, exclude, extra = [], push = true) {
    if (!seq) return;
    const run = async () => {
      try {
        await this.#spreadNow(seq, exclude, extra, push);
      } catch {
        // المجموعة انمسحت بالنص (آخر عضو طلع)
      }
    };
    this.chain = this.chain.then(run, run);
    this.ctx.waitUntil(this.chain);
  }

  async #spreadNow(seq, exclude, extra, push) {
    const row = this.sql.exec('SELECT seq, id, sender, body, sys FROM log WHERE seq = ?', seq).toArray()[0];
    if (!row) return;
    const frame = JSON.stringify(this.#frame(row));
    const g = this.#getMeta('gid');
    const ids = this.sql
      .exec('SELECT id FROM members WHERE role >= 0 AND wake = 0 AND since <= ? AND id != ?', seq, exclude || '')
      .toArray()
      .map((r) => r.id);
    for (const x of extra) if (!ids.includes(x) && x !== exclude) ids.push(x);
    for (let i = 0; i < ids.length; i += FANOUT_PARALLEL) {
      await Promise.all(
        ids.slice(i, i + FANOUT_PARALLEL).map(async (id) => {
          let r = null;
          try {
            r = await this.#box(id).gdeliver(id, g, frame, push);
          } catch {
            r = null;
          }
          if (!r?.live) this.sql.exec('UPDATE members SET wake = 1 WHERE id = ? AND wake = 0', id);
        }),
      );
    }
  }

  /** حساب بيقبل يضيفه هالشخص؟ (لازم أكون من جهات اتصاله، ومش محظور) */
  async #canAdd(by, ids) {
    const ok = [];
    const skipped = [];
    await Promise.all(
      ids.map(async (id) => {
        let r = false;
        try {
          r = await this.#box(id).groupAllowed(id, by);
        } catch {
          r = false;
        }
        (r ? ok : skipped).push(id);
      }),
    );
    // نفس ترتيب الطلب
    return { ok: ids.filter((x) => ok.includes(x)), skipped: ids.filter((x) => skipped.includes(x)) };
  }

  // ───────────── إنشاء وإدارة ─────────────

  /** مجموعة جديدة: أنا مشرف، والباقي يلي بيقبلوا (جهات اتصال). */
  async create(gid, me, ids) {
    if (!GID_RE.test(gid) || !UUID_RE.test(me)) return { ok: false, error: 'bad_request' };
    if (this.#getMeta('gid')) return { ok: false, error: 'exists' };
    const want = cleanIds(ids, MAX_MEMBERS - 1).filter((x) => x !== me);
    const { ok, skipped } = await this.#canAdd(me, want);
    this.#setMeta('gid', gid);
    this.#setMeta('created', String(Date.now()));
    const t = Date.now();
    // الرقم التسلسلي للحدث الأول = 1، فكلهم بيقروا من أوله
    this.sql.exec('INSERT INTO members (id, role, since) VALUES (?, ?, 1)', me, ROLE_ADMIN);
    for (const id of ok) this.sql.exec('INSERT OR IGNORE INTO members (id, role, since) VALUES (?, ?, 1)', id, ROLE_MEMBER);
    const seq = this.#event({ op: 'create', by: me, ids: [me, ...ok], at: t });
    await this.#ensureAlarm();
    return { ok: true, g: gid, seq, added: ok, skipped };
  }

  async add(me, ids) {
    if (!this.#isAdmin(me)) return { ok: false, error: 'not_admin' };
    const fresh = cleanIds(ids, MAX_MEMBERS).filter((x) => x !== me && !this.#isMember(x));
    if (fresh.length === 0) return { ok: true, added: [], skipped: [] };
    if (this.#count() + fresh.length > MAX_MEMBERS) return { ok: false, error: 'full' };
    const { ok, skipped } = await this.#canAdd(me, fresh);
    if (ok.length === 0) return { ok: true, added: [], skipped };
    // رقم الحدث الجاي: منحسبه قبل ما نضيفهن، لحتى يبلّشوا يقروا منه بالضبط
    const next = (this.sql.exec('SELECT MAX(seq) AS s FROM log').one().s || 0) + 1;
    for (const id of ok) {
      this.sql.exec(
        'INSERT OR REPLACE INTO members (id, role, since, acked, wake, until) VALUES (?, ?, ?, 0, 0, 0)',
        id,
        ROLE_MEMBER,
        next,
      );
    }
    const seq = this.#event({ op: 'add', by: me, ids: ok, at: Date.now() });
    if (seq !== next) {
      // ما لازم يصير (DO بيشتغل طلب ورا طلب)، بس للأمان: منصحّح نقطة البداية
      for (const id of ok) this.sql.exec('UPDATE members SET since = ? WHERE id = ?', seq, id);
    }
    return { ok: true, added: ok, skipped, seq };
  }

  /** إزالة عضو (مشرف)، أو خروجي أنا (id = me). */
  async remove(me, id) {
    if (!UUID_RE.test(id) || !this.#isMember(id)) return { ok: false, error: 'not_member' };
    const leaving = id === me;
    if (!leaving && !this.#isAdmin(me)) return { ok: false, error: 'not_admin' };
    const wasAdmin = this.#isAdmin(id);
    const seq = this.#event(leaving ? { op: 'leave', by: me, at: Date.now() } : { op: 'remove', by: me, ids: [id], at: Date.now() }, {
      extra: [id],
    });
    // بيضل «طالع» لحتى يسحب حدث خروجه (أو ٣٠ يوم)، وبعدها بينمسح
    this.sql.exec('UPDATE members SET role = ?, until = ?, wake = 0 WHERE id = ?', ROLE_GONE, seq, id);
    const wasInCall = this.sql.exec('DELETE FROM call WHERE id = ?', id).rowsWritten > 0;
    const left = this.#count();
    if (left === 0) {
      // آخر واحد طلع: المجموعة بتنمسح كلها
      await this.ctx.storage.deleteAll();
      return { ok: true, seq, empty: true };
    }
    // كان بالمكالمة: الباقيين لازم يسكّروا الخط معه فوراً (ما منعتمد على موبايله
    // ليطلع لحاله، وإلا المطرود بيضل يسمع المكالمة إذا تطبيقه معدّل)
    if (wasInCall) {
      this.#callTell({ op: 'left', id });
      this.#maybeEndCall();
    }
    // آخر مشرف طلع: أقدم عضو بيصير مشرف (متل واتساب)
    if (wasAdmin && this.sql.exec('SELECT COUNT(*) AS n FROM members WHERE role = ?', ROLE_ADMIN).one().n === 0) {
      const next = this.sql.exec('SELECT id FROM members WHERE role >= 0 ORDER BY since, rowid LIMIT 1').toArray()[0];
      if (next) {
        this.sql.exec('UPDATE members SET role = ? WHERE id = ?', ROLE_ADMIN, next.id);
        this.#event({ op: 'role', by: null, id: next.id, role: ROLE_ADMIN, at: Date.now() }, { push: false });
      }
    }
    return { ok: true, seq };
  }

  async setRole(me, id, role) {
    if (!this.#isAdmin(me)) return { ok: false, error: 'not_admin' };
    if (!UUID_RE.test(id) || id === me || !this.#isMember(id)) return { ok: false, error: 'not_member' };
    const r = role === ROLE_ADMIN ? ROLE_ADMIN : ROLE_MEMBER;
    if (this.#member(id).role === r) return { ok: true };
    this.sql.exec('UPDATE members SET role = ? WHERE id = ?', r, id);
    const seq = this.#event({ op: 'role', by: me, id, role: r, at: Date.now() }, { push: false });
    return { ok: true, seq };
  }

  /** الأعضاء ودورهم (لعضو بس). */
  async info(me) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    const members = this.sql
      .exec('SELECT id, role FROM members WHERE role >= 0 ORDER BY since, rowid')
      .toArray()
      .map((r) => ({ id: r.id, role: r.role }));
    const last = this.sql.exec('SELECT MAX(seq) AS s FROM log').one().s || 0;
    return { ok: true, members, last, call: this.#callInfo() };
  }

  /** مين من هالحسابات عضو (لجلب مفاتيحهن، بس لعضو). */
  async membersOf(me, ids) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    const want = cleanIds(ids, 64);
    return { ok: true, ids: want.filter((x) => x !== me && this.#isMember(x)) };
  }

  // ───────────── الرسائل ─────────────

  /** رسالة مشفّرة من عضو. */
  async post(me, id, body, push = true) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    if (typeof id !== 'string' || !UUID_RE.test(id)) return { ok: false, error: 'bad_id' };
    const bytes = body instanceof Uint8Array ? body : null;
    if (!bytes || bytes.byteLength === 0 || bytes.byteLength > MAX_BODY_BYTES) return { ok: false, error: 'bad_body' };
    const seq = this.#append(id, me, bytes, null, push);
    if (seq === null) {
      // نفس الرسالة مرتين (انقطع النت بالنص): ولا شي جديد
      const old = this.sql.exec('SELECT seq, sender FROM log WHERE id = ?', id).toArray()[0];
      if (!old || old.sender !== me) return { ok: false, error: 'bad_id' };
      return { ok: true, seq: old.seq };
    }
    this.#spread(seq, me, [], push);
    await this.#ensureAlarm();
    return { ok: true, seq };
  }

  /**
   * سحب: الرسائل بعد [after] (دفعة). إذا خلصوا، العضو صار «لاحق» فمنرجع نبعتله فوراً.
   * [after] كمان معناه «استلمت لهون» (لتنظيف السجل).
   */
  async pull(me, after, limit = PULL_MAX) {
    const m = this.#member(me);
    if (!m) return { ok: false, error: 'not_member' };
    const n = Math.max(1, Math.min(PULL_MAX, Number(limit) || PULL_MAX));
    let from = Math.max(Number(after) || 0, m.since - 1, 0);
    const upTo = m.role === ROLE_GONE ? m.until : Number.MAX_SAFE_INTEGER;
    const rows = this.sql
      .exec('SELECT seq, id, sender, body, sys FROM log WHERE seq > ? AND seq <= ? ORDER BY seq LIMIT ?', from, upTo, n + 1)
      .toArray();
    const more = rows.length > n;
    const msgs = rows.slice(0, n).map((r) => this.#frame(r));
    const acked = Number(after) || 0;
    if (!more) {
      if (m.role === ROLE_GONE) {
        // أكّد إنو استلم حدث خروجه: خلص، بينمسح
        if (acked >= m.until) this.sql.exec('DELETE FROM members WHERE id = ?', me);
      } else if (m.wake) {
        this.sql.exec('UPDATE members SET wake = 0 WHERE id = ?', me);
      }
    }
    if (m.role >= 0 && acked > m.acked) this.sql.exec('UPDATE members SET acked = ? WHERE id = ?', acked, me);
    const last = this.sql.exec('SELECT MAX(seq) AS s FROM log').one().s || 0;
    return { ok: true, msgs, more, last };
  }

  /** «استلمت لهون» (لتنظيف السجل). */
  async ack(me, seq) {
    const s = Number(seq) || 0;
    if (s <= 0) return { ok: true };
    const m = this.#member(me);
    if (m && m.role === ROLE_GONE) {
      if (s >= m.until) this.sql.exec('DELETE FROM members WHERE id = ?', me);
      return { ok: true };
    }
    this.sql.exec('UPDATE members SET acked = ? WHERE id = ? AND role >= 0 AND acked < ?', s, me, s);
    return { ok: true };
  }

  // ───────────── ملفات المجموعة (R2) ─────────────

  async mediaPut(me, mid) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    const need = Math.max(1, this.#count() - 1);
    this.sql.exec('INSERT OR IGNORE INTO media (mid, sender, need, created) VALUES (?, ?, ?, ?)', mid, me, need, Date.now());
    await this.#ensureAlarm();
    return { ok: true };
  }

  async mediaCan(me, mid) {
    if (!this.#isMember(me)) return { ok: false };
    const row = this.sql.exec('SELECT sender FROM media WHERE mid = ?', mid).toArray()[0];
    return { ok: !!row, mine: row?.sender === me };
  }

  /** عضو نزّل الملف. لما الكل ينزّلوه: بيرجّع all = true (منمسحه من R2). */
  async mediaSeen(me, mid) {
    if (!this.#isMember(me)) return { ok: false };
    const row = this.sql.exec('SELECT sender, need FROM media WHERE mid = ?', mid).toArray()[0];
    if (!row) return { ok: false };
    if (row.sender === me) {
      // المرسل حذفها (حذف عند الجميع)
      this.sql.exec('DELETE FROM media WHERE mid = ?', mid);
      this.sql.exec('DELETE FROM media_seen WHERE mid = ?', mid);
      return { ok: true, all: true };
    }
    this.sql.exec('INSERT OR IGNORE INTO media_seen (mid, id) VALUES (?, ?)', mid, me);
    const n = this.sql.exec('SELECT COUNT(*) AS n FROM media_seen WHERE mid = ?', mid).one().n;
    if (n >= row.need) {
      this.sql.exec('DELETE FROM media WHERE mid = ?', mid);
      this.sql.exec('DELETE FROM media_seen WHERE mid = ?', mid);
      return { ok: true, all: true };
    }
    return { ok: true, all: false };
  }

  // ───────────── المكالمة الجماعية ─────────────

  #callInfo() {
    const cid = this.#getMeta('call_cid');
    if (!cid) return null;
    const peers = this.sql.exec('SELECT id FROM call ORDER BY at').toArray().map((r) => r.id);
    if (peers.length === 0) return null;
    return {
      cid,
      by: this.#getMeta('call_by'),
      at: Number(this.#getMeta('call_at') || 0),
      video: this.#getMeta('call_video') === '1',
      peers,
    };
  }

  /** بيشيل يلي سكتوا أكتر من ٧٥ ثانية (الموبايل انطفى بالنص). */
  #pruneCall() {
    const cut = Date.now() - CALL_STALE_MS;
    const gone = this.sql.exec('SELECT id FROM call WHERE at < ?', cut).toArray().map((r) => r.id);
    if (gone.length === 0) return;
    this.sql.exec('DELETE FROM call WHERE at < ?', cut);
    for (const id of gone) this.#callTell({ op: 'left', id });
    this.#maybeEndCall();
  }

  #maybeEndCall() {
    const cid = this.#getMeta('call_cid');
    if (!cid) return;
    if (this.sql.exec('SELECT COUNT(*) AS n FROM call').one().n > 0) return;
    const at = Number(this.#getMeta('call_at') || Date.now());
    for (const k of ['call_cid', 'call_by', 'call_at', 'call_video']) this.sql.exec('DELETE FROM meta WHERE k = ?', k);
    // انتهت: حدث بالسجل (بلا تنبيه)، لحتى زر «انضمام» يختفي عند الكل
    this.#event({ op: 'callend', cid, dur: Math.round((Date.now() - at) / 1000), at: Date.now() }, { push: false });
  }

  /** خبر لكل يلي بالمكالمة هلأ (إلا [skip]). بيوصل بس للمتصل (ما بينخزّن). */
  #callTell(payload, skip = null) {
    const g = this.#getMeta('gid');
    const cid = this.#getMeta('call_cid');
    const ids = this.sql.exec('SELECT id FROM call').toArray().map((r) => r.id);
    for (const id of ids) {
      if (id === skip) continue;
      this.ctx.waitUntil(
        this.#box(id)
          .gcallIn(id, g, { ...payload, cid })
          .catch(() => {}),
      );
    }
  }

  /**
   * انضمام (أو بداية) مكالمة. إذا ما في مكالمة: بتبلّش، وحدث «مكالمة جماعية» بيوصل
   * لكل الأعضاء (بيصحّي المسكّرين). بيرجّع مين موجود قبلي (أنا ببعتلهن عرض).
   */
  async callJoin(me, video = false) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    this.#pruneCall();
    const t = Date.now();
    const existing = this.sql.exec('SELECT id FROM call WHERE id != ? ORDER BY at', me).toArray().map((r) => r.id);
    const already = !!this.#member(me) && this.sql.exec('SELECT 1 FROM call WHERE id = ?', me).toArray().length > 0;
    if (!already && existing.length >= MAX_CALL) return { ok: false, error: 'full' };
    let started = false;
    if (existing.length === 0 && !already) {
      // مكالمة جديدة
      const cid = crypto.randomUUID();
      this.#setMeta('call_cid', cid);
      this.#setMeta('call_by', me);
      this.#setMeta('call_at', String(t));
      this.#setMeta('call_video', video ? '1' : '0');
      started = true;
    }
    this.sql.exec('INSERT OR REPLACE INTO call (id, at, video) VALUES (?, ?, ?)', me, t, video ? 1 : 0);
    const cid = this.#getMeta('call_cid');
    if (started) {
      this.#event({ op: 'call', by: me, cid, video: !!video, at: t });
    } else if (!already) {
      this.#callTell({ op: 'joined', id: me }, me);
    }
    return { ok: true, cid, started, peers: existing, video: this.#getMeta('call_video') === '1' };
  }

  async callLeave(me) {
    const was = this.sql.exec('DELETE FROM call WHERE id = ?', me).rowsWritten > 0;
    if (was) this.#callTell({ op: 'left', id: me });
    this.#maybeEndCall();
    return { ok: true };
  }

  /** «لسا بالمكالمة» كل ٣٠ ثانية. */
  async callBeat(me) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    const n = this.sql.exec('UPDATE call SET at = ? WHERE id = ?', Date.now(), me).rowsWritten;
    this.#pruneCall();
    if (n === 0) return { ok: false, error: 'not_in_call' };
    return { ok: true, call: this.#callInfo() };
  }

  async callState(me) {
    if (!this.#isMember(me)) return { ok: false, error: 'not_member' };
    this.#pruneCall();
    return { ok: true, call: this.#callInfo() };
  }

  /** إشارة WebRTC مشفّرة (عرض/جواب/إنهاء) من مشارك لمشارك. */
  async callSignal(me, to, body) {
    if (!UUID_RE.test(to) || to === me) return { ok: false, error: 'bad_to' };
    if (typeof body !== 'string' || body.length === 0 || body.length > 96 * 1024) return { ok: false, error: 'bad_body' };
    if (!this.#isMember(me) || !this.#isMember(to)) return { ok: false, error: 'not_member' };
    const inCall = (id) => this.sql.exec('SELECT 1 FROM call WHERE id = ?', id).toArray().length > 0;
    if (!inCall(me) || !inCall(to)) return { ok: false, error: 'not_in_call' };
    try {
      await this.#box(to).gcallIn(to, this.#getMeta('gid'), { op: 'sig', from: me, body, cid: this.#getMeta('call_cid') });
    } catch {
      return { ok: false, error: 'retry' };
    }
    return { ok: true };
  }

  // ───────────── التنظيف ─────────────

  /**
   * مرة باليوم: الرسائل يلي كل الأعضاء استلموها، أو صارلها ٣٠ يوم.
   * والأعضاء الطالعين يلي ما سحبوا حدث خروجهن من ٣٠ يوم.
   */
  async alarm() {
    const old = Date.now() - MAX_AGE_MS;
    // كل عضو استلم لهون (أو ما بيحقله يقرا قبلها لأنو انضاف بعدين)
    const min = this.sql.exec('SELECT MIN(MAX(acked, since - 1)) AS a FROM members WHERE role >= 0').one().a || 0;
    this.sql.exec('DELETE FROM log WHERE seq <= ? OR created < ?', min, old);
    const keep = this.sql.exec('SELECT MIN(seq) AS s FROM log').one().s;
    if (keep === null) {
      this.sql.exec('DELETE FROM members WHERE role < 0');
    } else {
      this.sql.exec('DELETE FROM members WHERE role < 0 AND until < ?', keep);
    }
    this.sql.exec('DELETE FROM media_seen WHERE mid IN (SELECT mid FROM media WHERE created < ?)', old);
    this.sql.exec('DELETE FROM media WHERE created < ?', old);
    if (this.#count() > 0) await this.ctx.storage.setAlarm(Date.now() + CLEANUP_EVERY_MS);
  }
}
