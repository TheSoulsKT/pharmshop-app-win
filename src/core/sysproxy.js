'use strict';
// Системный прокси Windows (WinINET): HKCU\...\Internet Settings. Права администратора не нужны.
// Перед включением снимается копия прежних значений; она хранится на диске, чтобы вернуть настройки,
// даже если приложение завершилось аварийно.

const { execFile } = require('child_process');
const fs = require('fs');
const path = require('path');

const KEY = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings';
const NAMES = ['ProxyEnable', 'ProxyServer', 'ProxyOverride', 'AutoConfigURL'];
const OVERRIDE = 'localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.20.*;172.21.*;172.22.*;172.23.*;' +
  '172.24.*;172.25.*;172.26.*;172.27.*;172.28.*;172.29.*;172.30.*;172.31.*;192.168.*;<local>';

function run(file, args) {
  return new Promise((resolve, reject) => {
    execFile(file, args, { windowsHide: true, timeout: 15000 }, (err, stdout, stderr) => {
      if (err) reject(new Error((stderr || err.message || '').toString().trim())); else resolve(String(stdout));
    });
  });
}

async function readValue(name) {
  let out;
  try { out = await run('reg.exe', ['query', KEY, '/v', name]); } catch (e) { return null; }
  const m = out.match(/^\s*\S+\s+(REG_\w+)\s+(.*)$/m);
  if (!m) return null;
  return { type: m[1], data: m[2].trim() };
}

async function writeValue(name, v) {
  if (!v) { try { await run('reg.exe', ['delete', KEY, '/v', name, '/f']); } catch (e) { /* значения не было */ } return; }
  let data = v.data;
  if (v.type === 'REG_DWORD') data = String(parseInt(v.data, 16) || 0);
  await run('reg.exe', ['add', KEY, '/v', name, '/t', v.type, '/d', data, '/f']);
}

const PS_REFRESH = `
Add-Type -Namespace W -Name N -MemberDefinition '[DllImport("wininet.dll", SetLastError=true)] public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);'
[void][W.N]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
[void][W.N]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
`;

/** Просит WinINET перечитать настройки, чтобы браузеры подхватили прокси без перезапуска. */
async function notify() {
  try { await run('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', PS_REFRESH]); } catch (e) { /* не критично */ }
}

class SysProxy {
  constructor(dir) { this.backupFile = path.join(dir, 'sysproxy-backup.json'); }

  supported() { return process.platform === 'win32'; }

  hasBackup() { return fs.existsSync(this.backupFile); }

  async enable(httpPort) {
    if (!this.supported()) throw new Error('Системный прокси поддерживается только в Windows');
    if (!this.hasBackup()) {
      const snap = {};
      for (const n of NAMES) snap[n] = await readValue(n);
      fs.mkdirSync(path.dirname(this.backupFile), { recursive: true });
      fs.writeFileSync(this.backupFile, JSON.stringify(snap));
    }
    // PAC-скрипт имел бы приоритет над ручным прокси, поэтому на время подключения его убираем (вернём при отключении)
    await writeValue('AutoConfigURL', null);
    await writeValue('ProxyServer', { type: 'REG_SZ', data: `127.0.0.1:${httpPort}` });
    await writeValue('ProxyOverride', { type: 'REG_SZ', data: OVERRIDE });
    await writeValue('ProxyEnable', { type: 'REG_DWORD', data: '0x1' });
    await notify();
  }

  async restore() {
    if (!this.supported() || !this.hasBackup()) return false;
    let snap;
    try { snap = JSON.parse(fs.readFileSync(this.backupFile, 'utf8')); } catch (e) { snap = null; }
    if (snap) {
      for (const n of ['ProxyServer', 'ProxyOverride', 'AutoConfigURL', 'ProxyEnable']) await writeValue(n, snap[n] || null);
      if (!snap.ProxyEnable) await writeValue('ProxyEnable', { type: 'REG_DWORD', data: '0x0' });
    }
    try { fs.unlinkSync(this.backupFile); } catch (e) { /* уже удалён */ }
    await notify();
    return true;
  }

  /** Синхронное восстановление при выходе (на 'exit' асинхронный код уже не выполнится). */
  restoreSync() {
    if (!this.supported() || !this.hasBackup()) return;
    const { execFileSync } = require('child_process');
    let snap = null;
    try { snap = JSON.parse(fs.readFileSync(this.backupFile, 'utf8')); } catch (e) { /* нет копии */ }
    const w = (n, v) => {
      try {
        if (!v) execFileSync('reg.exe', ['delete', KEY, '/v', n, '/f'], { windowsHide: true, stdio: 'ignore' });
        else execFileSync('reg.exe', ['add', KEY, '/v', n, '/t', v.type, '/d', v.type === 'REG_DWORD' ? String(parseInt(v.data, 16) || 0) : v.data, '/f'], { windowsHide: true, stdio: 'ignore' });
      } catch (e) { /* значения не было */ }
    };
    if (snap) for (const n of ['ProxyServer', 'ProxyOverride', 'AutoConfigURL', 'ProxyEnable']) w(n, snap[n] || null);
    if (!snap || !snap.ProxyEnable) w('ProxyEnable', { type: 'REG_DWORD', data: '0x0' });
    try { fs.unlinkSync(this.backupFile); } catch (e) { /* уже удалён */ }
  }
}

module.exports = { SysProxy };
