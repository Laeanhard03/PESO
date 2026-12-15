import crypto from 'node:crypto';

export const JOBKONEK_MCP_OAUTH_SCOPE = 'profile:process';
export const JOBKONEK_MCP_RESOURCE_PATH = '/api/mcp/jobkonek-profile';

const CHATGPT_CLIENT_ID_PATTERN = /^https:\/\/chatgpt\.com\/oauth\/(?:[A-Za-z0-9_-]+\/)?client\.json$/;
const CHATGPT_REDIRECT_PATTERN = /^https:\/\/chatgpt\.com\/(?:connector_platform_oauth_redirect|connector\/oauth\/[A-Za-z0-9_-]+)$/;
const COLLECTIONS = Object.freeze({
  pending: 'jobkonekMcpOAuthPending',
  codes: 'jobkonekMcpOAuthCodes',
  tokens: 'jobkonekMcpOAuthTokens',
});
const AUTH_CODE_TTL_MS = 5 * 60 * 1000;
const PENDING_TTL_MS = 10 * 60 * 1000;
const ACCESS_TOKEN_TTL_MS = 15 * 60 * 1000;
const REFRESH_TOKEN_TTL_MS = 30 * 24 * 60 * 60 * 1000;
const COOKIE_NAME = 'peso_mcp_oauth_pending';

function digest(value) {
  return crypto.createHash('sha256').update(String(value)).digest('hex');
}

function randomToken() {
  return crypto.randomBytes(32).toString('base64url');
}

function normalizeOrigin(value) {
  try {
    const url = new URL(String(value || ''));
    if (!['https:', 'http:'].includes(url.protocol) ||
        url.username || url.password || url.pathname !== '/' || url.search || url.hash) return '';
    return url.origin;
  } catch {
    return '';
  }
}

function requestHost(req) {
  return String(
    req?.headers?.host ||
    (typeof req?.get === 'function' ? req.get('host') : '') ||
    req?.headers?.['x-forwarded-host'] ||
    '',
  ).split(',')[0].trim().toLowerCase();
}

function requestOrigin(req, env = process.env) {
  const host = requestHost(req);
  if (!host) return '';
  const configured = [
    env.PESO_JOBKONEK_MCP_PUBLIC_ORIGIN,
    env.VERCEL_URL && 'https://' + env.VERCEL_URL,
    env.VERCEL_BRANCH_URL && 'https://' + env.VERCEL_BRANCH_URL,
    env.VERCEL_PROJECT_PRODUCTION_URL && 'https://' + env.VERCEL_PROJECT_PRODUCTION_URL,
    'https://peso-jobkonek.vercel.app',
  ].map(normalizeOrigin).filter((origin) => origin &&
    (env.NODE_ENV !== 'production' || origin.startsWith('https://')));
  const match = configured.find((origin) => new URL(origin).host.toLowerCase() === host);
  if (match) return match;
  if (env.NODE_ENV !== 'production' &&
      (/^(localhost|127\.0\.0\.1)(:\d+)?$/.test(host) || env.NODE_ENV === 'test')) {
    const protocol = String(req?.headers?.['x-forwarded-proto'] || req?.protocol || 'http')
      .split(',')[0].trim().toLowerCase();
    return (protocol === 'https' ? 'https://' : 'http://') + host;
  }
  return '';
}

function sendJson(res, status, value, { cacheControl = 'no-store' } = {}) {
  res.setHeader?.('Cache-Control', cacheControl);
  res.setHeader?.('Pragma', 'no-cache');
  if (typeof res.status === 'function' && typeof res.json === 'function') {
    return res.status(status).json(value);
  }
  res.statusCode = status;
  res.setHeader?.('Content-Type', 'application/json; charset=utf-8');
  return res.end(JSON.stringify(value));
}

function setCookie(res, name, value, { secure, clear = false } = {}) {
  const parts = [
    name + '=' + (clear ? '' : encodeURIComponent(value)),
    'Path=/',
    'HttpOnly',
    'SameSite=Lax',
    secure ? 'Secure' : '',
    clear ? 'Max-Age=0' : 'Max-Age=' + Math.floor(PENDING_TTL_MS / 1000),
  ].filter(Boolean);
  res.setHeader?.('Set-Cookie', parts.join('; '));
}

