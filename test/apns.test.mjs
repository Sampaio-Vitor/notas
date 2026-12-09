import {test} from 'node:test';
import assert from 'node:assert/strict';
import http2 from 'node:http2';
import {generateKeyPairSync, verify} from 'node:crypto';
import {apnsConfig, createApns, tokenOk, apnsPayload} from '../apns.mjs';

const {privateKey, publicKey} = generateKeyPairSync('ec', {namedCurve: 'P-256'});
const pem = privateKey.export({type: 'pkcs8', format: 'pem'});

test('config: sem chave, o app não recebe nada', () => {
  assert.equal(apnsConfig({}), null);
  assert.equal(apnsConfig({APNS_KEY: pem, APNS_KEY_ID: 'ABC'}), null);
  assert.equal(apnsConfig({APNS_KEY: 'lixo', APNS_KEY_ID: 'ABC', APNS_TEAM_ID: 'T'}), null);
  const c = apnsConfig({APNS_KEY: pem.replace(/\n/g, '\\n'), APNS_KEY_ID: 'ABC', APNS_TEAM_ID: 'T'});
  assert.equal(c.topic, 'com.vitorsampaio.prumo');
});

test('token e corpo', () => {
  assert.ok(tokenOk('a'.repeat(64)));
  assert.ok(!tokenOk('x'.repeat(64)));
  assert.ok(!tokenOk('ab'));
  assert.deepEqual(JSON.parse(apnsPayload({title: 'Compras', body: 'Mari adicionou leite', url: '/?aba=compras'})),
    {aps: {alert: {title: 'Compras', body: 'Mari adicionou leite'}, sound: 'default'}, url: '/?aba=compras'});
});

test('envia assinado e reconhece aparelho que saiu', async t => {
  const got = [];
  const server = http2.createServer();
  server.on('stream', (stream, headers) => {
    let body = '';
    stream.on('data', d => { body += d; });
    stream.on('end', () => {
      got.push({headers, body});
      const gone = headers[':path'].endsWith('b'.repeat(64));
      stream.respond({':status': gone ? 410 : 200});
      stream.end(gone ? JSON.stringify({reason: 'Unregistered'}) : '');
    });
  });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  const apns = createApns(apnsConfig({APNS_KEY: pem, APNS_KEY_ID: 'KEY1', APNS_TEAM_ID: 'TEAM1', APNS_HOST: `http://127.0.0.1:${server.address().port}`}));
  t.after(() => { apns.close(); server.close(); });

  assert.deepEqual(await apns.send('a'.repeat(64), 'sandbox', {title: 'Oi', body: 'b', url: '/'}, {urgent: true}), {ok: true, gone: false});
  assert.deepEqual(await apns.send('b'.repeat(64), 'production', {title: 'Oi', body: 'b'}), {ok: false, gone: true});

  const [{headers, body}] = got;
  assert.equal(headers['apns-topic'], 'com.vitorsampaio.prumo');
  assert.equal(headers['apns-push-type'], 'alert');
  assert.equal(headers['apns-priority'], '10');
  assert.equal(JSON.parse(body).aps.alert.title, 'Oi');
  const [h, p, s] = headers.authorization.replace('bearer ', '').split('.');
  assert.deepEqual(JSON.parse(Buffer.from(h, 'base64url')), {alg: 'ES256', kid: 'KEY1'});
  assert.equal(JSON.parse(Buffer.from(p, 'base64url')).iss, 'TEAM1');
  assert.ok(verify('sha256', Buffer.from(`${h}.${p}`), {key: publicKey, dsaEncoding: 'ieee-p1363'}, Buffer.from(s, 'base64url')));
  assert.equal(got[1].headers['apns-priority'], '5');
});

