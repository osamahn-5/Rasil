// محاكاة عدة مستخدمين للدفعات ٤ إلى ٨ والمرحلة ٧ (من جهة السيرفر):
// لاسلكي بين شخصين وانقطاع بنص الدفعة، مجموعة كلها بتبعت سوا (متخفّي ولاسلكي المجموعات)،
// لاعب قطع النت ورجع، إكس أو بلا نت، دعوات السبورة والمشاهدة، وعضو انطرد بنص مكالمة جماعية.
import { describe, expect, it } from 'vitest';
import { body, call, connect, newAccount, sleep, uuid } from './helpers.js';

async function online(acc) {
  const s = await connect(acc);
  await s.wait((f) => f.t === 'ready');
  return s;
}

async function allow(s, ids, block = []) {
  s.send({ t: 'peers', allow: ids, block });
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

/** مجموعة من ٣ (a المنشئ) والكل متصل وشاف حدث الإنشاء. */
async function trio() {
  const [a, b, c] = await Promise.all([newAccount(), newAccount(), newAccount()]);
  const [sa, sb, sc] = await Promise.all([online(a), online(b), online(c)]);
  await allow(sb, [a.id]);
  await allow(sc, [a.id]);
  const { g } = await createGroup(sa, [b.id, c.id]);
  for (const s of [sa, sb, sc]) await s.wait((f) => f.t === 'gmsg' && f.g === g && f.sys);
  return { a, b, c, sa, sb, sc, g };
}

/** بيجمع n رسالة مجموعة (مش أحداث) بالترتيب يلي وصلت فيه. */
async function collect(s, g, n) {
  const out = [];
  for (let i = 0; i < n; i++) out.push(await s.wait((f) => f.t === 'gmsg' && f.g === g && !f.sys, 5000));
  return out.map((m) => [m.seq, m.id, m.from]);
}

describe('لاسلكي بين شخصين (الدفعة ٥)', () => {
  it('دفعة سريعة بتوصل بالترتيب، والمستلم يلي انقطع بنصها بيرجعله الباقي بلا ضياع', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    const ids = Array.from({ length: 8 }, () => uuid());
    // ٨ مقاطع ورا بعض بدون ما نستنّى «sent» (متل ما اللاسلكي بيبعت)
    for (const id of ids) sa.send({ t: 'send', id, to: b.id, body: body(200) });
    const got = [];
    for (let i = 0; i < 3; i++) got.push((await sb.wait((f) => f.t === 'msg')).id);
    expect(got).toEqual(ids.slice(0, 3));
    // b أكّد أول تنين بس، وبعدين انقطع النت عنده
    sb.send({ t: 'ack', ids: ids.slice(0, 2) });
    await sleep(80);
    sb.ws.close(1000);
    for (const id of ids) await sa.wait((f) => f.t === 'sent' && f.id === id);
    // رجع: التالت (ما انأكّد) والباقي، بالترتيب ومن دون الأولين
    const sb2 = await connect(b);
    const ready = await sb2.wait((f) => f.t === 'ready');
    expect(ready.pending).toBe(6);
    const rest = [];
    for (let i = 0; i < 6; i++) rest.push((await sb2.wait((f) => f.t === 'msg')).id);
    expect(rest).toEqual(ids.slice(2));
    sb2.send({ t: 'ack', ids: rest });
    await sleep(80);
    sb2.close();
    const sb3 = await connect(b);
    expect((await sb3.wait((f) => f.t === 'ready')).pending).toBe(0);
    sa.close();
    sb3.close();
  });
});

describe('إكس أو بلا نت (المرحلة ٧)', () => {
  it('«ب» مسكّر: الدعوة والحركات بتنسحب من الخلفية بالترتيب، وبعدها الرد بيوصل', async () => {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const sa = await online(a);
    const moves = Array.from({ length: 4 }, () => uuid()); // دعوة + ٣ حركات
    for (const id of moves) {
      sa.send({ t: 'send', id, to: b.id, body: body() });
      await sa.wait((f) => f.t === 'sent' && f.id === id);
    }
    // الإشعار صحّى «ب» وسحب من الخلفية
    let j = await (await call('/v1/inbox', { auth: b, body: {} })).json();
    expect(j.msgs.map((m) => m.id)).toEqual(moves);
    expect(j.msgs.every((m) => m.from === a.id)).toBe(true);
    j = await (await call('/v1/inbox', { auth: b, body: { ack: moves } })).json();
    expect(j.msgs).toEqual([]);
    // «ب» فتح ولعب
    const sb = await online(b);
    const reply = uuid();
    sb.send({ t: 'send', id: reply, to: a.id, body: body() });
    expect((await sa.wait((f) => f.t === 'msg' && f.id === reply)).from).toBe(b.id);
    sa.close();
    sb.close();
  });
});

