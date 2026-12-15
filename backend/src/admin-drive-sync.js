// Keeps one copy of the DOLE SPRS / NSRP Excel report in a Google Drive
// folder owned by the PESO Gmail account. The backend never holds Google
// credentials: it posts the workbook to a Google Apps Script web app that runs
// as the PESO account (see docs/google-drive-excel-sync.gs). The script keeps
// a single file in its own folder and overwrites its contents on every sync,
// so the Drive link never changes and always shows the latest records.

export const DRIVE_EXCEL_FILENAME = 'PESO-JobKonek-NSRP-Excel.xlsx';
export const DRIVE_FOLDER_NAME = 'PESO JobKonek - NSRP Excel';
const XLSX_MIME = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

export function resolveDriveSyncConfig(env = process.env) {
  const url = String(env.PESO_DRIVE_WEBAPP_URL || '').trim();
  const secret = String(env.PESO_DRIVE_SYNC_SECRET || '').trim();
  if (!url || !secret) return null;
  if (!/^https:\/\/script\.google(?:usercontent)?\.com\//.test(url)) return null;
  return { url, secret };
}

// Requests that change data shown in the Excel report: registrations,
// profile and NSRP form edits, applications, admin status changes and
// account deletions. Read-only helpers that happen to use POST are skipped.
const SYNC_PATHS = [
  /^\/api\/profile(?:\/|$)/,
  /^\/api\/account\//,
  /^\/api\/applications(?:\/|$)/,
  /^\/api\/admin\/applications\/[^/]+\/status$/,
  /^\/api\/admin\/users\//,
];
const SKIP_PATHS = [
  /\/resume-link$/,
  /^\/api\/admin\/users\/document-status$/,
];

export function shouldSyncAfterRequest(method, path, statusCode) {
  if (!['POST', 'PUT', 'PATCH', 'DELETE'].includes(String(method || '').toUpperCase())) return false;
  if (!(statusCode >= 200 && statusCode < 300)) return false;
  const value = String(path || '');
  if (SKIP_PATHS.some((pattern) => pattern.test(value))) return false;
  return SYNC_PATHS.some((pattern) => pattern.test(value));
}

function syncError(code, message) {
  return Object.assign(new Error(message), { code });
}

export function createDriveExcelSync({
  buildWorkbook,
  saveStatus = async () => {},
  fetchImpl = globalThis.fetch,
  env = process.env,
  delayMs = 4000,
  waitUntil = null,
  logger = console,
  now = () => new Date(),
} = {}) {
  let pending = null;
  let dirty = false;

  const enabled = () => resolveDriveSyncConfig(env) !== null;

  async function syncNow() {
    const config = resolveDriveSyncConfig(env);
    if (!config) {
      throw syncError('drive_sync_not_configured',
        'Set PESO_DRIVE_WEBAPP_URL and PESO_DRIVE_SYNC_SECRET to save the Excel to Google Drive.');
    }
    const workbook = await buildWorkbook();
    if (!workbook || workbook.length === 0) throw syncError('drive_workbook_invalid', 'The Excel report is empty.');

    let response;
    try {
      response = await fetchImpl(config.url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          secret: config.secret,
          filename: DRIVE_EXCEL_FILENAME,
          folderName: DRIVE_FOLDER_NAME,
          mimeType: XLSX_MIME,
          data: Buffer.from(workbook).toString('base64'),
        }),
        redirect: 'follow',
        signal: AbortSignal.timeout(90000),
      });
    } catch (error) {
      throw syncError('drive_sync_unreachable', 'Google Drive could not be reached: ' + String(error?.message || error).slice(0, 160));
    }
    const text = await response.text();
    let result = null;
    try { result = JSON.parse(text); } catch { /* handled below */ }
    if (!response.ok || !result || result.ok !== true) {
      const detail = result?.error ? String(result.error) : 'HTTP ' + response.status;
      const failure = { ok: false, lastError: detail.slice(0, 300), lastAttemptAt: now().toISOString() };
      await saveStatus(failure).catch(() => {});
      throw syncError('drive_sync_failed', 'Google Drive rejected the Excel upload: ' + detail.slice(0, 200));
    }
    const status = {
      ok: true,
      fileId: String(result.fileId || ''),
      fileUrl: String(result.fileUrl || ''),
      folderUrl: String(result.folderUrl || ''),
      lastSyncedAt: now().toISOString(),
      lastAttemptAt: now().toISOString(),
      lastError: '',
    };
    await saveStatus(status).catch(() => {});
    return status;
  }

  // Emails the workbook from the PESO Google account through the same Apps
  // Script (MailApp), so no Gmail App Password is needed. The script only
  // sends to its own fixed recipient.
  async function emailWorkbook({ workbook, subject, text, filename }) {
    const config = resolveDriveSyncConfig(env);
    if (!config) {
      throw syncError('drive_sync_not_configured',
        'Set PESO_DRIVE_WEBAPP_URL and PESO_DRIVE_SYNC_SECRET to email the Excel through Google.');
    }
    if (!workbook || workbook.length === 0) throw syncError('drive_workbook_invalid', 'The Excel report is empty.');
    let response;
    try {
      response = await fetchImpl(config.url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          secret: config.secret,
          action: 'email',
          subject,
          text,
          filename,
          mimeType: XLSX_MIME,
          data: Buffer.from(workbook).toString('base64'),
        }),
        redirect: 'follow',
        signal: AbortSignal.timeout(90000),
      });
    } catch (error) {
      throw syncError('drive_email_unreachable', 'Google could not be reached: ' + String(error?.message || error).slice(0, 160));
    }
    const body = await response.text();
    let result = null;
    try { result = JSON.parse(body); } catch { /* handled below */ }
    if (!response.ok || !result || result.ok !== true) {
      const detail = result?.error ? String(result.error) : 'HTTP ' + response.status;
      throw syncError('drive_email_failed', 'Google could not send the email: ' + detail.slice(0, 200));
    }
    return { recipient: String(result.recipient || ''), sentAt: now().toISOString() };
  }

  // Coalesces bursts of changes into one upload a few seconds later.
  function schedule() {
    if (!enabled()) return null;
    dirty = true;
    if (!pending) {
      pending = (async () => {
        await new Promise((resolve) => setTimeout(resolve, delayMs));
        while (dirty) {
          dirty = false;
          try {
            await syncNow();
          } catch (error) {
            logger?.error?.('Drive Excel sync failed: ' + String(error?.code || error?.message || error).slice(0, 120));
          }
        }
      })().finally(() => {
        pending = null;
        if (dirty) schedule();
      });
    }
    if (typeof waitUntil === 'function') {
      try { waitUntil(pending); } catch { /* not on Vercel */ }
    }
    return pending;
  }

  return { enabled, schedule, syncNow, emailWorkbook };
}
