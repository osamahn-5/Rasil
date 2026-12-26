// الدفعة ٦: طلبات HTTP للمجموعات (السيرفر 0.12.0).
//
// POST /v1/groups/pull   {g, after}   ← {ok, msgs, more, last}
//   الموبايل صحي من تنبيه والتطبيق مسكّر (ما في اتصال دايم): بيسحب رسائل المجموعة.
//   الكلفة: قراءة D1 وحدة (التأكد من الحساب)، وطلبين (صندوقي، وصندوق المجموعة).
//
// POST /v1/groups/keys   {g, ids:[…≤50]}   ← {ok, bundles:[…]}
//   مفاتيح أعضاء المجموعة العامة دفعة وحدة (لحتى أبعتلهن «مفتاح المرسل» تبعي).
//   بس لعضو بالمجموعة، وبس لحسابات أعضاء فيها. ما منعطي المفتاح «لمرة وحدة»
//   (ما حدا بيخلّص مفاتيح حدا بمجموعة كبيرة): الجلسة بتنعمل بالمفتاح الموقّع وKyber.
//   الكلفة: طلب لصندوق المجموعة، ودفعة قراءات D1 وحدة لكل ٥٠ عضو.

import { authenticate } from './account.js';
import { GID_RE } from './group.js';
import { fail, json, sha256 } from './register.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

async function readSmall(request, max) {
  if (Number(request.headers.get('content-length') || 0) > max) return null;
  try {
    const buf = await request.arrayBuffer();
    if (buf.byteLength > max) return null;
    return buf.byteLength ? JSON.parse(new TextDecoder().decode(buf)) : {};
  } catch {
    return null;
  }
}

function b64(buf) {
  const bytes = new Uint8Array(buf);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

async function limited(binding, key) {
  if (!binding) return false;
  try {
    const { success } = await binding.limit({ key });
    return !success;
  } catch {
    return false;
  }
}

export async function groupsPull(request, env) {
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);
  if (await limited(env.INBOX_LIMIT, 'inbox:' + who.id)) return fail('too_many_requests', 429);
  const body = await readSmall(request, 1024);
  if (!body || typeof body.g !== 'string' || !GID_RE.test(body.g)) return fail('bad_group');
  const after = Number(body.after) || 0;
  const box = env.MAILBOX.get(env.MAILBOX.idFromName(who.id));
  const r = await box.gpullFor(who.id, body.g, after);
  if (!r.ok) return fail(r.error || 'retry', r.error === 'not_member' ? 404 : 400);
  return json({ ok: true, msgs: r.msgs, more: r.more, last: r.last });
}

export async function groupsKeys(request, env) {
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);
  if (await limited(env.KEYS_LIMIT, await sha256('keys:' + who.id))) return fail('too_many_requests', 429);
  const body = await readSmall(request, 8 * 1024);
  if (!body || typeof body.g !== 'string' || !GID_RE.test(body.g)) return fail('bad_group');
  const want = Array.isArray(body.ids)
    ? [...new Set(body.ids.filter((x) => typeof x === 'string' && UUID_RE.test(x)))].slice(0, 50)
    : [];
  if (want.length === 0) return json({ ok: true, bundles: [] });
  const g = env.GROUP.get(env.GROUP.idFromName(body.g));
  const m = await g.membersOf(who.id, want);
  if (!m.ok) return fail('not_member', 404);
  const ids = m.ids;
  if (ids.length === 0) return json({ ok: true, bundles: [] });
  const marks = ids.map(() => '?').join(',');
  const db = env.DB;
  const [accs, signed, kyber] = await db.batch([
    db.prepare(`SELECT id, registration_id, identity_key, banned FROM accounts WHERE id IN (${marks})`).bind(...ids),
    db.prepare(`SELECT account_id, key_id, public_key, signature FROM signed_prekeys WHERE account_id IN (${marks})`).bind(...ids),
    db
      .prepare(
        `SELECT account_id, key_id, public_key, signature FROM kyber_prekeys WHERE last_resort = 1 AND account_id IN (${marks})`,
      )
      .bind(...ids),
  ]);
  const sMap = new Map((signed.results || []).map((r) => [r.account_id, r]));
  const kMap = new Map((kyber.results || []).map((r) => [r.account_id, r]));
  const bundles = [];
  for (const a of accs.results || []) {
    if (a.banned) continue;
    const s = sMap.get(a.id);
    const k = kMap.get(a.id);
    if (!s || !k) continue;
    bundles.push({
      account_id: a.id,
      registration_id: a.registration_id,
      device_id: 1,
      identity_key: b64(a.identity_key),
      signed_prekey: { id: s.key_id, public_key: b64(s.public_key), signature: b64(s.signature) },
      kyber_prekey: { id: k.key_id, public_key: b64(k.public_key), signature: b64(k.signature) },
      one_time_prekey: null,
    });
  }
  return json({ ok: true, bundles });
}
