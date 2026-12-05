'use strict';
// Скачивает ядро Xray в resources/xray для локального запуска (npm start) и локальной сборки.
// Запуск: npm run fetch-core   (нужен Windows 10+: архив распаковывается встроенным tar.exe)
const fs = require('fs'), path = require('path'), https = require('https'), crypto = require('crypto');
const { execFileSync } = require('child_process');

const OUT = path.join(__dirname, '..', 'resources', 'xray');
const get = (url, bin) => new Promise((res, rej) => {
  https.get(url, { headers: { 'User-Agent': 'pharmvpn-fetch-core', Accept: 'application/vnd.github+json' } }, r => {
    if (r.statusCode >= 300 && r.statusCode < 400 && r.headers.location) return res(get(r.headers.location, bin));
    if (r.statusCode !== 200) return rej(new Error(`${url}: HTTP ${r.statusCode}`));
    const parts = []; r.on('data', c => parts.push(c)); r.on('end', () => res(Buffer.concat(parts)));
  }).on('error', rej);
});

(async () => {
  const rel = JSON.parse((await get('https://api.github.com/repos/XTLS/Xray-core/releases/latest')).toString());
  const base = `https://github.com/XTLS/Xray-core/releases/download/${rel.tag_name}`;
  console.log('Xray-core', rel.tag_name);
  const zip = await get(`${base}/Xray-windows-64.zip`);
  const sum = crypto.createHash('sha256').update(zip).digest('hex');
  try {
    const m = /^\s*SHA2?-?256\s*=\s*([0-9a-f]{64})/im.exec((await get(`${base}/Xray-windows-64.zip.dgst`)).toString());
    if (m && m[1].toLowerCase() !== sum) throw new Error('Сумма архива не совпала с .dgst релиза');
    console.log(m ? 'Сумма совпала с .dgst' : 'В .dgst нет SHA-256, проверка пропущена');
  } catch (e) { if (/не совпала/.test(e.message)) throw e; console.log('.dgst недоступен, проверка пропущена'); }
  fs.mkdirSync(OUT, { recursive: true });
  const tmp = path.join(OUT, 'xray.zip'); fs.writeFileSync(tmp, zip);
  // на Windows берём системный bsdtar (умеет zip), а не tar из Git, который zip не открывает
  const TAR = process.platform === 'win32' ? path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tar.exe') : 'tar';
  execFileSync(TAR, ['-xf', tmp, '-C', OUT, 'xray.exe', 'geoip.dat', 'geosite.dat'], { stdio: 'inherit' });
  fs.unlinkSync(tmp);
  console.log('Готово:', OUT);
})().catch(e => { console.error('Ошибка:', e.message); process.exit(1); });
