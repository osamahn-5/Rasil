// الدفعة ٣: بيانات الدخول لخادم TURN (لما الموبايلين ما بيقدروا يحكوا مباشرة).
//
// GET /v1/turn  ← {ok, iceServers}
//
// - أغلب المكالمات بتمشي مباشرة بين الموبايلين (STUN، مجاني).
// - إذا الشبكة ما بتسمح (متل بعض شبكات الموبايل)، الصوت بيمرق عبر TURN تبع كلاود فلير
//   (أول ١٠٠٠ غيغا بالشهر مجانية). الصوت بيضل مشفّر (DTLS-SRTP)، وTURN ما بيقدر يسمعه.
// - بيانات الدخول مؤقتة (ساعتين)، ومفتاح TURN بـ Cloudflare Secrets بس:
//   TURN_KEY_ID و TURN_KEY_TOKEN (بينتقلوا من GitHub Secrets وقت الرفع).
// - إذا مش موجودين: STUN بس (المكالمات بتمشي على أغلب الشبكات).

import { authenticate } from './account.js';
import { fail, json } from './register.js';

const STUN_ONLY = [{ urls: ['stun:stun.cloudflare.com:3478', 'stun:stun.cloudflare.com:53'] }];

export async function turnCredentials(request, env) {
  const who = await authenticate(request, env);
  if (!who) return fail('unauthorized', 401);
  if (env.CALL_LIMIT) {
    try {
      const { success } = await env.CALL_LIMIT.limit({ key: 'turn:' + who.id });
      if (!success) return fail('too_many_requests', 429);
    } catch {
      // منكمّل
    }
  }
  if (!env.TURN_KEY_ID || !env.TURN_KEY_TOKEN) return json({ ok: true, iceServers: STUN_ONLY, turn: false });
  try {
    const r = await fetch(
      `https://rtc.live.cloudflare.com/v1/turn/keys/${env.TURN_KEY_ID}/credentials/generate-ice-servers`,
      {
        method: 'POST',
        headers: { authorization: `Bearer ${env.TURN_KEY_TOKEN}`, 'content-type': 'application/json' },
        body: JSON.stringify({ ttl: 7200 }),
      },
    );
    const j = await r.json().catch(() => ({}));
    if (!r.ok || !Array.isArray(j.iceServers)) return json({ ok: true, iceServers: STUN_ONLY, turn: false });
    return json({ ok: true, iceServers: j.iceServers, turn: true });
  } catch {
    return json({ ok: true, iceServers: STUN_ONLY, turn: false });
  }
}