describe('مجموعة كلها بتبعت سوا (متخفّي ولاسلكي المجموعات)', () => {
  it('٣ أعضاء بيبعتوا بنفس اللحظة: نفس الترتيب عند الكل، والأرقام ورا بعض', async () => {
    const { sa, sb, sc, g } = await trio();
    const N = 8;
    const sent = { a: [], b: [], c: [] };
    // الكل بيبعت بنفس الوقت بدون ما يستنّى
    for (let i = 0; i < N; i++) {
      for (const [k, s] of [['a', sa], ['b', sb], ['c', sc]]) {
        const id = uuid();
        sent[k].push(id);
        s.send({ t: 'gsend', id, g, body: body() });
      }
    }
    const total = 3 * N;
    const [ra, rb, rc] = await Promise.all([
      collect(sa, g, 2 * N),
      collect(sb, g, 2 * N),
      collect(sc, g, 2 * N),
    ]);
    // كل واحد بيستلم رسائل غيره بس (رسايله بترجع «sent» مع رقمها)
    const seqOf = {};
    for (const [k, s] of [['a', sa], ['b', sb], ['c', sc]]) {
      for (const id of sent[k]) {
        const f = await s.wait((x) => x.t === 'sent' && x.id === id);
        seqOf[id] = f.seq;
      }
    }
    const everyone = (mine, k) => [...mine, ...sent[k].map((id) => [seqOf[id], id])].map(([s, id]) => [s, id]).sort((x, y) => x[0] - y[0]);
    const va = everyone(ra.map(([s, id]) => [s, id]), 'a');
    const vb = everyone(rb.map(([s, id]) => [s, id]), 'b');
    const vc = everyone(rc.map(([s, id]) => [s, id]), 'c');
    expect(va).toEqual(vb);
    expect(vb).toEqual(vc);
    // الأرقام متتالية بلا فراغ ولا تكرار (الحدث الأول رقمه ١)
    expect(va.map(([s]) => s)).toEqual(Array.from({ length: total }, (_, i) => i + 2));
    // والوصول الفوري نفسه بالترتيب عند كل واحد
    for (const r of [ra, rb, rc]) expect(r.map(([s]) => s)).toEqual([...r.map(([s]) => s)].sort((x, y) => x - y));
    // وكل رسائل المرسل الواحد بترتيب بعتها
    for (const k of ['a', 'b', 'c']) {
      const seqs = sent[k].map((id) => seqOf[id]);
      expect(seqs).toEqual([...seqs].sort((x, y) => x - y));
    }
    // واحد تاني بيسحب من الأول: نفس الترتيب بالضبط
    sc.send({ t: 'gpull', g, after: 1 });
    const p = await sc.wait((f) => f.t === 'gmsgs');
    expect(p.msgs.filter((m) => !m.sys).map((m) => [m.seq, m.id])).toEqual(va);
    sa.close();
    sb.close();
    sc.close();
  });

  it('لاعب قطع النت بنص الجولة ورجع: بيسحب يلي فاته بالترتيب وبيكمّل', async () => {
    const { a, c, sa, sb, sc, g } = await trio();
    const first = [uuid(), uuid(), uuid()];
    for (const id of first) {
      sa.send({ t: 'gsend', id, g, body: body() });
      await sa.wait((f) => f.t === 'sent' && f.id === id);
    }
    const seen = await collect(sc, g, 3);
    // «ج» أكّد أول وحدة بس، وانقطع النت فجأة
    sc.send({ t: 'gack', g, seq: seen[0][0] });
    await sleep(80);
    sc.ws.close(1000);
    // اللعب كمّل بلاه
    const more = [uuid(), uuid()];
    for (const id of more) {
      sb.send({ t: 'gsend', id, g, body: body() });
      await sb.wait((f) => f.t === 'sent' && f.id === id);
    }
    const sc2 = await connect(c);
    const ready = await sc2.wait((f) => f.t === 'ready');
    expect(ready.gp).toEqual([g]);
    sc2.send({ t: 'gpull', g, after: seen[0][0] });
    const p = await sc2.wait((f) => f.t === 'gmsgs');
    expect(p.ok).toBe(true);
    expect(p.msgs.map((m) => m.id)).toEqual([...first.slice(1), ...more]);
    sc2.send({ t: 'gack', g, seq: p.last });
    // ورجع يوصله الجديد فوراً
    const next = uuid();
    sa.send({ t: 'gsend', id: next, g, body: body() });
    expect((await sc2.wait((f) => f.t === 'gmsg' && f.id === next)).from).toBe(a.id);
    sa.close();
    sb.close();
    sc2.close();
  });

  it('العضو يلي انطرد بنص المكالمة الجماعية بيطلع منها، وما بيقدر يبعت إشارات', async () => {
    const { a, b, c, sa, sb, sc, g } = await trio();
    const j1 = await op(sa, { t: 'gcall', g, op: 'join' });
    expect(j1.ok).toBe(true);
    await op(sb, { t: 'gcall', g, op: 'join' });
    await op(sc, { t: 'gcall', g, op: 'join' });
    await sa.wait((f) => f.t === 'gcall' && f.op === 'joined' && f.id === c.id);
    // «أ» (المشرف) بيطرد «ج»
    expect((await op(sa, { t: 'gremove', g, id: c.id })).ok).toBe(true);
    const left = await sb.wait((f) => f.t === 'gcall' && f.op === 'left' && f.id === c.id);
    expect(left.g).toBe(g);
    const st = await op(sa, { t: 'gcall', g, op: 'state' });
    const peers = st.call?.peers ?? st.peers;
    expect(peers).toEqual(expect.arrayContaining([a.id, b.id]));
    expect(peers).not.toContain(c.id);
    // «ج» ما عاد بيقدر يوصل لحدا
    sc.send({ t: 'gsig', g, to: a.id, body: 'x' });
    const err = await sc.wait((f) => f.t === 'gcall' && f.op === 'sig_err');
    expect(err.error).toBe('not_member');
    // و«أ» ما بيقدر يبعتله إشارات
    sa.send({ t: 'gsig', g, to: c.id, body: 'x' });
    expect((await sa.wait((f) => f.t === 'gcall' && f.op === 'sig_err')).error).toBe('not_member');
    sa.close();
    sb.close();
    sc.close();
  });
});

