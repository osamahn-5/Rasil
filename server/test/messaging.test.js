// الرسائل: الإرسال والاستلام والترتيب والتكرار والسحب من الخلفية والحظر والحضور.
import { describe, expect, it } from 'vitest';
import { body, call, connect, newAccount, sleep, uuid } from './helpers.js';

describe('الإرسال والاستلام', () => {
  it('رسالة بتوصل للمتصل وبتنمسح بعد ack', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    const sb = await connect(b);
    await sa.wait((f) => f.t === 'ready');
    await sb.wait((f) => f.t === 'ready');
    const id = uuid();
    sa.send({ t: 'send', id, to: b.id, body: body() });
    expect(await sa.wait((f) => f.t === 'sent')).toEqual({ t: 'sent', id });
    const m = await sb.wait((f) => f.t === 'msg');
    expect(m.id).toBe(id);
    expect(m.from).toBe(a.id);
    sb.send({ t: 'ack', ids: [id] });
    await sleep(100);
    sb.close();
    // بعد الـ ack ما في شي ناطر
    const sb2 = await connect(b);
    const ready = await sb2.wait((f) => f.t === 'ready');
    expect(ready.pending).toBe(0);
    sa.close();
    sb2.close();
  });

  it('الترتيب مضمون والرسالة المكررة ما بتتخزّن مرتين', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    const ids = Array.from({ length: 5 }, () => uuid());
    for (const id of ids) {
      sa.send({ t: 'send', id, to: b.id, body: body() });
      await sa.wait((f) => f.t === 'sent' && f.id === id);
    }
    // نفس الرسالة مرة تانية
    sa.send({ t: 'send', id: ids[2], to: b.id, body: body() });
    await sa.wait((f) => f.t === 'sent' && f.id === ids[2]);
    const sb = await connect(b);
    const ready = await sb.wait((f) => f.t === 'ready');
    expect(ready.pending).toBe(5);
    const got = [];
    for (let i = 0; i < 5; i++) got.push((await sb.wait((f) => f.t === 'msg')).id);
    expect(got).toEqual(ids);
    sa.close();
    sb.close();
  });

  it('السحب من الخلفية (/v1/inbox) بيجيب وبيمسح', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    const id = uuid();
    sa.send({ t: 'send', id, to: b.id, body: body() });
    await sa.wait((f) => f.t === 'sent');
    let r = await call('/v1/inbox', { auth: b, body: {} });
    let j = await r.json();
    expect(j.msgs.map((m) => m.id)).toEqual([id]);
    r = await call('/v1/inbox', { auth: b, body: { ack: [id] } });
    j = await r.json();
    expect(j.msgs).toEqual([]);
    sa.close();
  });

  it('رسالة لحساب مش موجود بترجع not_on_rasil', async () => {
    const a = await newAccount();
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    const id = uuid();
    sa.send({ t: 'send', id, to: uuid(), body: body() });
    const e = await sa.wait((f) => f.t === 'error');
    expect(e.error).toBe('not_on_rasil');
    sa.close();
  });

  it('المحظور: رسائله بتنرمى بصمت', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sb = await connect(b);
    await sb.wait((f) => f.t === 'ready');
    sb.send({ t: 'peers', allow: [], block: [a.id] });
    await sb.wait((f) => f.t === 'peers_ok');
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    const id = uuid();
    sa.send({ t: 'send', id, to: b.id, body: body() });
    await sa.wait((f) => f.t === 'sent');
    await sleep(100);
    expect(sb.frames.some((f) => f.t === 'msg')).toBe(false);
    sa.close();
    sb.close();
  });

  it('مفتاح الاتصال الخاطئ مرفوض', async () => {
    const a = await newAccount();
    const r = await call('/v1/inbox', { auth: { id: a.id, secret: 'x'.repeat(43) }, body: {} });
    expect(r.status).toBe(401);
  });
});

describe('الحضور وعم يكتب', () => {
  it('عم يكتب بيوصل بس بين جهات الاتصال', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    const sb = await connect(b);
    await sa.wait((f) => f.t === 'ready');
    await sb.wait((f) => f.t === 'ready');
    sa.send({ t: 'typing', to: b.id, on: true });
    await sleep(100);
    expect(sb.frames.some((f) => f.t === 'typing')).toBe(false);
    sa.send({ t: 'peers', allow: [b.id], block: [] });
    await sa.wait((f) => f.t === 'peers_ok');
    sb.send({ t: 'peers', allow: [a.id], block: [] });
    await sb.wait((f) => f.t === 'peers_ok');
    sa.send({ t: 'typing', to: b.id, on: true });
    const t = await sb.wait((f) => f.t === 'typing');
    expect(t).toMatchObject({ from: a.id, on: true });
    sa.close();
    sb.close();
  });

  it('متصل / آخر ظهور حسب الإعداد', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    const sb = await connect(b);
    await sa.wait((f) => f.t === 'ready');
    await sb.wait((f) => f.t === 'ready');
    // a مش من جهات b: مخفي
    sa.send({ t: 'presence', of: b.id });
    expect(await sa.wait((f) => f.t === 'presence')).toMatchObject({ hidden: true });
    sb.send({ t: 'peers', allow: [a.id], block: [] });
    await sb.wait((f) => f.t === 'peers_ok');
    sa.send({ t: 'presence', of: b.id });
    expect(await sa.wait((f) => f.t === 'presence')).toMatchObject({ of: b.id, online: true });
    sa.close();
    sb.close();
  });
});

describe('المكالمات', () => {
  it('الرنّة لغير المتصل بتنحفظ وبتوصل مع الاتصال', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const sa = await connect(a);
    await sa.wait((f) => f.t === 'ready');
    sa.send({ t: 'peers', allow: [b.id], block: [] });
    await sa.wait((f) => f.t === 'peers_ok');
    // b لازم يكون عنده a جهة اتصال
    const sb0 = await connect(b);
    await sb0.wait((f) => f.t === 'ready');
    sb0.send({ t: 'peers', allow: [a.id], block: [] });
    await sb0.wait((f) => f.t === 'peers_ok');
    sb0.close();
    await sleep(50);
    sa.send({ t: 'call', to: b.id, body: 'offer', ring: true });
    await sleep(100);
    // دعوة سبورة بعدها ما بتمحي المكالمة
    sa.send({ t: 'call', to: b.id, body: 'invite', ring: true, live: true });
    await sleep(100);
    const sb = await connect(b);
    const c = await sb.wait((f) => f.t === 'call');
    expect(c).toMatchObject({ from: a.id, body: 'offer' });
    sa.close();
    sb.close();
  });
});
