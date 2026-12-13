/**
 * PESO JobKonek -> Google Drive Excel sync (Google Apps Script).
 *
 * Runs as the PESO Gmail account (pesoprototype@gmail.com). The JobKonek
 * backend posts the DOLE SPRS / NSRP Excel here after every new registration,
 * profile/NSRP update or application, and when an admin presses
 * "Email Excel to PESO". The script keeps ONE Excel file in its own folder and
 * replaces its contents each time, so the Drive link always shows the latest
 * records.
 *
 * Setup (once, while signed in as pesoprototype@gmail.com):
 *  1. Open https://script.google.com -> New project. Paste this whole file.
 *  2. Replace PASTE_THE_SECRET_HERE with the value of PESO_DRIVE_SYNC_SECRET.
 *  3. Select the function "setup" and press Run. Allow the permissions.
 *  4. Deploy -> New deployment -> type "Web app".
 *       Execute as: Me    Who has access: Anyone
 *     Copy the Web app URL (https://script.google.com/macros/s/.../exec)
 *     and put it in PESO_DRIVE_WEBAPP_URL on Vercel.
 */

const SYNC_SECRET = 'PASTE_THE_SECRET_HERE';
const DEFAULT_FOLDER_NAME = 'PESO JobKonek - NSRP Excel';
const XLSX_MIME = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

function setup() {
  const folder = getFolder_(PropertiesService.getScriptProperties(), DEFAULT_FOLDER_NAME);
  // Touch the Drive REST scope once so the permission prompt covers updates.
  UrlFetchApp.fetch('https://www.googleapis.com/drive/v3/about?fields=user', {
    headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() },
  });
  Logger.log('Folder ready: ' + folder.getUrl());
}

function doPost(e) {
  try {
    const body = JSON.parse(e.postData.contents);
    if (!body || body.secret !== SYNC_SECRET || SYNC_SECRET === 'PASTE_THE_SECRET_HERE') {
      return json_({ ok: false, error: 'unauthorized' });
    }
    if (!body.data) return json_({ ok: false, error: 'missing_file' });

    const lock = LockService.getScriptLock();
    lock.waitLock(60000);
    try {
      const props = PropertiesService.getScriptProperties();
      const folder = getFolder_(props, body.folderName || DEFAULT_FOLDER_NAME);
      const bytes = Utilities.base64Decode(body.data);
      const filename = String(body.filename || 'PESO-JobKonek-NSRP-Excel.xlsx');

      let file = null;
      const fileId = props.getProperty('FILE_ID');
      if (fileId) {
        try {
          file = DriveApp.getFileById(fileId);
          if (file.isTrashed()) file = null;
        } catch (err) {
          file = null;
        }
      }

      if (file) {
        // Replace the contents in place: same file, same link.
        const response = UrlFetchApp.fetch(
          'https://www.googleapis.com/upload/drive/v3/files/' + file.getId() + '?uploadType=media',
          {
            method: 'patch',
            contentType: XLSX_MIME,
            payload: bytes,
            headers: { Authorization: 'Bearer ' + ScriptApp.getOAuthToken() },
            muteHttpExceptions: true,
          },
        );
        if (response.getResponseCode() >= 300) {
          throw new Error('Drive update failed: ' + response.getContentText().slice(0, 200));
        }
      } else {
        file = folder.createFile(Utilities.newBlob(bytes, XLSX_MIME, filename));
        props.setProperty('FILE_ID', file.getId());
      }

      return json_({
        ok: true,
        fileId: file.getId(),
        fileUrl: file.getUrl(),
        folderUrl: folder.getUrl(),
        updatedAt: new Date().toISOString(),
      });
    } finally {
      lock.releaseLock();
    }
  } catch (err) {
    return json_({ ok: false, error: String((err && err.message) || err).slice(0, 300) });
  }
}

function getFolder_(props, name) {
  const folderId = props.getProperty('FOLDER_ID');
  if (folderId) {
    try {
      const existing = DriveApp.getFolderById(folderId);
      if (!existing.isTrashed()) return existing;
    } catch (err) {
      // Folder was deleted; create a new one below.
    }
  }
  const folder = DriveApp.createFolder(name);
  props.setProperty('FOLDER_ID', folder.getId());
  return folder;
}

function json_(value) {
  return ContentService.createTextOutput(JSON.stringify(value))
    .setMimeType(ContentService.MimeType.JSON);
}
