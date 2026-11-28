// سيرفر رَسيل (Cloudflare Worker)
// المرحلة ٠: سيرفر تجريبي بيرد إنه شغّال.
// قاعدة: ما منسجّل عناوين IP ولا أي شي عن المستخدمين.

const VERSION = '0.0.1';

function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  });
}

export default {
  async fetch(request) {
    const url = new URL(request.url);

    if (request.method === 'GET' && url.pathname === '/health') {
      return json({
        ok: true,
        name: 'rasil',
        message: 'أهلاً من سيرفر رَسيل',
        version: VERSION,
        time: new Date().toISOString(),
      });
    }

    return json({ ok: false, error: 'not_found' }, 404);
  },
};
