import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import {
  createJobkonekMcpOAuthService,
  JOBKONEK_MCP_OAUTH_SCOPE,
  JOBKONEK_MCP_RESOURCE_PATH,
} from './jobkonek-mcp-oauth.js';

const CLIENT_ID = 'https://chatgpt.com/oauth/client.json';
const REDIRECT_URI = 'https://chatgpt.com/connector_platform_oauth_redirect';
const ORIGIN = 'https://peso.example';

function matches(document, query) {
  if (!query || typeof query !== 'object') return true;
  for (const [key, expected] of Object.entries(query)) {
    if (key === '$or') {
      if (!expected.some((clause) => matches(document, clause))) return false;
      continue;
    }
    const actual = document[key];
    if (expected && typeof expected === 'object' && !(expected instanceof Date)) {
      if (Object.hasOwn(expected, '$exists')) {
        if ((actual !== undefined) !== expected.$exists) return false;
      }
      if (expected.$gt !== undefined && !(actual > expected.$gt)) return false;
    } else if (actual instanceof Date && expected instanceof Date) {
      if (actual.getTime() !== expected.getTime()) return false;
    } else if (actual !== expected) return false;
  }
  return true;
}

function fakeDb() {
  const data = new Map();
  const indexes = [];
  return {
    data,
    indexes,
    collection(name) {
      if (!data.has(name)) data.set(name, []);
      const records = data.get(name);
      return {
        async createIndex(keys, options) { indexes.push({ collection: name, keys, options }); },
        async insertOne(document) {
          records.push(structuredClone(document));
          return { insertedId: document._id || String(records.length) };
        },
        async findOne(query) {
          const item = records.find((record) => matches(record, query));
          return item ? structuredClone(item) : null;
        },
        async deleteOne(query) {
          const index = records.findIndex((record) => matches(record, query));
          if (index < 0) return { deletedCount: 0 };
          records.splice(index, 1);
          return { deletedCount: 1 };
        },
        async updateOne(query, update) {
          const item = records.find((record) => matches(record, query));
          if (!item) return { matchedCount: 0, modifiedCount: 0 };
          Object.assign(item, structuredClone(update.$set || {}));
          for (const key of Object.keys(update.$unset || {})) delete item[key];
          return { matchedCount: 1, modifiedCount: 1 };
        },
        async updateMany(query, update) {
          let modifiedCount = 0;
          for (const item of records.filter((record) => matches(record, query))) {
            Object.assign(item, structuredClone(update.$set || {}));
            modifiedCount += 1;
          }
          return { matchedCount: modifiedCount, modifiedCount };
        },
      };
    },
  };
}

function mockResponse() {
  return {
    headers: {},
    statusCode: 200,
    setHeader(name, value) { this.headers[name] = value; },
    status(code) { this.statusCode = code; return this; },
    json(body) { this.body = body; return this; },
    send(body) { this.body = body; return this; },
    end(body) { this.body = body; return this; },
  };
}

function request(db, { url = '/', body = {}, cookie = '', host = 'peso.example' } = {}) {
  return {
    url,
    body,
    headers: {
      host,
      'x-forwarded-proto': 'https',
      ...(cookie ? { cookie } : {}),
    },
    app: { locals: { db } },
  };
}

function pkce() {
  const verifier = crypto.randomBytes(32).toString('base64url');
  const challenge = crypto.createHash('sha256').update(verifier).digest('base64url');
  return { verifier, challenge };
}

function createService(db, { now = () => Date.now(), isActiveAdmin = async (uid) => uid === 'peso-admin' } = {}) {
  return createJobkonekMcpOAuthService({
    env: { NODE_ENV: 'test' },
    now,
    getDb: (req) => req.app.locals.db,
    firebaseWebConfig: {
      apiKey: 'public-firebase-web-key',
      authDomain: 'peso.example.firebaseapp.com',
      projectId: 'peso-test',
      appId: '1:1:web:1',
    },
    isActiveAdmin,
    clientMetadataResolver: async (clientId) => clientId === CLIENT_ID
      ? { client_id: CLIENT_ID, redirect_uris: [REDIRECT_URI] }
      : null,
  });
}

function authorizationRequest(challenge) {
  const params = new URLSearchParams({
    response_type: 'code',
    client_id: CLIENT_ID,
    redirect_uri: REDIRECT_URI,
    state: 'opaque-state-123',
    code_challenge: challenge,
    code_challenge_method: 'S256',
    resource: ORIGIN + JOBKONEK_MCP_RESOURCE_PATH,
    scope: JOBKONEK_MCP_OAUTH_SCOPE,
  });
  return '/api/mcp/oauth/authorize?' + params.toString();
}