test('servidor: o app recebe os avisos de Casa, não os lembretes de reunião, e esquece aparelho que saiu', async () => {
  const {spawn} = await import('node:child_process');
  const {mkdtemp, rm} = await import('node:fs/promises');
  const {tmpdir} = await import('node:os');
  const {join} = await import('node:path');
  const dir = await mkdtemp(join(tmpdir(), 'notas-apns-'));
  const got = [];
  const fake = http2.createServer();
  fake.on('stream', (stream, headers) => {
    let body = '';
    stream.on('data', d => { body += d; });
    stream.on('end', () => {
      const token = headers[':path'].split('/').pop();
      got.push({token, body: JSON.parse(body)});
      const gone = token === 'c'.repeat(64);
      stream.respond({':status': gone ? 410 : 200});
      stream.end(gone ? JSON.stringify({reason: 'Unregistered'}) : '');
    });
  });
  await new Promise(r => fake.listen(0, '127.0.0.1', r));
  const now = new Date(), minutes = now.getUTCHours() * 60 + now.getUTCMinutes() + 10;
  const hm = `${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`;
  const child = spawn(process.execPath, ['server.mjs'], {env: {...process.env, PORT: '0', DATA_DIR: dir, APP_PASSWORD: '', APP_USERS: 'ana:Ana:a,bia:Bia:b', TZ: 'UTC', PUSH_DELAY_MS: '200', PUSH_TICK_MS: '200',
    APNS_KEY: pem, APNS_KEY_ID: 'KEY1', APNS_TEAM_ID: 'TEAM1', APNS_HOST: `http://127.0.0.1:${fake.address().port}`}, stdio: ['ignore', 'pipe', 'pipe']});
  try {
    const url = await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(Error('startup timeout')), 5000);
      child.stdout.on('data', b => { const m = b.toString().match(/http:\/\/[^\s]+/); if (m) { clearTimeout(timer); resolve(m[0]); } });
      child.once('exit', code => reject(Error(`exit ${code}`)));
    });
    const login = async (user, password) => (await fetch(url + '/api/login', {method: 'POST', body: JSON.stringify({user, password})})).headers.get('set-cookie').split(';')[0];
    const ana = await login('ana', 'a'), bia = await login('bia', 'b');
    const post = (cookie, path, body) => fetch(url + path, {method: 'POST', headers: {'Content-Type': 'application/json', cookie}, body: JSON.stringify(body)});
    const until = async (check, ms = 4000) => { const end = Date.now() + ms; while (!check()) { if (Date.now() > end) throw Error('timeout: ' + JSON.stringify(got)); await new Promise(r => setTimeout(r, 50)); } };

    assert.equal((await post(ana, '/api/push/apns', {token: 'zz', env: 'sandbox'})).status, 400);
    assert.equal((await post(ana, '/api/push/apns', {token: 'a'.repeat(64), env: 'outro'})).status, 400);
    assert.equal((await post(ana, '/api/push/test', {})).status, 404);
    const r = await post(ana, '/api/push/apns', {token: 'A'.repeat(64), env: 'sandbox'});
    assert.deepEqual(await r.json(), {ok: true, sending: true});

    await post(bia, '/api/operations', {opId: 'i1', collection: 'shopping', id: 'leite', patch: {text: 'Leite', done: false, listed: true, added: Date.now()}});
    await until(() => got.length >= 1);
    assert.equal(got[0].token, 'a'.repeat(64));
    assert.deepEqual(got[0].body, {aps: {alert: {title: 'Compras', body: 'Bia adicionou Leite'}, sound: 'default'}, url: '/?aba=compras&lista=compras'});

    if (minutes < 24 * 60) {
      got.length = 0;
      await post(ana, '/api/operations', {opId: 'm1', collection: 'tasks', id: 'm1', patch: {text: 'Daily', section: 's0', date: now.toISOString().slice(0, 10), time: hm, end: '', meeting: true, done: false}});
      await new Promise(r => setTimeout(r, 800));
      assert.equal(got.length, 0);
    }

    assert.equal((await post(bia, '/api/push/apns', {token: 'c'.repeat(64), env: 'production'})).status, 200);
    got.length = 0;
    await post(bia, '/api/push/test', {});
    await until(() => got.length >= 1);
    await new Promise(r => setTimeout(r, 200));
    assert.equal((await post(bia, '/api/push/test', {})).status, 404);

    await post(ana, '/api/push/apns/remove', {token: 'a'.repeat(64)});
    assert.equal((await post(ana, '/api/push/test', {})).status, 404);
  } finally {
    await new Promise(r => { child.once('exit', r); child.kill('SIGTERM'); });
    fake.close();
    await rm(dir, {recursive: true, force: true});
  }
});
