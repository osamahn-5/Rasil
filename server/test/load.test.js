// اختبار حمل محلي: ٢٠٠ مستخدم متصلين بنفس الوقت، كل واحد بيبعت ٥ رسائل لأشخاص عشوائيين.
// لازم كل رسالة توصل مرة وحدة بالضبط، وبنفس ترتيب إرسالها من كل مرسل.
import { describe, expect, it } from 'vitest';
import { body, connect, newAccount, sleep, uuid } from './helpers.js';

const USERS = 200;
const PER_USER = 5;

describe('حمل', () => {
  it(`${USERS} مستخدم × ${PER_USER} رسائل: ولا رسالة بتضيع ولا بتتكرر`, async () => {
    const accounts = [];
    for (let i = 0; i < USERS; i++) accounts.push(await newAccount());
    const sockets = await Promise.all(accounts.map((a) => connect(a)));
    await Promise.all(sockets.map((s) => s.wait((f) => f.t === 'ready', 10000)));

    const expected = new Map(); // المستلم → [ids بالترتيب لكل مرسل]
    const t0 = Date.now();
    await Promise.all(
      accounts.map(async (a, i) => {
        for (let k = 0; k < PER_USER; k++) {
          let j = Math.floor(Math.random() * USERS);
          if (j === i) j = (j + 1) % USERS;
          const to = accounts[j].id;
          const id = uuid();
          if (!expected.has(to)) expected.set(to, []);
          expected.get(to).push({ from: a.id, id });
          sockets[i].send({ t: 'send', id, to, body: body(160) });
          await sockets[i].wait((f) => f.t === 'sent' && f.id === id, 10000);
        }
      }),
    );
    const sendMs = Date.now() - t0;

    // كل مستلم لازم يكون وصله كل شي
    await sleep(300);
    let total = 0;
    for (let j = 0; j < USERS; j++) {
      const want = expected.get(accounts[j].id) || [];
      const got = sockets[j].frames.filter((f) => f.t === 'msg');
      expect(got.length).toBe(want.length);
      expect(new Set(got.map((g) => g.id)).size).toBe(got.length);
      // الترتيب من كل مرسل محفوظ
      const bySender = (list) => {
        const m = new Map();
        for (const x of list) {
          if (!m.has(x.from)) m.set(x.from, []);
          m.get(x.from).push(x.id);
        }
        return m;
      };
      const w = bySender(want);
      const g = bySender(got);
      for (const [from, ids] of w) expect(g.get(from)).toEqual(ids);
      total += got.length;
    }
    expect(total).toBe(USERS * PER_USER);
    console.log(`حمل: ${total} رسالة بين ${USERS} مستخدم بـ ${sendMs}ms`);
    for (const s of sockets) s.close();
  }, 120000);
});
