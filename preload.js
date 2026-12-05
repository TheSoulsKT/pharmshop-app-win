'use strict';
const { contextBridge, ipcRenderer } = require('electron');

const inv = (ch, ...a) => ipcRenderer.invoke(ch, ...a);
contextBridge.exposeInMainWorld('vpn', {
  state: () => inv('state:get'),
  logs: () => inv('log:get'),
  copyLogs: () => inv('log:copy'),
  loginEmail: (e, p) => inv('auth:email', e, p),
  tgStart: () => inv('auth:tgStart'),
  tgPoll: id => inv('auth:tgPoll', id),
  tgReopen: () => inv('auth:tgReopen'),
  manualUrl: u => inv('auth:manual', u),
  logout: () => inv('auth:logout'),
  refresh: () => inv('sub:refresh'),
  useSub: id => inv('sub:use', id),
  select: n => inv('servers:select', n),
  pingAll: () => inv('servers:ping'),
  connect: () => inv('vpn:connect'),
  disconnect: () => inv('vpn:disconnect'),
  shopCatalog: force => inv('shop:catalog', force),
  shopQuote: plan => inv('shop:quote', plan),
  shopPay: (plan, provider) => inv('shop:pay', plan, provider),
  shopRenewQuote: (i, days) => inv('shop:renewQuote', i, days),
  shopRenew: (i, provider, days) => inv('shop:renew', i, provider, days),
  payStatus: () => inv('shop:status'),
  payCancel: () => inv('shop:cancel'),
  setSettings: p => inv('settings:set', p),
  openCabinet: () => inv('external:cabinet'),
  coreDownload: () => inv('core:download'),
  updCheck: () => inv('update:check'),
  updDownload: () => inv('update:download'),
  updInstall: () => inv('update:install'),
  updOpen: () => inv('update:open'),
  onState: cb => { ipcRenderer.on('state', (_e, s) => cb(s)); },
  onLog: cb => { ipcRenderer.on('log', (_e, l) => cb(l)); }
});
