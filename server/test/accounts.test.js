// الحسابات والمفاتيح والوسائط.
import { env } from 'cloudflare:workers';
import { describe, expect, it } from 'vitest';
import { body, call, connect, keyBody, makeTicket, newAccount, newPhone, randSecret, sleep, uuid } from './helpers.js';

describe('عمل الحساب', () => {
  it('التذكرة بتنستعمل مرة وحدة', async () => {
    const phone = newPhone();
    const ticket = await makeTicket(phone);
    const r1 = await call('/v1/account/create', { body: keyBody(ticket, randSecret()) });
    expect((await r1.json()).ok).toBe(true);
    const r2 = await call('/v1/account/create', { body: keyBody(ticket, randSecret()) });
    expect(r2.status).toBe(410);
  });

  it('مفتاح بحجم غلط مرفوض', async () => {
    const ticket = await makeTicket(newPhone());
    const b = keyBody(ticket, randSecret());
    b.identity_key = btoa('short');
    const r = await call('/v1/account/create', { body: b });
    expect((await r.json()).error).toBe('bad_identity_key');
  });

  it('نفس الرقم من موبايل جديد: نفس رقم الحساب، والقديم ما عاد بيقدر يدخل', async () => {
    const a = await newAccount();
    const ticket = await makeTicket(a.phone);
    const secret2 = randSecret();
    const r = await call('/v1/account/create', { body: keyBody(ticket, secret2) });
    const j = await r.json();
    expect(j.account_id).toBe(a.id);
    expect(j.existing).toBe(true);
    const old = await call('/v1/inbox', { auth: a, body: {} });
    expect(old.status).toBe(401);
    const neu = await call('/v1/inbox', { auth: { id: a.id, secret: secret2 }, body: {} });
    expect(neu.status).toBe(200);
  });
});

describe('جلب المفاتيح', () => {
  it('بالرقم: بيرجّع المفاتيح، والمفتاح لمرة وحدة ما بيتكرر', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const r1 = await (await call('/v1/keys/bundle', { auth: a, body: { phone: b.phone } })).json();
    const r2 = await (await call('/v1/keys/bundle', { auth: a, body: { phone: b.phone } })).json();
    expect(r1.account_id).toBe(b.id);
    expect(r1.one_time_prekey.id).not.toBe(r2.one_time_prekey.id);
  });

  it('رقم مش موجود: not_on_rasil', async () => {
    const a = await newAccount();
    const r = await call('/v1/keys/bundle', { auth: a, body: { phone: newPhone() } });
    expect(r.status).toBe(404);
  });

  it('بدون دخول: 401', async () => {
    const r = await call('/v1/keys/bundle', { body: { phone: newPhone() } });
    expect(r.status).toBe(401);
  });
});

describe('الوسائط', () => {
  it('الرفع والتنزيل والمسح بس للمرسل والمستلم', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const c = await newAccount();
    const id = crypto.randomUUID();
    const data = crypto.getRandomValues(new Uint8Array(1000));
    let r = await call(`/v1/media/${id}?to=${b.id}`, { method: 'PUT', auth: a, body: data });
    expect(r.status).toBe(200);
    r = await call(`/v1/media/${id}`, { method: 'GET', auth: c });
    expect(r.status).toBe(404);
    r = await call(`/v1/media/${id}`, { method: 'GET', auth: b });
    expect(r.status).toBe(200);
    expect(new Uint8Array(await r.arrayBuffer())).toEqual(data);
    r = await call(`/v1/media/${id}`, { method: 'DELETE', auth: b });
    expect(r.status).toBe(200);
    r = await call(`/v1/media/${id}`, { method: 'GET', auth: a });
    expect(r.status).toBe(404);
  });
});
