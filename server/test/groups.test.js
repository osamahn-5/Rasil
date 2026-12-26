// الدفعة ٦: المجموعات (الإنشاء، التوصيل الفوري، السحب، الترتيب، الإدارة، الملفات، المكالمة الجماعية).
import { describe, expect, it } from 'vitest';
import { body, call, connect, newAccount, sleep, uuid } from './helpers.js';

/** حساب متصل وجاهز. */
async function online(acc) {
  const s = await connect(acc);
  await s.wait((f) => f.t === 'ready');
  return s;
}

/** b بيعتبر a جهة اتصال (لحتى a يقدر يضيفه لمجموعة). */
async function allow(s, ids) {
  s.send({ t: 'peers', allow: ids, block: [] });
  await s.wait((f) => f.t === 'peers_ok');
}

async function createGroup(sa, ids) {
  const rid = uuid();
  sa.send({ t: 'gcreate', rid, ids });
  return sa.wait((f) => f.t === 'gres' && f.rid === rid);
}

async function op(s, msg) {
  const rid = uuid();
  s.send({ ...msg, rid });
  return s.wait((f) => f.t === 'gres' && f.rid === rid);
}

describe('المجموعات', () => {
  it('الإنشاء: بس جهات الاتصال بينضافوا، والحدث بيوصل للكل', async () => {
    const [a, b, c] = await Promise.all([newAccount(), newAccount(), newAccount()]);
    const [sa, sb, sc] = await Promise.all([online(a), online(b), online(c)]);
    await allow(sb, [a.id]); // c ما عنده a
    const r = await createGroup(sa, [b.id, c.id]);
    expect(r.ok).toBe(true);
    expect(r.g).toMatch(/^g[0-9a-f]{32}$/);
    expect(r.added).toEqual([b.id]);
    expect(r.skipped).toEqual([c.id]);
    const ev = await sb.wait((f) => f.t === 'gmsg' && f.g === r.g);
    expect(ev.sys.op).toBe('create');
    expect(ev.sys.ids).toEqual([a.id, b.id]);
    // c مش عضو
    await sleep(100);
    expect(sc.frames.find((f) => f.t === 'gmsg')).toBeUndefined();
    sa.send({ t: 'ginfo', g: r.g });
    const info = await sa.wait((f) => f.t === 'ginfo');
    expect(info.members).toEqual([
      { id: a.id, role: 1 },
      { id: b.id, role: 0 },
    ]);
    sc.send({ t: 'ginfo', g: r.g });
    expect((await sc.wait((f) => f.t === 'ginfo')).error).toBe('not_member');
    sa.close();
    sb.close();
    sc.close();
  });

  it('رسالة بتوصل فوراً للمتصل، والمسكّر بيسحبها بالترتيب بطلب واحد', async () => {
    const [a, b, c] = await Promise.all([newAccount(), newAccount(), newAccount()]);
    const [sa, sb, sc] = await Promise.all([online(a), online(b), online(c)]);
    await allow(sb, [a.id]);
    await allow(sc, [a.id]);
    const { g } = await createGroup(sa, [b.id, c.id]);
    await sb.wait((f) => f.t === 'gmsg' && f.sys);
    await sc.wait((f) => f.t === 'gmsg' && f.sys);
    sc.close(); // c سكّر
    await sleep(100);
    const ids = [uuid(), uuid(), uuid()];
    for (const id of ids) {
      sa.send({ t: 'gsend', id, g, body: body() });
      const s = await sa.wait((f) => f.t === 'sent' && f.id === id);
      expect(s.g).toBe(g);
    }
    const got = [];
    for (let i = 0; i < 3; i++) got.push(await sb.wait((f) => f.t === 'gmsg' && !f.sys));
    expect(got.map((m) => [m.id, m.seq])).toEqual(ids.map((x, i) => [x, i + 2]));
    expect(got.map((m) => m.from)).toEqual([a.id, a.id, a.id]);
    expect(got[1].seq).toBe(got[0].seq + 1);
    // نفس الرسالة مرتين: ما بتتكرر
    sa.send({ t: 'gsend', id: ids[0], g, body: body() });
    await sa.wait((f) => f.t === 'sent' && f.id === ids[0]);
    await sleep(100);
    expect(sb.frames.filter((f) => f.t === 'gmsg')).toEqual([]);
    // c رجع: «ready» فيه المجموعة، وبيسحب كل شي بطلب
    const sc2 = await connect(c);
    const ready = await sc2.wait((f) => f.t === 'ready');
    expect(ready.gp).toEqual([g]);
    sc2.send({ t: 'gpull', g, after: 1 });
    const pulled = await sc2.wait((f) => f.t === 'gmsgs');
    expect(pulled.ok).toBe(true);
    expect(pulled.msgs.map((m) => m.id)).toEqual(ids);
    expect(pulled.more).toBe(false);
    // بعد السحب: الرسائل الجديدة بتوصله فوراً
    const id4 = uuid();
    sa.send({ t: 'gsend', id: id4, g, body: body() });
    expect((await sc2.wait((f) => f.t === 'gmsg' && f.id === id4)).from).toBe(a.id);
    sa.close();
    sb.close();
    sc2.close();
  });

  it('غير العضو ما بيقدر يبعت ولا يسحب', async () => {
    const [a, b, x] = await Promise.all([newAccount(), newAccount(), newAccount()]);
    const [sa, sb, sx] = await Promise.all([online(a), online(b), online(x)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    const id = uuid();
    sx.send({ t: 'gsend', id, g, body: body() });
    expect((await sx.wait((f) => f.t === 'error' && f.id === id)).error).toBe('not_member');
    sx.send({ t: 'gpull', g, after: 0 });
    expect((await sx.wait((f) => f.t === 'gmsgs')).error).toBe('not_member');
    sa.close();
    sb.close();
    sx.close();
  });

  it('السحب من الخلفية (/v1/inbox فيه gp، و/v1/groups/pull)', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    await sb.wait((f) => f.t === 'gmsg');
    sb.close();
    await sleep(100);
    const id = uuid();
    sa.send({ t: 'gsend', id, g, body: body() });
    await sa.wait((f) => f.t === 'sent');
    let j = await (await call('/v1/inbox', { auth: b, body: {} })).json();
    expect(j.gp).toEqual([g]);
    j = await (await call('/v1/groups/pull', { auth: b, body: { g, after: 1 } })).json();
    expect(j.ok).toBe(true);
    expect(j.msgs.map((m) => m.id)).toEqual([id]);
    j = await (await call('/v1/inbox', { auth: b, body: {} })).json();
    expect(j.gp).toEqual([]);
    sa.close();
  });

  it('الإدارة: إضافة، مشرف، إزالة (المطرود بيوصله خروجه وبس)، خروج', async () => {
    const [a, b, c] = await Promise.all([newAccount(), newAccount(), newAccount()]);
    const [sa, sb, sc] = await Promise.all([online(a), online(b), online(c)]);
    await allow(sb, [a.id]);
    await allow(sc, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    await sb.wait((f) => f.t === 'gmsg' && f.sys?.op === 'create');
    // b مش مشرف: ما بيقدر يضيف
    expect((await op(sb, { t: 'gadd', g, ids: [c.id] })).error).toBe('not_admin');
    const add = await op(sa, { t: 'gadd', g, ids: [c.id] });
    expect(add.added).toEqual([c.id]);
    const evC = await sc.wait((f) => f.t === 'gmsg' && f.sys?.op === 'add');
    expect(evC.sys.ids).toEqual([c.id]);
    // c الجديد ما بيشوف يلي قبل انضمامه
    sc.send({ t: 'gpull', g, after: 0 });
    const p = await sc.wait((f) => f.t === 'gmsgs');
    expect(p.msgs.map((m) => m.sys?.op)).toEqual(['add']);
    // b صار مشرف
    expect((await op(sa, { t: 'grole', g, id: b.id, role: 1 })).ok).toBe(true);
    await sc.wait((f) => f.t === 'gmsg' && f.sys?.op === 'role');
    // b بيطرد c
    expect((await op(sb, { t: 'gremove', g, id: c.id })).ok).toBe(true);
    const out = await sc.wait((f) => f.t === 'gmsg' && f.sys?.op === 'remove');
    expect(out.sys.ids).toEqual([c.id]);
    // c ما عاد بيوصله شي
    const id = uuid();
    sa.send({ t: 'gsend', id, g, body: body() });
    await sb.wait((f) => f.t === 'gmsg' && f.id === id);
    await sleep(100);
    expect(sc.frames.find((f) => f.t === 'gmsg' && f.id === id)).toBeUndefined();
    sc.send({ t: 'gsend', id: uuid(), g, body: body() });
    expect((await sc.wait((f) => f.t === 'error')).error).toBe('not_member');
    // a بيطلع: b بيضل مشرف لحالو
    expect((await op(sa, { t: 'gleave', g })).ok).toBe(true);
    const left = await sb.wait((f) => f.t === 'gmsg' && f.sys?.op === 'leave');
    expect(left.sys.by).toBe(a.id);
    sb.send({ t: 'ginfo', g });
    expect((await sb.wait((f) => f.t === 'ginfo')).members).toEqual([{ id: b.id, role: 1 }]);
    sa.close();
    sb.close();
    sc.close();
  });

  it('آخر مشرف بيطلع: أقدم عضو بيصير مشرف', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    await op(sa, { t: 'gleave', g });
    const ev = await sb.wait((f) => f.t === 'gmsg' && f.sys?.op === 'role');
    expect(ev.sys).toMatchObject({ id: b.id, role: 1 });
    sa.close();
    sb.close();
  });

  it('مفاتيح الأعضاء دفعة وحدة (بس لعضو، وبس للأعضاء)', async () => {
    const [a, b, x] = await Promise.all([newAccount(), newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    let j = await (await call('/v1/groups/keys', { auth: a, body: { g, ids: [b.id, x.id] } })).json();
    expect(j.ok).toBe(true);
    expect(j.bundles.map((k) => k.account_id)).toEqual([b.id]);
    expect(j.bundles[0].one_time_prekey).toBe(null);
    expect(j.bundles[0].kyber_prekey.id).toBe(2);
    const r = await call('/v1/groups/keys', { auth: x, body: { g, ids: [a.id] } });
    expect(r.status).toBe(404);
    sa.close();
    sb.close();
  });

  it('ملفات المجموعة: للأعضاء بس، وبتنمسح لما الكل ينزّلوها', async () => {
    const [a, b, c, x] = await Promise.all([newAccount(), newAccount(), newAccount(), newAccount()]);
    const [sa, sb, sc] = await Promise.all([online(a), online(b), online(c)]);
    await allow(sb, [a.id]);
    await allow(sc, [a.id]);
    const { g } = await createGroup(sa, [b.id, c.id]);
    const mid = uuid();
    const bytes = new Uint8Array(1000).fill(7);
    let r = await call(`/v1/media/${mid}?to=${g}`, { method: 'PUT', auth: a, body: bytes, headers: { 'content-type': 'application/octet-stream' } });
    expect((await r.json()).ok).toBe(true);
    // غريب ما بيقدر يرفع للمجموعة ولا ينزّل
    r = await call(`/v1/media/${uuid()}?to=${g}`, { method: 'PUT', auth: x, body: bytes });
    expect(r.status).toBe(404);
    r = await call(`/v1/media/${mid}`, { method: 'GET', auth: x });
    expect(r.status).toBe(404);
    // b بينزّل وبيعمل DELETE: الملف لسا موجود لـ c
    r = await call(`/v1/media/${mid}`, { method: 'GET', auth: b });
    expect(r.status).toBe(200);
    expect((await r.arrayBuffer()).byteLength).toBe(1000);
    await call(`/v1/media/${mid}`, { method: 'DELETE', auth: b });
    r = await call(`/v1/media/${mid}`, { method: 'GET', auth: c });
    expect(r.status).toBe(200);
    await r.arrayBuffer();
    await call(`/v1/media/${mid}`, { method: 'DELETE', auth: c });
    // الكل نزّلوه: انمسح
    r = await call(`/v1/media/${mid}`, { method: 'GET', auth: a });
    expect(r.status).toBe(404);
    sa.close();
    sb.close();
    sc.close();
  });

  it('المكالمة الجماعية: بداية بتوصل للكل، انضمام، إشارات، خروج ونهاية', async () => {
    const [a, b, c] = await Promise.all([newAccount(), newAccount(), newAccount()]);
    const [sa, sb, sc] = await Promise.all([online(a), online(b), online(c)]);
    await allow(sb, [a.id]);
    await allow(sc, [a.id]);
    const { g } = await createGroup(sa, [b.id, c.id]);
    await sb.wait((f) => f.t === 'gmsg' && f.sys?.op === 'create');
    await sc.wait((f) => f.t === 'gmsg' && f.sys?.op === 'create');
    const j1 = await op(sa, { t: 'gcall', g, op: 'join', video: true });
    expect(j1).toMatchObject({ ok: true, started: true, peers: [], video: true });
    const ring = await sb.wait((f) => f.t === 'gmsg' && f.sys?.op === 'call');
    expect(ring.sys).toMatchObject({ by: a.id, cid: j1.cid, video: true });
    const j2 = await op(sb, { t: 'gcall', g, op: 'join' });
    expect(j2).toMatchObject({ ok: true, started: false, peers: [a.id], cid: j1.cid });
    expect((await sa.wait((f) => f.t === 'gcall' && f.op === 'joined')).id).toBe(b.id);
    // إشارة من b لـ a (مشفّرة من طرف لطرف، السيرفر بيمرّرها بس)
    sb.send({ t: 'gsig', g, to: a.id, body: 'sealed-offer' });
    const sig = await sa.wait((f) => f.t === 'gcall' && f.op === 'sig');
    expect(sig).toMatchObject({ from: b.id, body: 'sealed-offer', g });
    // c مش بالمكالمة: ما بيقدر يبعت إشارة
    sc.send({ t: 'gsig', g, to: a.id, body: 'x' });
    expect((await sc.wait((f) => f.t === 'gcall' && f.op === 'sig_err')).error).toBe('not_in_call');
    const st = await op(sc, { t: 'gcall', g, op: 'state' });
    expect(st.call.peers.sort()).toEqual([a.id, b.id].sort());
    await op(sb, { t: 'gcall', g, op: 'leave' });
    expect((await sa.wait((f) => f.t === 'gcall' && f.op === 'left')).id).toBe(b.id);
    await op(sa, { t: 'gcall', g, op: 'leave' });
    const end = await sc.wait((f) => f.t === 'gmsg' && f.sys?.op === 'callend');
    expect(end.sys.cid).toBe(j1.cid);
    expect((await op(sc, { t: 'gcall', g, op: 'state' })).call).toBe(null);
    sa.close();
    sb.close();
    sc.close();
  });

  it('الخط الميت: رسالة وصلت فوراً وما انأكّدت بترجع تتعلّم للسحب مع الاتصال الجديد', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    await sb.wait((f) => f.t === 'gmsg');
    // b ما أكّد: بيرجع يتصل (القديم بيتسكّر)
    const sb2 = await connect(b);
    const ready = await sb2.wait((f) => f.t === 'ready');
    expect(ready.gp).toEqual([g]);
    // بعد ما يأكّد، ما عاد بيرجع يطلب سحب
    sb2.send({ t: 'gpull', g, after: 0 });
    const p = await sb2.wait((f) => f.t === 'gmsgs');
    sb2.send({ t: 'gack', g, seq: p.last });
    await sleep(100);
    const sb3 = await connect(b);
    expect((await sb3.wait((f) => f.t === 'ready')).gp).toBeUndefined();
    sa.close();
    sb.close();
    sb3.close();
  });

  it('إعادة التسجيل: الموبايل الجديد بيعرف إنه لازم يسحب مجموعاته، وبيرجع يوصله الجديد', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    await sb.wait((f) => f.t === 'gmsg' && f.sys);
    sb.close(); // b حذف التطبيق
    await sleep(100);
    const lost = uuid();
    sa.send({ t: 'gsend', g, id: lost, body: body() });
    await sa.wait((f) => f.t === 'sent' && f.id === lost);
    await sleep(100);
    const b2 = await newAccount(b.phone); // ركّبه من جديد بنفس الرقم
    expect(b2.id).toBe(b.id);
    const s2 = await connect(b2);
    const ready = await s2.wait((f) => f.t === 'ready');
    expect(ready.gp).toEqual([g]);
    s2.send({ t: 'gpull', g, after: 0 });
    expect((await s2.wait((f) => f.t === 'gmsgs')).ok).toBe(true);
    const id = uuid();
    sa.send({ t: 'gsend', g, id, body: body() });
    expect((await s2.wait((f) => f.t === 'gmsg' && f.id === id)).g).toBe(g);
    sa.close();
    s2.close();
  });

  it('المطرود بيسحب حدث خروجه وبس، ولما ينضاف من جديد بيقرا من وقت رجوعه', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sb, [a.id]);
    const { g } = await createGroup(sa, [b.id]);
    sb.close();
    await sleep(50);
    await op(sa, { t: 'gremove', g, id: b.id });
    sa.send({ t: 'gsend', id: uuid(), g, body: body() });
    await sa.wait((f) => f.t === 'sent');
    let j = await (await call('/v1/groups/pull', { auth: b, body: { g, after: 1 } })).json();
    expect(j.msgs.map((m) => m.sys?.op)).toEqual(['remove']);
    const until = j.msgs[0].seq;
    // أكّد: بينمسح
    j = await (await call('/v1/groups/pull', { auth: b, body: { g, after: until } })).json();
    expect(j.msgs).toEqual([]);
    const r = await call('/v1/groups/pull', { auth: b, body: { g, after: until } });
    expect(r.status).toBe(404);
    // رجع انضاف
    const add = await op(sa, { t: 'gadd', g, ids: [b.id] });
    expect(add.added).toEqual([b.id]);
    j = await (await call('/v1/groups/pull', { auth: b, body: { g, after: until } })).json();
    expect(j.msgs.map((m) => m.sys?.op)).toEqual(['add']);
    sa.close();
  });
});
