'use strict';
const assert = require('assert'), fs = require('fs'), os = require('os'), path = require('path'), crypto = require('crypto');
const { ensureCore } = require('../src/core/fetchcore');

(async () => {
  const zip = Buffer.from('fake-zip');
  const sum = crypto.createHash('sha256').update(zip).digest('hex');
  const mk = dgst => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'core-'));
    return { dir, o: {
      dir, need: { xray: true, tun: true }, log() {},
      getJson: async u => u.includes('Xray') ? { tag_name: 'v1.0.0' } : { tag_name: 'v2', assets: [{ name: 'tun2socks-windows-amd64.zip', browser_download_url: 'https://github.com/x/t.zip' }] },
      get: async u => u.endsWith('.dgst') ? Buffer.from(`SHA2-256= ${dgst}\n`) : zip,
      extract: async (z, dest, files) => {
        if (files) files.forEach(f => fs.writeFileSync(path.join(dest, f), 'x'));
        else if (dest.endsWith('t2s')) fs.writeFileSync(path.join(dest, 'tun2socks-windows-amd64.exe'), 'x');
        else { fs.mkdirSync(path.join(dest, 'wintun/bin/amd64'), { recursive: true }); fs.writeFileSync(path.join(dest, 'wintun/bin/amd64/wintun.dll'), 'x'); }
      },
      verifySig: async () => true
    } };
  };
  let t = mk(sum);
  let r = await ensureCore(t.o);
  for (const f of ['xray.exe', 'geoip.dat', 'geosite.dat', 'tun2socks.exe', 'wintun.dll']) assert(fs.existsSync(path.join(t.dir, f)), f);
  assert.deepStrictEqual(r.notes, []);
  assert.deepStrictEqual(fs.readdirSync(t.dir).filter(x => x.startsWith('tmp-')), [], 'временная папка удалена');

  t = mk('0'.repeat(64));
  await assert.rejects(ensureCore(t.o), /не совпала/);
  assert(!fs.existsSync(path.join(t.dir, 'xray.exe')), 'при несовпадении суммы ядро не ставится');

  t = mk(sum); t.o.verifySig = async () => false;
  r = await ensureCore(t.o);
  assert(fs.existsSync(path.join(t.dir, 'xray.exe')) && !fs.existsSync(path.join(t.dir, 'wintun.dll')));
  assert(r.notes.length === 1 && /подпись/.test(r.notes[0]));
  console.log('fetchcore.test: ok');
})().catch(e => { console.error(e); process.exit(1); });
