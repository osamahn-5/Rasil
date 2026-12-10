// رفع الوسائط على أجزاء (0.11.0): بيكمّل من وين وقف، وما حدا غير المرسل بيقدر يكمّل.
import { describe, expect, it } from 'vitest';
import { call, newAccount, rand } from './helpers.js';

const PART = 8 * 1024 * 1024;

function q(o) {
  return new URLSearchParams(Object.entries(o).map(([k, v]) => [k, String(v)])).toString();
}

async function start(a, b, id, size) {
  const r = await call(`/v1/media/${id}/start?to=${b.id}&size=${size}`, { auth: a });
  return { status: r.status, j: await r.json() };
}

function sliceOf(data, n) {
  return data.subarray((n - 1) * PART, Math.min(n * PART, data.length));
}

describe('رفع على أجزاء', () => {
  it('ملف ~١٧ ميغا بـ ٣ أجزاء، مع إعادة جزء انقطع، وبينزل متل ما هو', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const id = crypto.randomUUID();
    const size = 2 * PART + 12345;
    const data = new Uint8Array(size);
    // getRandomValues حدّه ٦٥ ك بالمرة
    for (let i = 0; i < size; i += 65536) data.set(rand(Math.min(65536, size - i)), i);

    const s = await start(a, b, id, size);
    expect(s.status).toBe(200);
    expect(s.j.part).toBe(PART);
    const base = { u: s.j.upload, t: s.j.token, to: b.id, size, exp: s.j.exp };

    const etags = [];
    for (const n of [1, 2, 3]) {
      const r = await call(`/v1/media/${id}/part?${q({ ...base, n })}`, { method: 'PUT', auth: a, body: sliceOf(data, n) });
      expect(r.status).toBe(200);
      etags[n] = (await r.json()).etag;
    }
    // كأنو جواب الجزء ٢ ضاع: منعيده (نفس الرقم بيتبدّل)
    const again = await call(`/v1/media/${id}/part?${q({ ...base, n: 2 })}`, { method: 'PUT', auth: a, body: sliceOf(data, 2) });
    expect(again.status).toBe(200);
    etags[2] = (await again.json()).etag;

    // ناقص جزء: مرفوض
    let r = await call(`/v1/media/${id}/done?${q(base)}`, { auth: a, body: { parts: [{ n: 1, etag: etags[1] }] } });
    expect(r.status).toBe(400);

    r = await call(`/v1/media/${id}/done?${q(base)}`, {
      auth: a,
      body: { parts: [1, 2, 3].map((n) => ({ n, etag: etags[n] })) },
    });
    expect(r.status).toBe(200);

    // «done» مرة تانية (الجواب الأول ضاع): ok
    r = await call(`/v1/media/${id}/done?${q(base)}`, {
      auth: a,
      body: { parts: [1, 2, 3].map((n) => ({ n, etag: etags[n] })) },
    });
    expect(r.status).toBe(200);

    // المستلم بينزّله كامل وصحيح
    r = await call(`/v1/media/${id}`, { method: 'GET', auth: b });
    expect(r.status).toBe(200);
    const got = new Uint8Array(await r.arrayBuffer());
    expect(got.length).toBe(size);
    expect(got.subarray(PART - 4, PART + 4)).toEqual(data.subarray(PART - 4, PART + 4));
    expect(got.subarray(size - 16)).toEqual(data.subarray(size - 16));

    // «start» بعد ما خلص: بيقول خلص (ما بيعيد)
    const s2 = await start(a, b, id, size);
    expect(s2.j.done).toBe(true);
  });

  it('حدا تاني (أو توقيع مزوّر) ما بيقدر يرفع أجزاء', async () => {
    const a = await newAccount();
    const b = await newAccount();
    const c = await newAccount();
    const id = crypto.randomUUID();
    const size = PART + 10;
    const s = await start(a, b, id, size);
    const base = { u: s.j.upload, t: s.j.token, to: b.id, size, exp: s.j.exp };
    // حساب تاني بنفس التوقيع
    let r = await call(`/v1/media/${id}/part?${q({ ...base, n: 2 })}`, { method: 'PUT', auth: c, body: rand(10) });
    expect(r.status).toBe(400);
    // تغيير الحجم أو المستلم بيبطّل التوقيع
    r = await call(`/v1/media/${id}/part?${q({ ...base, size: size + 1, n: 2 })}`, { method: 'PUT', auth: a, body: rand(11) });
    expect(r.status).toBe(400);
    r = await call(`/v1/media/${id}/part?${q({ ...base, to: c.id, n: 2 })}`, { method: 'PUT', auth: a, body: rand(10) });
    expect(r.status).toBe(400);
    // حجم جزء غلط
    r = await call(`/v1/media/${id}/part?${q({ ...base, n: 2 })}`, { method: 'PUT', auth: a, body: rand(9) });
    expect(r.status).toBe(400);
    // رقم جزء برّا المدى
    r = await call(`/v1/media/${id}/part?${q({ ...base, n: 3 })}`, { method: 'PUT', auth: a, body: rand(10) });
    expect(r.status).toBe(400);
    // الصحيح بيمشي
    r = await call(`/v1/media/${id}/part?${q({ ...base, n: 2 })}`, { method: 'PUT', auth: a, body: rand(10) });
    expect(r.status).toBe(200);
  });

  it('الصغير لازم يرتفع بطلب واحد، والمستلم لازم يكون موجود', async () => {
    const a = await newAccount();
    const b = await newAccount();
    let s = await start(a, b, crypto.randomUUID(), PART);
    expect(s.status).toBe(400);
    s = await start(a, { id: crypto.randomUUID() }, crypto.randomUUID(), PART + 1);
    expect(s.status).toBe(404);
    s = await start(a, b, crypto.randomUUID(), 101 * 1024 * 1024);
    expect(s.status).toBe(400);
    const r = await call(`/v1/media/${crypto.randomUUID()}/other`, { auth: a });
    expect(r.status).toBe(404);
  });
});
