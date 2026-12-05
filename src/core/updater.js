'use strict';
// Обновления из GitHub Releases (TheSoulsKT/pharmshop-app-win).
// Установленная версия (NSIS) обновляется через electron-updater: проверка → скачивание (с проверкой sha512) → установка.
// Portable-версия и запуск из исходников обновить сами себя не могут: для них только проверка и ссылка на релиз.

const { EventEmitter } = require('events');

const REPO = 'TheSoulsKT/pharmshop-app-win';
const RELEASE_URL_RE = /^https:\/\/github\.com\/TheSoulsKT\/pharmshop-app-win\//;

/** Сравнение версий вида 1.2.3 / v1.2.3-beta: >0, если a новее b. Суффикс после «-» считается более ранним релизом. */
function cmpVersion(a, b) {
  const parse = v => {
    const [core, pre] = String(v || '').trim().replace(/^v/i, '').split('-');
    return { n: core.split('.').map(x => parseInt(x, 10) || 0), pre: !!pre };
  };
  const x = parse(a), y = parse(b);
  for (let i = 0; i < Math.max(x.n.length, y.n.length); i++) {
    const d = (x.n[i] || 0) - (y.n[i] || 0);
    if (d) return d;
  }
  return x.pre === y.pre ? 0 : x.pre ? -1 : 1;
}

/** Описание релиза → короткий обычный текст (разметку и ссылки не показываем). */
function plainNotes(n) {
  if (Array.isArray(n)) n = n.map(x => (x && x.note) || '').join('\n');
  return String(n || '').replace(/<[^>]*>/g, '').replace(/[#*`>_]/g, '').replace(/\r/g, '').replace(/\n{3,}/g, '\n\n').trim().slice(0, 700);
}

class Updater extends EventEmitter {
  /** o: { version, packaged, portable, log, fetchJson } */
  constructor(o) {
    super();
    this.o = o;
    this.log = o.log || (() => {});
    this.fetchJson = o.fetchJson;
    this.au = null;
    this.state = { status: 'idle', current: o.version, version: '', notes: '', progress: 0, error: '', url: '', mode: 'manual' };
    if (o.packaged && !o.portable) {
      try {
        const au = require('electron-updater').autoUpdater;
        au.autoDownload = false;
        au.autoInstallOnAppQuit = false;
        au.allowPrerelease = false;
        au.logger = { info: m => this.log('update', String(m)), warn: m => this.log('update', String(m)), error: m => this.log('update', String(m)), debug() {} };
        au.on('update-available', i => this.set({ status: 'available', version: i.version, notes: plainNotes(i.releaseNotes), url: `https://github.com/${REPO}/releases/tag/v${i.version}` }));
        au.on('update-not-available', () => this.set({ status: 'none', version: '', error: '' }));
        au.on('download-progress', p => this.set({ status: 'downloading', progress: Math.round(p.percent || 0) }));
        au.on('update-downloaded', i => this.set({ status: 'ready', version: i.version, progress: 100 }));
        au.on('error', e => this.set({ status: 'error', error: this.short(e) }));
        this.au = au;
        this.state.mode = 'auto';
      } catch (e) { this.log('update', 'electron-updater недоступен: ' + e.message); }
    }
  }

  short(e) { return String((e && e.message) || e || 'Неизвестная ошибка').split('\n')[0].slice(0, 200); }
  set(patch) { Object.assign(this.state, patch); this.emit('change'); }
  get busy() { return this.state.status === 'checking' || this.state.status === 'downloading'; }

  async check() {
    if (this.busy || this.state.status === 'ready') return;
    this.set({ status: 'checking', error: '' });
    try {
      if (this.au) {
        const r = await this.au.checkForUpdates();
        if (!r) this.set({ status: 'none' });          // режим разработки: проверять нечего
      } else {
        const rel = await this.fetchJson(`https://api.github.com/repos/${REPO}/releases/latest`);
        const ver = String(rel.tag_name || '').replace(/^v/i, '');
        if (ver && cmpVersion(ver, this.o.version) > 0) {
          this.set({ status: 'available', version: ver, notes: plainNotes(rel.body), url: RELEASE_URL_RE.test(rel.html_url || '') ? rel.html_url : `https://github.com/${REPO}/releases/latest` });
        } else this.set({ status: 'none', version: '' });
      }
    } catch (e) { this.set({ status: 'error', error: this.short(e) }); }
  }

  async download() {
    if (!this.au || this.state.status !== 'available') return;
    this.set({ status: 'downloading', progress: 0, error: '' });
    try { await this.au.downloadUpdate(); } catch (e) { this.set({ status: 'error', error: this.short(e) }); }
  }

  install() {
    if (!this.au || this.state.status !== 'ready') return false;
    this.au.quitAndInstall(true, true);   // тихая установка и запуск новой версии
    return true;
  }

  /** Ссылка на страницу релиза (только наш репозиторий). */
  pageUrl() { return RELEASE_URL_RE.test(this.state.url) ? this.state.url : `https://github.com/${REPO}/releases/latest`; }

  /** Периодическая проверка: через 8 с после старта и далее каждые 6 часов. */
  schedule(enabled) {
    const run = () => { if (enabled()) this.check(); };
    setTimeout(run, 8000).unref();
    this.timer = setInterval(run, 6 * 3600 * 1000);
    this.timer.unref();
  }
}

module.exports = { Updater, cmpVersion, plainNotes, REPO };
