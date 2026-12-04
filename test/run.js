'use strict';
const assert = require('assert');
const crypto = require('crypto');
const sub = require('../src/core/sub');
const { buildConfig } = require('../src/core/config');
const { solveChallengeText, rawObject } = require('../src/core/api');
const { Store } = require('../src/core/store');
const os = require('os'), fs = require('fs'), path = require('path');

let n = 0;
const t = async (name, fn) => { try { await fn(); n++; console.log('ok  ', name); } catch (e) { console.error('FAIL', name, '\n', e.stack); process.exitCode = 1; } };
const b64 = s => Buffer.from(s).toString('base64');

const VLESS_REALITY = 'vless://11111111-2222-3333-4444-555555555555@example.com:443?type=tcp&security=reality&sni=www.example.org&fp=chrome&pbk=PUBKEY&sid=ab12&spx=%2F&flow=xtls-rprx-vision&encryption=none#%F0%9F%87%A9%F0%9F%87%AA%20Germany';
const VLESS_WS = 'vless://uuid-2@ws.example.com:8443?type=ws&security=tls&sni=ws.example.com&host=cdn.example.com&path=%2Fray&alpn=h2,http/1.1&fp=firefox#WS';
const TROJAN = 'trojan://p%40ss@t.example.com:443?sni=t.example.com#Trojan';
const VMESS = 'vmess://' + b64(JSON.stringify({ v: '2', ps: 'VM', add: 'vm.example.com', port: '443', id: 'vmid', aid: '0', net: 'ws', type: 'none', host: 'h.example.com', path: '/p', tls: 'tls', sni: 'vm.example.com' }));
const SS_NEW = 'ss://' + b64('aes-256-gcm:secret') + '@ss.example.com:8388#SS';
const SS_V6 = 'ss://' + b64('chacha20-ietf-poly1305:pw') + '@[2001:db8::1]:8388#SS6';

