// Apple Push Notification service, for the native iOS app (Prumo). Server only.
// Web Push goes through push services that accept any VAPID key; the app's notifications
// need Apple's own service, signed with a key from the developer account (a .p8 file):
//   APNS_KEY       contents of the .p8 (newlines may be written as \n), or APNS_KEY_FILE, its path
//   APNS_KEY_ID    the key's id (10 characters)
//   APNS_TEAM_ID   the team's id
//   APNS_TOPIC     the app's bundle id (default com.vitorsampaio.prumo)
// Without a key, the app's devices are kept but nothing is sent to them.
import http2 from 'node:http2';
import {createPrivateKey, sign} from 'node:crypto';
import {readFileSync} from 'node:fs';

const HOSTS = {
  production: 'https://api.push.apple.com',
  sandbox: 'https://api.sandbox.push.apple.com',
};

export function apnsConfig(env = process.env) {
  let pem = env.APNS_KEY ? env.APNS_KEY.replace(/\\n/g, '\n') : '';
  if (!pem && env.APNS_KEY_FILE) {
    try { pem = readFileSync(env.APNS_KEY_FILE, 'utf8'); } catch (e) { console.error('apns: chave ilegível:', e.message); }
  }
  if (!pem || !env.APNS_KEY_ID || !env.APNS_TEAM_ID) return null;
  try {
    return {
      key: createPrivateKey(pem), keyId: env.APNS_KEY_ID, teamId: env.APNS_TEAM_ID,
      topic: env.APNS_TOPIC || 'com.vitorsampaio.prumo',
      // Tests point both environments at a fake service.
      hosts: env.APNS_HOST ? {production: env.APNS_HOST, sandbox: env.APNS_HOST} : HOSTS,
    };
  } catch (e) {
    console.error('apns: chave inválida:', e.message);
    return null;
  }
}

// A device token is 32 bytes, sent as hex by the app.
export const tokenOk = t => typeof t === 'string' && /^[0-9a-f]{64,200}$/i.test(t);

// The notification as the app gets it: title and body, and the link the app opens on a tap.
export function apnsPayload({title, body, url}) {
  return JSON.stringify({aps: {alert: {title, body}, sound: 'default'}, url: url || '/'});
}

export function createApns(config) {
  if (!config) return null;
  // Apple refuses a token older than an hour, and one renewed more often than every 20 minutes.
  let jwt = null, madeAt = 0;
  function bearer() {
    const now = Math.floor(Date.now() / 1000);
    if (jwt && now - madeAt < 40 * 60) return jwt;
    const part = o => Buffer.from(JSON.stringify(o)).toString('base64url');
    const head = `${part({alg: 'ES256', kid: config.keyId})}.${part({iss: config.teamId, iat: now})}`;
    const sig = sign('sha256', Buffer.from(head), {key: config.key, dsaEncoding: 'ieee-p1363'}).toString('base64url');
    jwt = `${head}.${sig}`;
    madeAt = now;
    return jwt;
  }
  // One HTTP/2 connection per environment, opened on demand and dropped on error or when idle.
  const sessions = new Map();
  function session(env) {
    const open = sessions.get(env);
    if (open && !open.closed && !open.destroyed) return open;
    const s = http2.connect(config.hosts[env]);
    s.on('error', e => { console.error('apns:', e.message); sessions.delete(env); });
    s.on('close', () => sessions.delete(env));
    s.setTimeout(5 * 60 * 1000, () => s.close());
    s.unref();
    sessions.set(env, s);
    return s;
  }
  // Answers {ok, gone}: gone when the token no longer reaches the app (removed, or reset).
  function send(token, env, message, {ttl = 86400, urgent = false} = {}) {
    return new Promise(resolve => {
      let req;
      try {
        req = session(env).request({
          ':method': 'POST', ':path': `/3/device/${token}`,
          authorization: `bearer ${bearer()}`,
          'apns-topic': config.topic, 'apns-push-type': 'alert',
          'apns-priority': urgent ? '10' : '5',
          'apns-expiration': String(Math.floor(Date.now() / 1000) + ttl),
          'content-type': 'application/json',
        });
      } catch (e) {
        console.error('apns:', e.message);
        return resolve({ok: false, gone: false});
      }
      let status = 0, text = '';
      const timer = setTimeout(() => { req.close(); resolve({ok: false, gone: false}); }, 10000);
      req.setEncoding('utf8');
      req.on('response', h => { status = h[':status']; });
      req.on('data', d => { text += d; });
      req.on('end', () => {
        clearTimeout(timer);
        const reason = (() => { try { return JSON.parse(text).reason; } catch { return ''; } })();
        if (status !== 200) console.error('apns:', status, reason);
        resolve({ok: status === 200, gone: status === 410 || reason === 'BadDeviceToken' || reason === 'Unregistered' || reason === 'DeviceTokenNotForTopic'});
      });
      req.on('error', e => { clearTimeout(timer); console.error('apns:', e.message); resolve({ok: false, gone: false}); });
      req.end(apnsPayload(message));
    });
  }
  return {send, close: () => { for (const s of sessions.values()) s.close(); }};
}
