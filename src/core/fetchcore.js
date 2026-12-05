'use strict';
// Докачка недостающих компонентов в папку данных приложения: ядро Xray (+ geoip/geosite), tun2socks и wintun.dll.
// Нужна, если в сборке их нет. Источники: официальные релизы XTLS/Xray-core, xjasonlyu/tun2socks и wintun.net.
// Целостность: sha256 архива Xray сверяется с .dgst релиза; wintun.dll принимается только с цифровой подписью WireGuard.

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFile } = require('child_process');

const WINTUN_URL = 'https://www.wintun.net/builds/wintun-0.14.1.zip';

const run = (cmd, args) => new Promise((res, rej) =>
  execFile(cmd, args, { windowsHide: true, timeout: 120000, maxBuffer: 1 << 20 }, (e, out, err) => e ? rej(new Error((err || e.message).toString().trim().split('\n')[0])) : res(String(out))));

/** Распаковка zip встроенным в Windows 10+ tar.exe. */
const defaultExtract = (zip, dest, files) => run('tar', ['-xf', zip, '-C', dest, ...(files || [])]);

/** Проверка подписи wintun.dll через PowerShell. */
const defaultVerifySig = async dll => {
  const out = await run('powershell.exe', ['-NoProfile', '-Command', `$s = Get-AuthenticodeSignature -LiteralPath '${dll.replace(/'/g, "''")}'; "$($s.Status)|$($s.SignerCertificate.Subject)"`]);
  const [status, subj] = out.trim().split('|');
  return status === 'Valid' && /WireGuard/i.test(subj || '');
};

/**
 * @param {object} o { dir, get(url)->Buffer, getJson(url), onStep(text), log, extract, verifySig, need: {xray, tun} }
 * Скачивает только то, чего нет. Ошибка Xray фатальна, ошибка TUN-компонентов — нет (вернётся в notes).
 */
async function ensureCore(o) {
  const { dir, get, getJson } = o;
  const step = o.onStep || (() => {}), log = o.log || (() => {});
  const extract = o.extract || defaultExtract, verifySig = o.verifySig || defaultVerifySig;
  const has = f => fs.existsSync(path.join(dir, f));
  const notes = [];
  fs.mkdirSync(dir, { recursive: true });
  const tmp = fs.mkdtempSync(path.join(dir, 'tmp-'));
  const cleanup = () => { try { fs.rmSync(tmp, { recursive: true, force: true }); } catch (e) { /* не критично */ } };

  try {
    // ---- Xray ----
    if (o.need.xray && !(has('xray.exe') && has('geoip.dat') && has('geosite.dat'))) {
      step('Ядро Xray: поиск последней версии…');
      const rel = await getJson('https://api.github.com/repos/XTLS/Xray-core/releases/latest');
      const base = `https://github.com/XTLS/Xray-core/releases/download/${rel.tag_name}`;
      step(`Ядро Xray ${rel.tag_name}: загрузка…`);
      const zip = await get(`${base}/Xray-windows-64.zip`);
      const sum = crypto.createHash('sha256').update(zip).digest('hex');
      let dgst = null;
      try { dgst = /^\s*SHA2?-?256\s*=\s*([0-9a-f]{64})/im.exec((await get(`${base}/Xray-windows-64.zip.dgst`)).toString()); } catch (e) { log('core', '.dgst недоступен, проверка по нему пропущена'); }
      if (dgst && dgst[1].toLowerCase() !== sum) throw new Error('Контрольная сумма ядра не совпала с релизом. Загрузка отменена.');
      const zp = path.join(tmp, 'xray.zip'); fs.writeFileSync(zp, zip);
      step('Ядро Xray: распаковка…');
      await extract(zp, tmp, ['xray.exe', 'geoip.dat', 'geosite.dat']);
      for (const f of ['xray.exe', 'geoip.dat', 'geosite.dat']) fs.copyFileSync(path.join(tmp, f), path.join(dir, f));
      log('core', `Xray ${rel.tag_name} установлен`);
    }

    // ---- TUN: tun2socks и wintun ----
    if (o.need.tun) {
      try {
        if (!has('tun2socks.exe')) {
          step('tun2socks: загрузка…');
          const rel = await getJson('https://api.github.com/repos/xjasonlyu/tun2socks/releases/latest');
          const a = (rel.assets || []).find(x => x.name === 'tun2socks-windows-amd64.zip');
          if (!a) throw new Error('в релизе нет tun2socks-windows-amd64.zip');
          const zp = path.join(tmp, 't2s.zip'); fs.writeFileSync(zp, await get(a.browser_download_url));
          const out = path.join(tmp, 't2s'); fs.mkdirSync(out);
          await extract(zp, out);
          const exe = fs.readdirSync(out).find(f => /\.exe$/i.test(f));
          if (!exe) throw new Error('в архиве нет exe');
          fs.copyFileSync(path.join(out, exe), path.join(dir, 'tun2socks.exe'));
          log('core', `tun2socks ${rel.tag_name} установлен`);
        }
        if (!has('wintun.dll')) {
          step('wintun: загрузка…');
          const zp = path.join(tmp, 'wintun.zip'); fs.writeFileSync(zp, await get(WINTUN_URL));
          const out = path.join(tmp, 'wintun'); fs.mkdirSync(out);
          await extract(zp, out);
          const dll = path.join(out, 'wintun', 'bin', 'amd64', 'wintun.dll');
          if (!fs.existsSync(dll)) throw new Error('в архиве нет wintun.dll');
          if (!(await verifySig(dll))) throw new Error('подпись wintun.dll не прошла проверку');
          fs.copyFileSync(dll, path.join(dir, 'wintun.dll'));
          log('core', 'wintun.dll установлен (подпись WireGuard проверена)');
        }
      } catch (e) { notes.push('TUN: ' + e.message); log('core', 'TUN-компоненты: ' + e.message); }
    }
  } finally { cleanup(); }
  return { notes };
}

module.exports = { ensureCore };