(async () => {
  await t('vless reality', () => {
    const [s] = sub.parse(VLESS_REALITY);
    assert.strictEqual(s.name, '🇩🇪 Germany');
    const o = s.outbound;
    assert.strictEqual(o.settings.vnext[0].address, 'example.com');
    assert.strictEqual(o.settings.vnext[0].users[0].flow, 'xtls-rprx-vision');
    assert.strictEqual(o.streamSettings.security, 'reality');
    assert.strictEqual(o.streamSettings.realitySettings.publicKey, 'PUBKEY');
    assert.strictEqual(o.streamSettings.realitySettings.spiderX, '/');
  });
  await t('vless ws tls', () => {
    const [s] = sub.parse(VLESS_WS);
    const st = s.outbound.streamSettings;
    assert.strictEqual(st.network, 'ws');
    assert.strictEqual(st.wsSettings.path, '/ray');
    assert.strictEqual(st.wsSettings.headers.Host, 'cdn.example.com');
    assert.deepStrictEqual(st.tlsSettings.alpn, ['h2', 'http/1.1']);
  });
  await t('trojan, vmess, ss, ipv6', () => {
    const l = sub.parse([TROJAN, VMESS, SS_NEW, SS_V6].join('\n'));
    assert.strictEqual(l.length, 4);
    assert.strictEqual(l[0].outbound.settings.servers[0].password, 'p@ss');
    assert.strictEqual(l[1].outbound.streamSettings.network, 'ws');
    assert.strictEqual(l[2].outbound.settings.servers[0].method, 'aes-256-gcm');
    assert.strictEqual(l[3].outbound.settings.servers[0].address, '2001:db8::1');
  });
  await t('base64 подписка и мусорные строки', () => {
    const l = sub.parse(b64([VLESS_REALITY, 'garbage', 'vless://broken', TROJAN].join('\n')));
    assert.strictEqual(l.length, 2);
  });
  await t('Xray-JSON массив и объект', () => {
    const a = sub.parse(JSON.stringify([{ remarks: 'A', outbounds: [] }, { outbounds: [] }, { nothing: 1 }]));
    assert.deepStrictEqual(a.map(x => x.name), ['A', 'Сервер 2']);
    assert.strictEqual(sub.parse('{"outbounds":[]}').length, 1);
  });
  await t('заглушка лимита устройств и ошибки', () => {
    assert.throws(() => sub.parse('vless://u@h.com:443#Превышен лимит устройств'), sub.DeviceLimit);
    assert.throws(() => sub.parse('<html></html>'), /веб-страницу/);
    assert.throws(() => sub.parse(''), /пустой/);
    assert.throws(() => sub.parse('{"a":'), /разобрать/);
    const mixed = sub.parse([VLESS_WS, 'vless://u@h.com:443#Device limit exceeded'].join('\n'));
    assert.strictEqual(mixed.length, 1);
  });
  await t('endpoint', () => {
    assert.deepStrictEqual(sub.endpoint(sub.parse(VLESS_WS)[0]), ['ws.example.com', 8443]);
    const full = { full: { outbounds: [{ protocol: 'freedom' }, { protocol: 'vless', settings: { vnext: [{ address: 'x.com', port: 1 }] } }] } };
    assert.deepStrictEqual(sub.endpoint(full), ['x.com', 1]);
  });

  await t('buildConfig: ссылка', () => {
    const [s] = sub.parse(VLESS_REALITY);
    const c = JSON.parse(buildConfig(s, { socksPort: 1080, httpPort: 1081, dns: 2 }));
    assert.strictEqual(c.outbounds[0].tag, 'proxy');
    assert.deepStrictEqual(c.dns.servers, ['9.9.9.9', '149.112.112.112']);
    assert.strictEqual(c.inbounds.length, 2);
    assert.strictEqual(c.inbounds[0].port, 1080);
    assert.strictEqual(c.inbounds[1].protocol, 'http');
    assert.strictEqual(c.routing.rules[0].ip[0], '2000::/3');        // IPv6 заблокирован по умолчанию
    assert.strictEqual(c.routing.rules[0].outboundTag, 'pharm-block');
    assert.ok(c.outbounds.some(o => o.tag === 'pharm-block'));
    assert.ok(!JSON.stringify(c).includes('"tun"'));
  });
  await t('buildConfig: ipv6 включён, fragment, ru-direct', () => {
    const [s] = sub.parse(VLESS_REALITY);
    const c = JSON.parse(buildConfig(s, { ipv6: true, fragment: true, bypassRu: true, geoAvailable: true }));
    assert.ok(!c.outbounds.some(o => o.tag === 'pharm-block'));
    assert.strictEqual(c.outbounds[0].streamSettings.sockopt.dialerProxy, 'pharm-frag');
    assert.ok(c.outbounds.some(o => o.tag === 'pharm-frag' && o.settings.fragment));
    assert.strictEqual(c.routing.domainStrategy, 'IPIfNonMatch');
    assert.deepStrictEqual(c.routing.rules[1].ip, ['geoip:ru']);
    const noGeo = JSON.parse(buildConfig(s, { bypassRu: true, geoAvailable: false }));
    assert.ok(!JSON.stringify(noGeo).includes('geoip:ru'));
  });
  await t('buildConfig: полный конфиг подписки — geo-правила вычищаются, подписка не портится', () => {
    const full = {
      remarks: 'R',
      outbounds: [{ tag: 'out1', protocol: 'vless', settings: { vnext: [{ address: 'a.com', port: 443, users: [] }] } }, { tag: 'direct', protocol: 'freedom' }],
      routing: { domainStrategy: 'AsIs', rules: [
        { type: 'field', domain: ['geosite:ru-blocked'], outboundTag: 'out1' },
        { type: 'field', ip: ['geoip:private', 'geoip:ru'], outboundTag: 'direct' },
        { type: 'field', domain: ['full:keep.me'], outboundTag: 'out1' }
      ] },
      dns: { servers: [{ address: '1.1.1.1', domains: ['geosite:ru-available-only-inside'] }, '8.8.8.8'] },
      inbounds: [{ tag: 'old', protocol: 'socks', port: 1 }]
    };
    const s = { name: 'R', outbound: null, full };
    const before = JSON.stringify(full);
    const c = JSON.parse(buildConfig(s, {}));
    assert.strictEqual(JSON.stringify(full), before);
    const flat = JSON.stringify(c);
    assert.ok(!flat.includes('geosite:') && !flat.includes('geoip:'));
    assert.ok(flat.includes('keep.me'));
    assert.ok(c.routing.rules.some(r => r.ip && r.ip.includes('10.0.0.0/8')));   // geoip:private → список адресов
    assert.deepStrictEqual(c.dns.servers, ['8.8.8.8']);
    assert.strictEqual(c.inbounds.length, 2);
    assert.ok(!('remarks' in c));
  });

  await t('капча ALTCHA: решение проверяется независимо', async () => {
    const nonce = crypto.randomBytes(16), salt = crypto.randomBytes(16);
    // подбираем задачу: префикс — первые hex-символы ключа для counter=37
    const pwd = Buffer.alloc(20); nonce.copy(pwd); pwd.writeUInt32BE(37, 16);
    const key = crypto.pbkdf2Sync(pwd, salt, 50, 32, 'sha256').toString('hex');
    const text = `{"parameters":{"algorithm":"PBKDF2/SHA-256","cost":50,"keyLength":32,"keyPrefix":"${key.slice(0, 3)}","nonce":"${nonce.toString('hex')}","salt":"${salt.toString('hex')}"},"signature":"sig\\"x"}`;
    const out = await solveChallengeText(text, 20000);
    const p = JSON.parse(Buffer.from(out, 'base64').toString('utf8'));
    assert.strictEqual(p.challenge.signature, 'sig"x');
    const pw2 = Buffer.alloc(20); nonce.copy(pw2); pw2.writeUInt32BE(p.solution.counter, 16);
    const k2 = crypto.pbkdf2Sync(pw2, salt, 50, 32, 'sha256').toString('hex');
    assert.strictEqual(k2, p.solution.derivedKey);
    assert.ok(k2.startsWith(key.slice(0, 3)));
    assert.ok(Buffer.from(out, 'base64').toString().includes(`"parameters":{"algorithm":"PBKDF2/SHA-256","cost":50`));  // порядок полей сохранён
    assert.strictEqual(await solveChallengeText('{"enabled":false}'), '');
    assert.strictEqual(rawObject('{"a":{"x":"}"},"parameters":{"k":"{\\"}"}}', 'parameters'), '{"k":"{\\"}"}');
  });

  await t('Store: настройки, hwid, ключ входа', () => {
    const d = fs.mkdtempSync(path.join(os.tmpdir(), 'pv-'));
    const s = new Store(d, null);
    assert.ok(/^[0-9a-f]{16}$/.test(s.get('hwid')));
    s.refresh = 'tok123';
    const s2 = new Store(d, null);
    assert.strictEqual(s2.refresh, 'tok123');
    assert.strictEqual(s2.get('hwid'), s.get('hwid'));
    s2.refresh = '';
    assert.strictEqual(new Store(d, null).refresh, '');
    const fake = { isEncryptionAvailable: () => true, encryptString: v => Buffer.from('E' + v), decryptString: b => b.toString().slice(1) };
    const s3 = new Store(d, fake); s3.refresh = 'abc';
    assert.ok(s3.get('refreshEnc').startsWith('dpapi:'));
    assert.strictEqual(new Store(d, fake).refresh, 'abc');
  });

  console.log(`\n${n} проверок пройдено`);
})();