function readCookie(req, name) {
  const header = String(req?.headers?.cookie || '');
  for (const item of header.split(';')) {
    const separator = item.indexOf('=');
    if (separator < 0 || item.slice(0, separator).trim() !== name) continue;
    try { return decodeURIComponent(item.slice(separator + 1).trim()); } catch { return ''; }
  }
  return '';
}

function parseRequestUrl(req, origin) {
  const raw = String(req?.originalUrl || req?.url || '/');
  try { return new URL(raw, origin); } catch { return new URL('/', origin); }
}

function parseBody(req) {
  return req?.body && typeof req.body === 'object' && !Array.isArray(req.body)
    ? req.body : {};
}

function htmlEscape(value) {
  return String(value).replace(/[&<>"']/g, (character) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character]);
}

function renderAuthorizationPage(firebaseWebConfig, nonce) {
  const safeConfig = JSON.stringify(firebaseWebConfig || {}).replace(/</g, '\\u003c');
  return [
    '<!doctype html><html lang="en"><head><meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width,initial-scale=1">',
    '<meta name="referrer" content="no-referrer"><title>Connect PESO JobKonek</title>',
    '<style>',
    'body{margin:0;background:#f1f6f3;color:#15332a;font:16px system-ui,sans-serif;display:grid;min-height:100vh;place-items:center;padding:24px;box-sizing:border-box}',
    'main{width:min(100%,480px);background:#fff;border:1px solid #d8e6df;border-radius:20px;padding:32px;box-shadow:0 14px 48px #12382b18}',
    'h1{font-size:24px;margin:0 0 8px}p{line-height:1.5;color:#52665e}.scope{background:#f1f8f4;border-radius:12px;padding:16px;margin:20px 0}',
    'button{border:0;border-radius:10px;padding:12px 16px;min-height:46px;font:600 15px system-ui,sans-serif;cursor:pointer;width:100%;margin-top:12px}',
    '.primary{background:#006442;color:white}.secondary{background:#eef4f1;color:#15332a;border:1px solid #cfddd5}',
    'input{width:100%;box-sizing:border-box;padding:12px;border:1px solid #bacbc2;border-radius:9px;font:inherit;margin-top:10px}',
    '.error{color:#9a2e24;min-height:24px}.muted{font-size:13px;color:#708178}',
    '</style></head><body><main><h1>Connect PESO JobKonek</h1>',
    '<p>Sign in with an active PESO administrator account to connect this ChatGPT plugin.</p>',
    '<section class="scope"><strong>The plugin will be able to:</strong><ul>',
    '<li>Read resume and NSRP files attached to an active processing request.</li>',
    '<li>Read the Go Mini-AI input schema for profile matching.</li>',
    '<li>Submit a validated extraction draft to JobKonek for the applicant review flow.</li>',
    '</ul><p class="muted">Each request remains limited to its own active job and attached documents. Original files stay in JobKonek.</p></section>',
    '<button id="google" class="primary" type="button">Continue with Google</button>',
    '<button id="google-redirect" class="secondary" type="button" hidden>Continue with Google using full-page sign-in</button>',
    '<form id="email-form"><label for="email">Administrator email</label><input id="email" type="email" autocomplete="username" required>',
    '<label for="password">Password</label><input id="password" type="password" autocomplete="current-password" required>',
    '<button class="secondary" type="submit">Sign in with email</button></form>',
    '<p id="error" class="error" role="alert"></p><button id="cancel" class="secondary" type="button">Cancel</button>',
    '<p class="muted">Your sign-in is verified by Firebase. ChatGPT receives a scoped access token, not your password.</p>',
    '</main><script id="firebase-config" type="application/json">' + safeConfig + '</script>',
    '<script type="module" nonce="' + htmlEscape(nonce) + '">',
    'import { initializeApp } from "https://www.gstatic.com/firebasejs/11.10.0/firebase-app.js";',
    'import { getAuth, GoogleAuthProvider, signInWithPopup, signInWithRedirect, getRedirectResult, signInWithEmailAndPassword } from "https://www.gstatic.com/firebasejs/11.10.0/firebase-auth.js";',
    'const config=JSON.parse(document.getElementById("firebase-config").textContent);',
    'const auth=getAuth(initializeApp(config));',
    'const errorBox=document.getElementById("error");',
    'const setBusy=(busy)=>{for(const button of document.querySelectorAll("button,input"))button.disabled=busy};',
    'async function finish(user){setBusy(true);errorBox.textContent="Checking administrator access…";try{',
    'const token=await user.getIdToken(true);',
    'const response=await fetch("/api/mcp/oauth/authorize/approve",{method:"POST",credentials:"same-origin",headers:{Authorization:"Bearer "+token,Accept:"application/json"}});',
    'const result=await response.json().catch(()=>({}));if(!response.ok||!result.redirectTo)throw new Error(result.message||"This account cannot authorize the PESO plugin.");',
    'window.location.replace(result.redirectTo);',
    '}catch(error){errorBox.textContent=String(error?.message||"Sign-in failed.").slice(0,180);setBusy(false)}}',
    'const redirectButton=document.getElementById("google-redirect");',
    'function googleProvider(){const provider=new GoogleAuthProvider();provider.addScope("email");provider.setCustomParameters({prompt:"select_account"});return provider}',
    'getRedirectResult(auth).then(result=>{if(result?.user)return finish(result.user)}).catch(error=>{errorBox.textContent=String(error?.message||"Google sign-in failed.").slice(0,180)});',
    'document.getElementById("google").addEventListener("click",async()=>{setBusy(true);errorBox.textContent="";try{',
    'const provider=googleProvider();',
    'const credential=await signInWithPopup(auth,provider);await finish(credential.user);',
    '}catch(error){const code=String(error?.code||"");if(code==="auth/popup-closed-by-user"||code==="auth/popup-blocked"){errorBox.textContent="The Google sign-in popup closed before the account check finished. Continue with full-page sign-in below.";redirectButton.hidden=false;setBusy(false);return}errorBox.textContent=String(error?.message||"Google sign-in failed.").slice(0,180);setBusy(false)}});',
    'redirectButton.addEventListener("click",async()=>{setBusy(true);errorBox.textContent="";try{await signInWithRedirect(auth,googleProvider())}catch(error){errorBox.textContent=String(error?.message||"Google sign-in failed.").slice(0,180);setBusy(false)}});',
    'document.getElementById("email-form").addEventListener("submit",async(event)=>{event.preventDefault();setBusy(true);errorBox.textContent="";try{',
    'const credential=await signInWithEmailAndPassword(auth,document.getElementById("email").value.trim(),document.getElementById("password").value);await finish(credential.user);',
    '}catch(error){errorBox.textContent=String(error?.message||"Sign-in failed.").slice(0,180);setBusy(false)}});',
    'document.getElementById("cancel").addEventListener("click",async()=>{setBusy(true);try{const response=await fetch("/api/mcp/oauth/authorize/deny",{method:"POST",credentials:"same-origin"});const result=await response.json().catch(()=>({}));if(result.redirectTo)window.location.replace(result.redirectTo);else window.close()}catch{window.close()}});',
    '</script></body></html>',
  ].join('');
}

function validVerifier(verifier) {
  return typeof verifier === 'string' && verifier.length >= 43 && verifier.length <= 128 &&
    /^[A-Za-z0-9._~-]+$/.test(verifier);
}

function pkceChallenge(verifier) {
  return crypto.createHash('sha256').update(verifier).digest('base64url');
}

function redirectWith(query, fields) {
  const target = new URL(query.redirectUri);
  for (const [key, value] of Object.entries(fields)) target.searchParams.set(key, value);
  return target.toString();
}

export function createJobkonekMcpOAuthService({
  env = process.env,
  now = () => Date.now(),
  fetchImpl = globalThis.fetch,
  getDb = (req) => req?.app?.locals?.db || req?.db,
  firebaseWebConfig = {},
  isActiveAdmin = async () => false,
  clientMetadataResolver,
} = {}) {
  const indexPromises = new WeakMap();
  let chatGptClientCache = null;
  const ensureIndexes = async (db) => {
    if (!db || typeof db !== 'object') throw new TypeError('MongoDB is required for MCP OAuth.');
    if (indexPromises.has(db)) return indexPromises.get(db);
    const pending = Promise.all([
      [COLLECTIONS.pending, { expiresAt: 1 }],
      [COLLECTIONS.codes, { expiresAt: 1 }],
      [COLLECTIONS.tokens, { refreshExpiresAt: 1 }],
    ].map(([name, index]) => {
      const collection = db.collection(name);
      return typeof collection.createIndex === 'function'
        ? collection.createIndex(index, { expireAfterSeconds: 0 }).catch(() => undefined)
        : Promise.resolve();
    }));
    indexPromises.set(db, pending);
    return pending;
  };
  const originFor = (req) => requestOrigin(req, env);
  const databaseFor = (req) => getDb(req);
  const metadataUrl = (origin) => origin + '/api/mcp/oauth/resource-metadata';
  const resourceUrl = (origin) => origin + JOBKONEK_MCP_RESOURCE_PATH;
  const issuerMetadata = (origin) => ({
    issuer: origin,
    authorization_response_iss_parameter_supported: true,
    authorization_endpoint: origin + '/api/mcp/oauth/authorize',
    token_endpoint: origin + '/api/mcp/oauth/token',
    revocation_endpoint: origin + '/api/mcp/oauth/revoke',
    client_id_metadata_document_supported: true,
    token_endpoint_auth_methods_supported: ['none'],
    code_challenge_methods_supported: ['S256'],
    response_types_supported: ['code'],
    grant_types_supported: ['authorization_code', 'refresh_token'],
    scopes_supported: [JOBKONEK_MCP_OAUTH_SCOPE],
  });
  const resourceMetadata = (origin) => ({
    resource: resourceUrl(origin),
    authorization_servers: [origin],
    scopes_supported: [JOBKONEK_MCP_OAUTH_SCOPE],
  });
  const resolveChatGptClient = async (clientId) => {
    if (!CHATGPT_CLIENT_ID_PATTERN.test(String(clientId || ''))) return null;
    if (typeof clientMetadataResolver === 'function') {
      return clientMetadataResolver(clientId);
    }
    if (chatGptClientCache?.clientId === clientId && chatGptClientCache.expiresAt > now()) {
      return chatGptClientCache.metadata;
    }
    let response;
    try {
      response = await fetchImpl(clientId, {
        method: 'GET',
        headers: { Accept: 'application/json' },
        redirect: 'error',
        signal: AbortSignal.timeout(5000),
      });
      if (!response.ok) return null;
      const metadata = await response.json();
      if (metadata?.client_id !== clientId || !Array.isArray(metadata?.redirect_uris) ||
          !metadata.redirect_uris.some((uri) => CHATGPT_REDIRECT_PATTERN.test(String(uri)))) return null;
      chatGptClientCache = { clientId, metadata, expiresAt: now() + 5 * 60 * 1000 };
      return metadata;
    } catch {
      return null;
    }
  };
  const resolveAdmin = async (uid) => {
    try { return await isActiveAdmin(String(uid || '')); } catch { return false; }
  };

  async function authorizationServerMetadata(req, res) {
    const origin = originFor(req);
    if (!origin) return sendJson(res, 400, { error: 'invalid_mcp_host' });
    return sendJson(res, 200, issuerMetadata(origin), { cacheControl: 'public, max-age=300' });
  }

  async function protectedResourceMetadata(req, res) {
    const origin = originFor(req);
    if (!origin) return sendJson(res, 400, { error: 'invalid_mcp_host' });
    return sendJson(res, 200, resourceMetadata(origin), { cacheControl: 'public, max-age=300' });
  }

  async function authorize(req, res) {
    const origin = originFor(req);
    if (!origin) return sendJson(res, 400, { error: 'invalid_mcp_host' });
    const params = parseRequestUrl(req, origin).searchParams;
    const clientId = String(params.get('client_id') || '');
    const redirectUri = String(params.get('redirect_uri') || '');
    const state = String(params.get('state') || '');
    const client = await resolveChatGptClient(clientId);
    const redirectAllowed = Boolean(client && client.redirect_uris?.includes(redirectUri) &&
      CHATGPT_REDIRECT_PATTERN.test(redirectUri));
    if (!redirectAllowed) return sendJson(res, 400, { error: 'invalid_client_or_redirect_uri' });

    const query = {
      clientId,
      redirectUri,
      state,
      codeChallenge: String(params.get('code_challenge') || ''),
      resource: String(params.get('resource') || ''),
      scope: String(params.get('scope') || JOBKONEK_MCP_OAUTH_SCOPE),
      issuer: origin,
    };
    const challengeMethod = String(params.get('code_challenge_method') || '');
    if (params.get('response_type') !== 'code' || !state || state.length > 1024 ||
        !/^[A-Za-z0-9_-]{43,128}$/.test(query.codeChallenge) ||
        challengeMethod !== 'S256' || query.resource !== resourceUrl(origin) ||
        query.scope.split(/\s+/).filter(Boolean).join(' ') !== JOBKONEK_MCP_OAUTH_SCOPE) {
      return sendJson(res, 400, { error: 'invalid_authorization_request' });
    }

    const db = databaseFor(req);
    if (!db) return sendJson(res, 503, { error: 'mongodb_not_ready' });
    await ensureIndexes(db);
    const pendingId = randomToken();
    const current = new Date(now());
    await db.collection(COLLECTIONS.pending).insertOne({
      _id: digest(pendingId),
      ...query,
      createdAt: current,
      expiresAt: new Date(current.getTime() + PENDING_TTL_MS),
    });
    const nonce = randomToken();
    const secure = origin.startsWith('https://');
    setCookie(res, COOKIE_NAME, pendingId, { secure });
    res.setHeader?.('Content-Type', 'text/html; charset=utf-8');
    res.setHeader?.('Content-Security-Policy',
      "default-src 'none'; script-src 'nonce-" + nonce + "' https://www.gstatic.com https://apis.google.com; style-src 'unsafe-inline'; connect-src 'self' https://identitytoolkit.googleapis.com https://securetoken.googleapis.com https://www.googleapis.com https://www.gstatic.com; frame-src https://*.firebaseapp.com https://accounts.google.com https://*.google.com; base-uri 'none'; form-action 'self'; frame-ancestors 'none'; object-src 'none'");
    res.setHeader?.('X-Content-Type-Options', 'nosniff');
    res.setHeader?.('Referrer-Policy', 'no-referrer');
    res.setHeader?.('Cache-Control', 'no-store');
    const page = renderAuthorizationPage(firebaseWebConfig, nonce);
    if (typeof res.status === 'function' && typeof res.send === 'function') return res.status(200).send(page);
    res.statusCode = 200;
    return res.end(page);
  }

  async function authorizeApprove(req, res, user = req?.user) {
    const origin = originFor(req);
    if (!origin) return sendJson(res, 400, { error: 'invalid_mcp_host' });
    const pendingId = readCookie(req, COOKIE_NAME);
    const uid = String(user?.uid || '').trim();
    if (!pendingId || !uid || user?.role !== 'admin' || user?.emailVerified !== true ||
        !(await resolveAdmin(uid))) {
      setCookie(res, COOKIE_NAME, '', { secure: origin.startsWith('https://'), clear: true });
      return sendJson(res, 403, { error: 'mcp_admin_authorization_required' });
    }
    const db = databaseFor(req);
    if (!db) return sendJson(res, 503, { error: 'mongodb_not_ready' });
    await ensureIndexes(db);
    const pendingCollection = db.collection(COLLECTIONS.pending);
    const pending = await pendingCollection.findOne({
      _id: digest(pendingId),
      issuer: origin,
      expiresAt: { $gt: new Date(now()) },
    });
    if (!pending) {
      setCookie(res, COOKIE_NAME, '', { secure: origin.startsWith('https://'), clear: true });
      return sendJson(res, 400, { error: 'mcp_oauth_request_expired' });
    }
    const code = randomToken();
    const current = new Date(now());
    await db.collection(COLLECTIONS.codes).insertOne({
      codeHash: digest(code),
      clientId: pending.clientId,
      redirectUri: pending.redirectUri,
      codeChallenge: pending.codeChallenge,
      resource: pending.resource,
      scope: pending.scope,
      uid,
      createdAt: current,
      expiresAt: new Date(current.getTime() + AUTH_CODE_TTL_MS),
    });
    await pendingCollection.deleteOne({ _id: pending._id });
    setCookie(res, COOKIE_NAME, '', { secure: origin.startsWith('https://'), clear: true });
    const redirectTo = redirectWith(pending, {
      code,
      state: pending.state,
      iss: pending.issuer,
    });
    return sendJson(res, 200, { redirectTo });
  }

  async function authorizeDeny(req, res) {
    const origin = originFor(req);
    if (!origin) return sendJson(res, 400, { error: 'invalid_mcp_host' });
    const pendingId = readCookie(req, COOKIE_NAME);
    const db = databaseFor(req);
    if (!pendingId || !db) return sendJson(res, 400, { error: 'mcp_oauth_request_expired' });
    const collection = db.collection(COLLECTIONS.pending);
    const pending = await collection.findOne({
      _id: digest(pendingId),
      issuer: origin,
      expiresAt: { $gt: new Date(now()) },
    });
    if (!pending) return sendJson(res, 400, { error: 'mcp_oauth_request_expired' });
    await collection.deleteOne({ _id: pending._id });
    setCookie(res, COOKIE_NAME, '', { secure: origin.startsWith('https://'), clear: true });
    const redirectTo = redirectWith(pending, {
      error: 'access_denied',
      error_description: 'The PESO JobKonek connection was not authorized.',
      state: pending.state,
      iss: pending.issuer,
    });
    return sendJson(res, 200, { redirectTo });
  }

  async function issueTokens(db, grant) {
    const accessToken = randomToken();
    const refreshToken = randomToken();
    const current = new Date(now());
    const accessExpiresAt = new Date(current.getTime() + ACCESS_TOKEN_TTL_MS);
    const refreshExpiresAt = new Date(current.getTime() + REFRESH_TOKEN_TTL_MS);
    await db.collection(COLLECTIONS.tokens).insertOne({
      accessTokenHash: digest(accessToken),
      refreshTokenHash: digest(refreshToken),
      clientId: grant.clientId,
      resource: grant.resource,
      scope: grant.scope,
      uid: grant.uid,
      createdAt: current,
      expiresAt: accessExpiresAt,
      refreshExpiresAt,
    });
    return {
      access_token: accessToken,
      token_type: 'Bearer',
      expires_in: Math.floor(ACCESS_TOKEN_TTL_MS / 1000),
      refresh_token: refreshToken,
      scope: grant.scope,
    };
  }

  async function token(req, res) {
    const origin = originFor(req);
    if (!origin) return sendJson(res, 400, { error: 'invalid_mcp_host' });
    const body = parseBody(req);
    const db = databaseFor(req);
    if (!db) return sendJson(res, 503, { error: 'mongodb_not_ready' });
    await ensureIndexes(db);
    const clientId = String(body.client_id || '');
    if (!CHATGPT_CLIENT_ID_PATTERN.test(clientId)) {
      return sendJson(res, 400, { error: 'invalid_client' });
    }
    const resource = resourceUrl(origin);
    if (body.resource !== resource) return sendJson(res, 400, { error: 'invalid_target' });

    if (body.grant_type === 'authorization_code') {
      const verifier = String(body.code_verifier || '');
      if (!validVerifier(verifier)) return sendJson(res, 400, { error: 'invalid_grant' });
      const codes = db.collection(COLLECTIONS.codes);
      const code = await codes.findOne({
        codeHash: digest(String(body.code || '')),
        clientId,
        redirectUri: String(body.redirect_uri || ''),
        resource,
        expiresAt: { $gt: new Date(now()) },
        usedAt: { $exists: false },
      });
      if (!code || pkceChallenge(verifier) !== code.codeChallenge ||
          String(body.redirect_uri || '') !== code.redirectUri ||
          !(await resolveAdmin(code.uid))) {
        return sendJson(res, 400, { error: 'invalid_grant' });
      }
      const consumed = await codes.updateOne({
        _id: code._id,
        usedAt: { $exists: false },
        expiresAt: { $gt: new Date(now()) },
      }, { $set: { usedAt: new Date(now()) } });
      if (!consumed.matchedCount) return sendJson(res, 400, { error: 'invalid_grant' });
      return sendJson(res, 200, await issueTokens(db, code));
    }

    if (body.grant_type === 'refresh_token') {
      const refreshHash = digest(String(body.refresh_token || ''));
      const tokens = db.collection(COLLECTIONS.tokens);
      const currentToken = await tokens.findOne({
        refreshTokenHash: refreshHash,
        clientId,
        resource,
        refreshExpiresAt: { $gt: new Date(now()) },
        revokedAt: { $exists: false },
      });
      if (!currentToken || !(await resolveAdmin(currentToken.uid))) {
        return sendJson(res, 400, { error: 'invalid_grant' });
      }
      const newAccessToken = randomToken();
      const newRefreshToken = randomToken();
      const current = new Date(now());
      const accessExpiresAt = new Date(current.getTime() + ACCESS_TOKEN_TTL_MS);
      const refreshExpiresAt = new Date(current.getTime() + REFRESH_TOKEN_TTL_MS);
      const rotated = await tokens.updateOne({
        _id: currentToken._id,
        refreshTokenHash: refreshHash,
        revokedAt: { $exists: false },
        refreshExpiresAt: { $gt: current },
      }, {
        $set: {
          accessTokenHash: digest(newAccessToken),
          refreshTokenHash: digest(newRefreshToken),
          expiresAt: accessExpiresAt,
          refreshExpiresAt,
          refreshedAt: current,
        },
      });
      if (!rotated.matchedCount) return sendJson(res, 400, { error: 'invalid_grant' });
      return sendJson(res, 200, {
        access_token: newAccessToken,
        token_type: 'Bearer',
        expires_in: Math.floor(ACCESS_TOKEN_TTL_MS / 1000),
        refresh_token: newRefreshToken,
        scope: currentToken.scope,
      });
    }
    return sendJson(res, 400, { error: 'unsupported_grant_type' });
  }

  async function revoke(req, res) {
    const body = parseBody(req);
    const tokenHash = digest(String(body.token || ''));
    const db = databaseFor(req);
    if (!db || !String(body.token || '')) return sendJson(res, 200, {});
    await db.collection(COLLECTIONS.tokens).updateMany({
      $or: [{ accessTokenHash: tokenHash }, { refreshTokenHash: tokenHash }],
      revokedAt: { $exists: false },
    }, { $set: { revokedAt: new Date(now()) } });
    return sendJson(res, 200, {});
  }

  async function verifyAccessToken(accessToken, req) {
    const origin = originFor(req);
    const db = databaseFor(req);
    if (!origin || !db || !accessToken || accessToken.length > 2048) return null;
    await ensureIndexes(db);
    const tokenRecord = await db.collection(COLLECTIONS.tokens).findOne({
      accessTokenHash: digest(accessToken),
      resource: resourceUrl(origin),
      scope: JOBKONEK_MCP_OAUTH_SCOPE,
      expiresAt: { $gt: new Date(now()) },
      revokedAt: { $exists: false },
    });
    if (!tokenRecord || !(await resolveAdmin(tokenRecord.uid))) return null;
    return {
      uid: tokenRecord.uid,
      role: 'admin',
      scopes: [JOBKONEK_MCP_OAUTH_SCOPE],
      clientId: tokenRecord.clientId,
      audience: tokenRecord.resource,
    };
  }

  function challenge(req, error = 'invalid_token', errorDescription = 'Connect with an active PESO administrator account.') {
    const origin = originFor(req);
    const metadata = origin ? metadataUrl(origin) : '';
    return 'Bearer ' +
      (metadata ? 'resource_metadata="' + metadata + '", ' : '') +
      'scope="' + JOBKONEK_MCP_OAUTH_SCOPE + '", ' +
      'error="' + error + '", error_description="' + errorDescription.replace(/["\\]/g, '') + '"';
  }

  return Object.freeze({
    authorizationServerMetadata,
    protectedResourceMetadata,
    authorize,
    authorizeApprove,
    authorizeDeny,
    token,
    revoke,
    verifyAccessToken,
    challenge,
    getRequestOrigin: originFor,
  });
}
