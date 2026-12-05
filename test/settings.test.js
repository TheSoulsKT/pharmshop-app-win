'use strict';
// Настройки VPN: реклама, свои исключения, Mux, доступ из сети, уровень журнала.
const assert = require('assert');
const { buildConfig, parseDirect } = require('../src/core/config');

const srv = n => ({ outbound: { protocol: 'vless', settings: { vnext: [{ address: 'a.example', port: 443, users: [{ id: 'x', flow: n.flow || '' }] }] }, streamSettings: { network: n.net || 'ws', security: 'tls' } } });
const cfg = (s, o) => JSON.parse(buildConfig(s, o));

const d = parseDirect('Example.com, https://foo.ru/path 10.0.0.0/8 *.bar.org 999.1.1.1');
assert.deepStrictEqual(d.domains, ['example.com', 'foo.ru', 'bar.org']);
assert.deepStrictEqual(d.ips, ['10.0.0.0/8']);
assert.deepStrictEqual(d.bad, ['999.1.1.1']);

let c = cfg(srv({}), { mux: true, allowLan: true, logLevel: 'info', adBlock: true, geoAvailable: true, customDirect: 'a.ru 1.2.3.0/24' });
assert.deepStrictEqual(c.outbounds[0].mux, { enabled: true, concurrency: 8 });
assert.strictEqual(c.inbounds[0].listen, '0.0.0.0');
assert.strictEqual(c.log.loglevel, 'info');
const flat = JSON.stringify(c.routing.rules);
assert(flat.includes('geosite:category-ads-all') && flat.includes('domain:a.ru') && flat.includes('1.2.3.0/24'));

c = cfg(srv({ flow: 'xtls-rprx-vision', net: 'tcp' }), { mux: true });
assert.strictEqual(c.outbounds[0].mux, undefined, 'Mux не включается с Vision');
c = cfg(srv({}), { adBlock: true, geoAvailable: false, customDirect: 'a.ru', logLevel: 'trace' });
assert(!JSON.stringify(c.routing.rules).includes('geosite'), 'без geosite реклама не режется');
assert.strictEqual(c.log.loglevel, 'warning');
assert.strictEqual(c.inbounds[0].listen, '127.0.0.1');
c = cfg(srv({}), { customDirect: 'a.ru', tun: true });
assert(!JSON.stringify(c.routing.rules).includes('domain:a.ru'), 'в TUN исключения не действуют');
console.log('settings.test: ok');