test('OAuth discovery publishes the exact MCP audience, issuer and PKCE requirements', async () => {
  const db = fakeDb();
  const service = createService(db);
  const auth = mockResponse();
  const resource = mockResponse();

  await service.authorizationServerMetadata(request(db), auth);
  await service.protectedResourceMetadata(request(db), resource);

  assert.equal(auth.body.issuer, ORIGIN);
  assert.equal(auth.headers['Cache-Control'], 'public, max-age=300');
  assert.equal(auth.body.authorization_endpoint, ORIGIN + '/api/mcp/oauth/authorize');
  assert.equal(auth.body.token_endpoint_auth_methods_supported[0], 'none');
  assert.deepEqual(auth.body.code_challenge_methods_supported, ['S256']);
  assert.equal(auth.body.authorization_response_iss_parameter_supported, true);
  assert.equal(resource.body.resource, ORIGIN + JOBKONEK_MCP_RESOURCE_PATH);
  assert.deepEqual(resource.body.authorization_servers, [ORIGIN]);
  assert.deepEqual(resource.body.scopes_supported, [JOBKONEK_MCP_OAUTH_SCOPE]);
});

test('OAuth authorization requires the ChatGPT client, exact resource and PKCE before showing sign-in', async () => {
  const db = fakeDb();
  const service = createService(db);
  const { challenge } = pkce();
  const badResource = request(db, {
    url: authorizationRequest(challenge).replace(encodeURIComponent(ORIGIN + JOBKONEK_MCP_RESOURCE_PATH), 'https%3A%2F%2Fevil.example'),
  });
  const badResourceResponse = mockResponse();
  await service.authorize(badResource, badResourceResponse);
  assert.equal(badResourceResponse.statusCode, 400);
  assert.equal(db.data.get('jobkonekMcpOAuthPending')?.length || 0, 0);

  const validResponse = mockResponse();
  await service.authorize(request(db, { url: authorizationRequest(challenge) }), validResponse);
  assert.equal(validResponse.statusCode, 200);
  assert.match(validResponse.body, /Connect PESO JobKonek/);
  assert.match(validResponse.body, /Read resume and NSRP files/);
  assert.match(validResponse.body, /id="google-popup"[^>]*>Use a separate Google sign-in window/);
  assert.ok(validResponse.body.includes('document.getElementById("google").addEventListener("click",async()=>{setBusy(true);errorBox.textContent="";try{await signInWithRedirect(auth,googleProvider())'));
  assert.ok(validResponse.body.includes('popupButton.addEventListener("click"'));
  assert.ok(validResponse.body.includes('await signInWithPopup(auth,provider)'));
  assert.match(validResponse.headers['Set-Cookie'], /HttpOnly/);
  assert.match(validResponse.headers['Set-Cookie'], /SameSite=Lax/);
});