describe('السبورة والمشاهدة معاً (دعوات القناة المباشرة)', () => {
  async function pair() {
    const [a, b] = await Promise.all([newAccount(), newAccount()]);
    const [sa, sb] = await Promise.all([online(a), online(b)]);
    await allow(sa, [b.id]);
    await allow(sb, [a.id]);
    return { a, b, sa, sb };
  }

  it('الدعوة بتوصل فوراً للمتصل، ولغير جهة الاتصال بيرجع خطأ فيه live', async () => {
    const { a, b, sa, sb } = await pair();
    sa.send({ t: 'call', to: b.id, body: 'board-invite', ring: true, live: true });
    expect(await sb.wait((f) => f.t === 'call')).toMatchObject({ from: a.id, body: 'board-invite' });
    const stranger = await newAccount();
    sa.send({ t: 'call', to: stranger.id, body: 'x', ring: true, live: true });
    expect(await sa.wait((f) => f.t === 'call_err')).toMatchObject({ to: stranger.id, error: 'not_contact', live: true });
    // مكالمة عادية لغريب: الخطأ بلا live (لحتى التطبيق ما يخلطهن)
    sa.send({ t: 'call', to: stranger.id, body: 'x', ring: true });
    const e2 = await sa.wait((f) => f.t === 'call_err');
    expect(e2.live).toBeUndefined();
    sa.close();
    sb.close();
  });

  it('«ب» مسكّر: الدعوة بتنحفظ وبتوصله لما يفتح، والمكالمة الحقيقية بتغلبها', async () => {
    const { a, b, sa, sb } = await pair();
    sb.close();
    await sleep(80);
    sa.send({ t: 'call', to: b.id, body: 'watch-invite', ring: true, live: true });
    await sleep(80);
    let s = await connect(b);
    await s.wait((f) => f.t === 'ready');
    expect(await s.wait((f) => f.t === 'call')).toMatchObject({ from: a.id, body: 'watch-invite' });
    s.close();
    await sleep(80);
    // دعوة، وبعدها مكالمة: المكالمة هي يلي بترن
    sa.send({ t: 'call', to: b.id, body: 'invite2', ring: true, live: true });
    await sleep(50);
    sa.send({ t: 'call', to: b.id, body: 'offer', ring: true });
    await sleep(80);
    s = await connect(b);
    expect(await s.wait((f) => f.t === 'call')).toMatchObject({ body: 'offer' });
    await sleep(100);
    expect(s.frames.filter((f) => f.t === 'call')).toEqual([]);
    sa.close();
    s.close();
  });

  it('المحظور: دعوته بتنرمى بصمت (ما بيعرف إنه محظور)', async () => {
    const { a, b, sa, sb } = await pair();
    await allow(sb, [], [a.id]);
    sa.send({ t: 'call', to: b.id, body: 'board-invite', ring: true, live: true });
    await sleep(150);
    expect(sb.frames.filter((f) => f.t === 'call')).toEqual([]);
    expect(sa.frames.filter((f) => f.t === 'call_err')).toEqual([]);
    sa.close();
    sb.close();
  });
});
