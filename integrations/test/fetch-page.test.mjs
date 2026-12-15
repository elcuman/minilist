import assert from 'node:assert/strict';
import { test } from 'node:test';
import { assertPublicUrl } from '../supabase/functions/_shared/fetch-page.mjs';
test('özel ağ adresleri engellenir', () => {
  for (const u of ['http://localhost/x', 'http://127.0.0.1/', 'http://10.0.0.5/', 'http://192.168.1.1/', 'http://172.20.0.1/', 'http://169.254.169.254/latest/meta-data', 'http://[::1]/', 'file:///etc/passwd', 'ftp://x.com/'])
    assert.throws(() => assertPublicUrl(u), undefined, u);
  assert.equal(assertPublicUrl('https://www.trendyol.com/a').hostname, 'www.trendyol.com');
});