test('OAuth code exchange verifies admin, audience and PKCE, then issues scoped rotating tokens', async () => {
  let clock = 1_900_000_000_000;
  const db = fakeDb();
  const service = createService(db, { now: () => clock });
  const { verifier, challenge } = pkce();
  const authorizeResponse = mockResponse();
  await service.authorize(request(db, { url: authorizationRequest(challenge) }), authorizeResponse);
  assert.ok(db.indexes.some((index) => index.collection === 'jobkonekMcpOAuthTokens' &&
    index.keys.refreshExpiresAt === 1 && index.options.expireAfterSeconds === 0));
  assert.equal(db.indexes.some((index) => index.collection === 'jobkonekMcpOAuthTokens' &&
    index.keys.expiresAt === 1 && index.options.expireAfterSeconds === 0), false);
  const pendingCookie = authorizeResponse.headers['Set-Cookie'].split(';')[0];

  const denied = mockResponse();
  await service.authorizeApprove(request(db, { cookie: pendingCookie }), denied, {
    uid: 'peso-user', role: 'job_seeker', emailVerified: true,
  });
  assert.equal(denied.statusCode, 403);
  assert.equal(db.data.get('jobkonekMcpOAuthCodes')?.length || 0, 0);

  const approved = mockResponse();
  await service.authorizeApprove(request(db, { cookie: pendingCookie }), approved, {
    uid: 'peso-admin', role: 'admin', emailVerified: true,
  });
  assert.equal(approved.statusCode, 200);
  const callback = new URL(approved.body.redirectTo);
  assert.equal(callback.searchParams.get('state'), 'opaque-state-123');
  assert.equal(callback.searchParams.get('iss'), ORIGIN);

  const exchange = mockResponse();
  await service.token(request(db, {
    url: '/api/mcp/oauth/token',
    body: {
      grant_type: 'authorization_code',
      client_id: CLIENT_ID,
      code: callback.searchParams.get('code'),
      redirect_uri: REDIRECT_URI,
      code_verifier: verifier,
      resource: ORIGIN + JOBKONEK_MCP_RESOURCE_PATH,
    },
  }), exchange);
  assert.equal(exchange.statusCode, 200);
  assert.equal(exchange.body.token_type, 'Bearer');
  assert.equal(exchange.body.scope, JOBKONEK_MCP_OAUTH_SCOPE);
  const principal = await service.verifyAccessToken(exchange.body.access_token, request(db));
  assert.equal(principal.uid, 'peso-admin');
  assert.deepEqual(principal.scopes, [JOBKONEK_MCP_OAUTH_SCOPE]);
  assert.equal(principal.audience, ORIGIN + JOBKONEK_MCP_RESOURCE_PATH);

  const replay = mockResponse();
  await service.token(request(db, {
    url: '/api/mcp/oauth/token',
    body: {
      grant_type: 'authorization_code',
      client_id: CLIENT_ID,
      code: callback.searchParams.get('code'),
      redirect_uri: REDIRECT_URI,
      code_verifier: verifier,
      resource: ORIGIN + JOBKONEK_MCP_RESOURCE_PATH,
    },
  }), replay);
  assert.equal(replay.statusCode, 400);

  const refresh = mockResponse();
  await service.token(request(db, {
    body: {
      grant_type: 'refresh_token',
      client_id: CLIENT_ID,
      refresh_token: exchange.body.refresh_token,
      resource: ORIGIN + JOBKONEK_MCP_RESOURCE_PATH,
    },
  }), refresh);
  assert.equal(refresh.statusCode, 200);
  assert.notEqual(refresh.body.access_token, exchange.body.access_token);
  assert.notEqual(refresh.body.refresh_token, exchange.body.refresh_token);
  assert.equal(await service.verifyAccessToken(exchange.body.access_token, request(db)), null);
  assert.ok(await service.verifyAccessToken(refresh.body.access_token, request(db)));

  clock += 16 * 60 * 1000;
  assert.equal(await service.verifyAccessToken(refresh.body.access_token, request(db)), null);
  const renewed = mockResponse();
  await service.token(request(db, {
    body: {
      grant_type: 'refresh_token',
      client_id: CLIENT_ID,
      refresh_token: refresh.body.refresh_token,
      resource: ORIGIN + JOBKONEK_MCP_RESOURCE_PATH,
    },
  }), renewed);
  assert.equal(renewed.statusCode, 200);
  assert.ok(await service.verifyAccessToken(renewed.body.access_token, request(db)));
});

test('OAuth refuses a token when the admin role is removed or the request host is not trusted', async () => {
  let active = true;
  const db = fakeDb();
  const service = createService(db, {
    isActiveAdmin: async (uid) => uid === 'peso-admin' && active,
  });
  const { verifier, challenge } = pkce();
  const start = mockResponse();
  await service.authorize(request(db, { url: authorizationRequest(challenge) }), start);
  const approved = mockResponse();
  await service.authorizeApprove(request(db, {
    cookie: start.headers['Set-Cookie'].split(';')[0],
  }), approved, { uid: 'peso-admin', role: 'admin', emailVerified: true });
  const callback = new URL(approved.body.redirectTo);
  const exchange = mockResponse();
  await service.token(request(db, {
    body: {
      grant_type: 'authorization_code',
      client_id: CLIENT_ID,
      code: callback.searchParams.get('code'),
      redirect_uri: REDIRECT_URI,
      code_verifier: verifier,
      resource: ORIGIN + JOBKONEK_MCP_RESOURCE_PATH,
    },
  }), exchange);
  assert.equal(exchange.statusCode, 200);
  active = false;
  assert.equal(await service.verifyAccessToken(exchange.body.access_token, request(db)), null);
  assert.equal(await service.verifyAccessToken(exchange.body.access_token, request(db, {
    host: 'attacker.example',
  })), null);
});

test('OAuth refuses an insecure HTTP issuer in production', async () => {
  const db = fakeDb();
  const service = createJobkonekMcpOAuthService({
    env: { NODE_ENV: 'production', PESO_JOBKONEK_MCP_PUBLIC_ORIGIN: 'http://peso.example' },
    getDb: (req) => req.app.locals.db,
    isActiveAdmin: async () => true,
  });
  const response = mockResponse();
  await service.authorizationServerMetadata(request(db), response);
  assert.equal(response.statusCode, 400);
  assert.equal(response.body.error, 'invalid_mcp_host');
});
