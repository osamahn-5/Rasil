// اختبارات السيرفر: بتشغّل السيرفر الحقيقي محلياً (workerd) مع D1 وصناديق البريد وR2،
// بدون ما تلمس كلاود فلير أبداً.
import path from 'node:path';
import { cloudflareTest, readD1Migrations } from '@cloudflare/vitest-plugin';
import { defineConfig } from 'vitest/config';

export default defineConfig(async () => {
  const migrations = await readD1Migrations(path.join(import.meta.dirname, 'migrations'));
  return {
    plugins: [
      cloudflareTest({
        wrangler: { configPath: './wrangler.jsonc' },
        miniflare: {
          bindings: {
            TEST_MIGRATIONS: migrations,
            TELEGRAM_BOT_TOKEN: 'test-bot-token',
            ADMIN_TOKEN: 'test-admin-token-0123456789abcdef',
            PEPPER: 'test-pepper-0123456789abcdef0123456789',
          },
        },
      }),
    ],
    test: {
      setupFiles: ['./test/apply-migrations.js'],
      testTimeout: 20000,
    },
  };
});
