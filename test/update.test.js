'use strict';
const assert = require('assert');
const { Updater, cmpVersion, plainNotes } = require('../src/core/updater');

assert(cmpVersion('1.0.1', '1.0.0') > 0);
assert(cmpVersion('v1.10.0', '1.9.9') > 0);
assert(cmpVersion('1.0.0', '1.0.0') === 0);
assert(cmpVersion('1.0.0-beta', '1.0.0') < 0);
assert.strictEqual(plainNotes('<b>Новое</b>\n\n\n\n## Фикс'), 'Новое\n\n Фикс');

(async () => {
  const mk = rel => new Updater({ version: '1.0.0', packaged: false, log() {}, fetchJson: async () => rel });
  let u = mk({ tag_name: 'v1.1.0', body: 'Исправления', html_url: 'https://github.com/TheSoulsKT/pharmshop-app-win/releases/tag/v1.1.0' });
  await u.check();
  assert.strictEqual(u.state.status, 'available'); assert.strictEqual(u.state.version, '1.1.0');
  assert(u.pageUrl().startsWith('https://github.com/TheSoulsKT/'));
  u = mk({ tag_name: 'v1.0.0', body: '', html_url: '' });
  await u.check(); assert.strictEqual(u.state.status, 'none');
  u = mk({ tag_name: 'v2.0.0', body: '', html_url: 'https://evil.example/x' });
  await u.check(); assert(u.pageUrl().startsWith('https://github.com/TheSoulsKT/'), 'чужую ссылку не открываем');
  u = new Updater({ version: '1.0.0', packaged: false, log() {}, fetchJson: async () => { throw new Error('нет сети'); } });
  await u.check(); assert.strictEqual(u.state.status, 'error');
  console.log('update.test: ok');
})().catch(e => { console.error(e); process.exit(1); });
