'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const DEFAULTS = {
  mode: 'system', dns: 0, fragment: false, ipv6: false, bypassRu: false,
  socksPort: 10808, httpPort: 10809,
  adBlock: false, mux: false, allowLan: false, fragStrong: false, autoBest: false, logLevel: 'warning', customDirect: '',
  autostart: false, startHidden: false, autoConnect: false, closeToTray: true, autoUpdate: true,
  maskLink: false, clipClear: false, customSub: '',
  server: '', subUrl: '', subRaw: '', subAt: 0, hwid: '', refreshEnc: '', vpnPay: ''
};

/** Хранилище настроек в JSON. Ключ входа (refresh) шифруется через Windows DPAPI (Electron safeStorage), если он передан. */
class Store {
  constructor(dir, safe) {
    this.file = path.join(dir, 'settings.json');
    this.safe = safe || null;
    this.data = Object.assign({}, DEFAULTS);
    try {
      const t = JSON.parse(fs.readFileSync(this.file, 'utf8'));
      if (t && typeof t === 'object') Object.assign(this.data, t);
    } catch (e) { /* первый запуск */ }
    if (!this.data.hwid) { this.data.hwid = crypto.randomBytes(8).toString('hex'); this.save(); }
  }
  get(k) { return this.data[k]; }
  set(obj) { Object.assign(this.data, obj); this.save(); }
  save() {
    try {
      fs.mkdirSync(path.dirname(this.file), { recursive: true });
      const tmp = this.file + '.tmp';
      fs.writeFileSync(tmp, JSON.stringify(this.data, null, 2));
      fs.renameSync(tmp, this.file);
    } catch (e) { /* диск недоступен — не роняем приложение */ }
  }
  get refresh() {
    const v = this.data.refreshEnc;
    if (!v) return '';
    try {
      if (v.startsWith('dpapi:') && this.safe) return this.safe.decryptString(Buffer.from(v.slice(6), 'base64'));
      if (v.startsWith('plain:')) return Buffer.from(v.slice(6), 'base64').toString('utf8');
    } catch (e) { /* ключ не расшифровался — придётся войти заново */ }
    return '';
  }
  set refresh(val) {
    if (!val) { this.set({ refreshEnc: '' }); return; }
    if (this.safe && this.safe.isEncryptionAvailable()) {
      this.set({ refreshEnc: 'dpapi:' + this.safe.encryptString(val).toString('base64') });
    } else {
      this.set({ refreshEnc: 'plain:' + Buffer.from(val, 'utf8').toString('base64') });
    }
  }
}

module.exports = { Store, DEFAULTS };
