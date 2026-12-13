function setNoStoreHeaders(res) {
  const headers = {
    'Cache-Control': 'private, no-store, no-cache, max-age=0, must-revalidate',
    'Pragma': 'no-cache',
    'Expires': '0',
    'X-Robots-Tag': 'noindex, nofollow',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    'X-Frame-Options': 'DENY',
    'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  };
  for (const [key, value] of Object.entries(headers)) res.setHeader?.(key, value);
}

function sendJson(res, status, payload) {
  setNoStoreHeaders(res);
  const body = Buffer.from(JSON.stringify(payload));
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': body.length,
    'cache-control': 'private, no-store, no-cache, max-age=0, must-revalidate',
    pragma: 'no-cache',
    expires: '0',
    'x-robots-tag': 'noindex, nofollow',
    'x-content-type-options': 'nosniff',
    'referrer-policy': 'no-referrer',
    'x-frame-options': 'DENY',
  });
  res.end(body);
}

function sendHtml(res, status, html) {
  setNoStoreHeaders(res);
  const body = Buffer.from(html, 'utf8');
  res.writeHead(status, {
    'content-type': 'text/html; charset=utf-8',
    'content-length': body.length,
    'cache-control': 'private, no-store, no-cache, max-age=0, must-revalidate',
    pragma: 'no-cache',
    expires: '0',
    'x-robots-tag': 'noindex, nofollow',
    'x-content-type-options': 'nosniff',
    'referrer-policy': 'no-referrer',
    'x-frame-options': 'DENY',
    'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  });
  res.end(body);
}

function escapeHtml(value) {
  return String(value ?? '').replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[character]);
}

function methodNotAllowed(res) {
  res.setHeader?.('Allow', 'GET');
  return sendJson(res, 405, { error: 'method_not_allowed' });
}

function isPreview(env) {
  return String(env?.VERCEL_ENV || '') === 'preview';
}

function buildViewerPage(details) {
  const viewerUrl = new URL(String(details.url || ''));
  if (viewerUrl.protocol !== 'https:' || !viewerUrl.hostname.endsWith('.vercel.run') ||
      viewerUrl.pathname !== '/vnc.html') {
    throw new Error('remote_viewer_url_invalid');
  }
  const username = String(details.username || '');
  const password = String(details.password || '');
  if (!username || !password || username.length > 100 || password.length > 200) {
    throw new Error('remote_viewer_credentials_invalid');
  }
  return '<!doctype html>' +
    '<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<meta name="referrer" content="no-referrer"><title>Protected JobKonek Cloud Browser</title>' +
    '<style>body{font:16px system-ui,sans-serif;max-width:760px;margin:3rem auto;padding:0 1.25rem;line-height:1.5;color:#202124}code{background:#f2f3f5;padding:.2rem .35rem;border-radius:.3rem;overflow-wrap:anywhere}.credential{padding:1rem;border:1px solid #c7cbd1;border-radius:.6rem;margin:1rem 0}.note{color:#555}a{display:inline-block;margin-top:1rem}</style></head><body>' +
    '<h1>Protected cloud browser</h1>' +
    '<p>This is a temporary, one-time viewer login for the separate ChatGPT profile. These credentials are shown only on this Vercel-authenticated Preview page and are not saved by the worker.</p>' +
    '<div class="credential"><strong>Viewer username</strong><p><code>' + escapeHtml(username) + '</code></p>' +
    '<strong>Viewer password</strong><p><code>' + escapeHtml(password) + '</code></p></div>' +
    '<p>Open the viewer in a new tab. When its browser authentication prompt appears, enter the username and password above. Then sign in to ChatGPT inside the cloud browser using the account intended for the alternate profile.</p>' +
    '<p><a href="' + escapeHtml(viewerUrl.href) + '" target="_blank" rel="noopener noreferrer">Open protected cloud browser</a></p>' +
    '<p class="note">After sign-in is complete, return here and open <code>/api/operator-remote-login-close</code> to remove the temporary viewer credentials and close remote desktop access. Do not share this page or its credentials.</p>' +
    '</body></html>';
}

export function createOperatorRemoteDesktopHandlers({ manager, env = process.env } = {}) {
  if (!manager || typeof manager.openRemoteDesktopSession !== 'function' ||
      typeof manager.closeRemoteDesktopSession !== 'function') {
    throw new TypeError('A worker manager with remote desktop open and close methods is required.');
  }

  let opening = null;

  async function open(req, res) {
    setNoStoreHeaders(res);
    if (req.method !== 'GET') return methodNotAllowed(res);
    if (!isPreview(env)) return sendJson(res, 404, { error: 'not_found' });

    try {
      if (!opening) opening = Promise.resolve().then(() => manager.openRemoteDesktopSession());
      const details = await opening;
      return sendHtml(res, 200, buildViewerPage(details));
    } catch {
      return sendJson(res, 503, { error: 'remote_desktop_unavailable', retryable: true });
    } finally {
      opening = null;
    }
  }

  async function close(req, res) {
    setNoStoreHeaders(res);
    if (req.method !== 'GET') return methodNotAllowed(res);
    if (!isPreview(env)) return sendJson(res, 404, { error: 'not_found' });

    try {
      const result = await manager.closeRemoteDesktopSession();
      if (result?.closed !== true) throw new Error('remote_desktop_close_unconfirmed');
      return sendJson(res, 200, { ok: true, closed: true });
    } catch {
      return sendJson(res, 503, { error: 'remote_desktop_close_failed', retryable: true });
    }
  }

  return Object.freeze({ open, close });
}
