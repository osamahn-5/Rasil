import { exports } from 'cloudflare:workers';
import { describe, expect, it } from 'vitest';

describe('smoke', () => {
  it('health', async () => {
    const r = await exports.default.fetch('https://x/health');
    const j = await r.json();
    expect(j.db).toBe(true);
    expect(j.mailbox).toBe(true);
  });
});
