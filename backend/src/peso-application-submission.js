// "Send Application to PESO": the job seeker sends their own application for
// one job to the PESO mailbox. The server builds and sends the email; the
// admin only monitors it (no approve step, no manual sending).
//
// - From:     "<Full Name> via JobKonek" <PESO_SMTP_FROM or PESO_SMTP_USER>
// - Reply-To: the job seeker's account email (never spoofed as From)
// - To:       PESO_RECIPIENT_EMAIL (server env only)
// - Attachments: the job seeker's own saved Resume PDF and NSRP Form 1 PDF,
//   the same files they see in the app. Never an Excel file.
// - "Sent" only after the mail provider accepted the recipient.
//
// One send per application: the status moves not_sent/failed -> sending ->
// sent/failed with an atomic update, so a double tap or a second device
// cannot send twice.
import { ObjectId } from 'mongodb';

export const SUBMISSION_STATUSES = Object.freeze(['not_sent', 'sending', 'sent', 'failed']);
export const RESUME_CATEGORIES = Object.freeze(['resume_builder', 'resume_upload', 'resume_pdf', 'resume', 'legacy_resume']);
export const NSRP_CATEGORIES = Object.freeze(['nsrp_form', 'nsrp_pdf', 'nsrp', 'peso_form', 'employment_form', 'legacy_nsrp_form']);
// A send that never finished (server restarted mid-send) may be retried after this.
export const STALE_SENDING_MS = 10 * 60 * 1000;
const MAX_PDF_BYTES = 15 * 1024 * 1024;
const MAX_HISTORY = 20;
const EMAIL_PATTERN = /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]{2,}$/;

export class PesoSubmissionError extends Error {
  constructor(code, message, status = 400, extra = {}) {
    super(message);
    this.code = code;
    this.status = status;
    Object.assign(this, extra);
  }
}

/** SMTP settings shared with the admin report, plus the PESO application recipient. */
export function resolvePesoSubmissionConfig(env = process.env) {
  const host = String(env.PESO_SMTP_HOST || 'smtp.gmail.com').trim();
  const port = Number(String(env.PESO_SMTP_PORT || '465').trim());
  const user = String(env.PESO_SMTP_USER || '').trim();
  const pass = String(env.PESO_SMTP_PASS || '');
  const fromAddress = String(env.PESO_SMTP_FROM || user).trim();
  const to = String(env.PESO_RECIPIENT_EMAIL || '').trim();
  if (!user || !pass || !to) {
    throw new PesoSubmissionError('email_not_configured',
      'Sending to PESO is not set up on the server yet. Please try again later.', 503);
  }
  if (!Number.isInteger(port) || port < 1 || port > 65535 ||
      !EMAIL_PATTERN.test(fromAddress) || !EMAIL_PATTERN.test(to)) {
    throw new PesoSubmissionError('email_not_configured',
      'Sending to PESO is not set up correctly on the server. Please try again later.', 503);
  }
  const secureValue = String(env.PESO_SMTP_SECURE || '').trim().toLowerCase();
  const secure = secureValue === 'true' ? true : secureValue === 'false' ? false : port === 465;
  return { host, port, secure, auth: { user, pass }, fromAddress, to };
}

/** A real, complete PDF: header at the start and an end-of-file marker near the end. */
export function isUsablePdf(bytes) {
  if (!bytes || bytes.length < 200 || bytes.length > MAX_PDF_BYTES) return false;
  const buffer = Buffer.from(bytes);
  if (buffer.subarray(0, 5).toString('latin1') !== '%PDF-') return false;
  return buffer.subarray(Math.max(0, buffer.length - 2048)).toString('latin1').includes('%%EOF');
}

function clean(value, max = 200) {
  // No line breaks or control characters: these go into email headers.
  return String(value ?? '').replace(/[\u0000-\u001f\u007f]+/g, ' ').replace(/\s+/g, ' ').trim().slice(0, max);
}

function entryValue(entries, pattern) {
  if (!Array.isArray(entries)) return '';
  const entry = entries.find((item) => item && typeof item === 'object' &&
    pattern.test(String(item.label || '')) && clean(item.value) && !/^n\/?a$/i.test(clean(item.value)));
  return entry ? clean(entry.value) : '';
}

function titleCase(value) {
  // The NSRP form stores names in capitals.
  return value === value.toUpperCase()
    ? value.toLowerCase().replace(/(^|[\s'-])\p{L}/gu, (letter) => letter.toUpperCase())
    : value;
}

/** Name, account email and contact number as the applicant saved them. */
export function applicantDetails(profile = {}, user = {}) {
  const entries = profile?.pesoFormData?.entries;
  const first = entryValue(entries, /^first name$/i);
  const middle = entryValue(entries, /^middle name/i);
  const last = entryValue(entries, /^surname$|^last name$/i);
  const fromForm = [first, middle, last].filter(Boolean).join(' ');
  const fromProfile = clean(profile?.displayName) ||
    clean([profile?.firstName, profile?.lastName].filter(Boolean).join(' '));
  const fullName = titleCase(clean(fromForm || fromProfile || user?.name || '', 120));
  const phone = entryValue(entries, /cellphone|mobile|contact number/i) ||
    clean(profile?.phoneNumber, 40);
  const email = clean(user?.email || profile?.email, 320).toLowerCase();
  return { fullName, email: EMAIL_PATTERN.test(email) ? email : '', phone };
}

/** "Juan Dela Cruz" -> "Juan_Dela_Cruz" for attachment names. */
export function fileNamePart(fullName) {
  const ascii = String(fullName || '').normalize('NFKD').replace(/[̀-ͯ]/g, '');
  return ascii.replace(/[^A-Za-z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 60) || 'Applicant';
}

/** Combine several PDF buffers into one PDF: resume pages first, then the form. */
async function mergePdfAttachments(items) {
  const { PDFDocument } = await import('pdf-lib');
  const merged = await PDFDocument.create();
  for (const item of items) {
    const source = await PDFDocument.load(item.bytes, { ignoreEncryption: true, updateMetadata: false });
    const pages = await merged.copyPages(source, source.getPageIndices());
    for (const page of pages) merged.addPage(page);
  }
  return Buffer.from(await merged.save());
}

function escapeHtml(value) {
  return String(value ?? '').replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[ch]);
}

export function formatManilaDate(date) {
  return new Intl.DateTimeFormat('en-PH', {
    timeZone: 'Asia/Manila', year: 'numeric', month: 'long', day: 'numeric',
    hour: 'numeric', minute: '2-digit',
  }).format(new Date(date));
}

export function jobTitleOf(job = {}, application = {}) {
  return clean(String(job?.title || application?.jobTitle || 'the posted job').split(' — ').pop(), 160) ||
    'the posted job';
}

/** Subject, HTML body and plain-text body. All values are escaped. */
export function buildPesoApplicationEmail({ applicant, jobTitle, employer = '', matchScore = null, date = new Date() }) {
  const name = applicant.fullName || 'JobKonek applicant';
  const match = Number.isFinite(Number(matchScore)) && matchScore !== null
    ? Math.max(1, Math.min(100, Math.round(Number(matchScore)))) + '%' : 'Not available';
  const appliedFor = employer ? jobTitle + ' (' + employer + ')' : jobTitle;
  const rows = [
    ['Name', name],
    ['Email', applicant.email || 'Not provided'],
    ['Contact Number', applicant.phone || 'Not provided'],
    ['Job Applied For', appliedFor],
    ['Match Percentage', match],
    ['Date', formatManilaDate(date)],
  ];
  const subject = clean('Job Application – ' + name + ' – ' + jobTitle, 250);
  const text = [
    'Good day, PESO Montalban,',
    '',
    'I would like to submit my application through JobKonek. My details are below.',
    '',
    ...rows.map(([label, value]) => label + ': ' + value),
    '',
    'My Resume and my completed PESO Form (NSRP Form 1) are attached as PDF files.',
    '',
    'This email contains personal information shared only for this job application. Please handle it as confidential under the Data Privacy Act of 2012 (RA 10173).',
    '',
    'Thank you,',
    name,
    '',
    '—',
    'Sent by the applicant through JobKonek. Reply to this email to reach the applicant directly.',
  ].join('\n');
  const cell = 'padding:10px 12px;border-bottom:1px solid #e5ece8;font-size:14px;line-height:20px;vertical-align:top;';
  const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${escapeHtml(subject)}</title></head>
<body style="margin:0;padding:0;background:#f3f6f4;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f3f6f4;">
<tr><td align="center" style="padding:24px 12px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border:1px solid #dfe7e2;border-radius:10px;font-family:Arial,Helvetica,sans-serif;color:#1f2a24;">
<tr><td style="padding:18px 24px;border-bottom:3px solid #006d37;font-size:13px;font-weight:bold;letter-spacing:.5px;color:#006d37;">JOB APPLICATION · JOBKONEK</td></tr>
<tr><td style="padding:22px 24px 6px 24px;font-size:15px;line-height:22px;">
<p style="margin:0 0 12px 0;">Good day, PESO Montalban,</p>
<p style="margin:0 0 16px 0;">I would like to submit my application through JobKonek. My details are below.</p>
</td></tr>
<tr><td style="padding:0 24px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid #e5ece8;border-radius:8px;border-collapse:separate;">
${rows.map(([label, value]) => `<tr><td style="${cell}width:38%;color:#5b6b62;font-weight:bold;">${escapeHtml(label)}</td><td style="${cell}">${escapeHtml(value)}</td></tr>`).join('\n')}
</table>
</td></tr>
<tr><td style="padding:18px 24px 0 24px;font-size:15px;line-height:22px;">
<p style="margin:0 0 16px 0;">My <strong>Resume</strong> and my completed <strong>PESO Form (NSRP Form 1)</strong> are attached as PDF files.</p>
<p style="margin:0 0 20px 0;">Thank you,<br><strong>${escapeHtml(name)}</strong></p>
</td></tr>
<tr><td style="padding:14px 24px 20px 24px;border-top:1px solid #e5ece8;font-size:12px;line-height:18px;color:#5b6b62;">
This email contains personal information shared only for this job application. Please handle it as confidential under the Data Privacy Act of 2012 (RA 10173).<br>
Sent by the applicant through JobKonek. Reply to this email to reach the applicant directly.
</td></tr>
</table>
</td></tr></table>
</body></html>`;
  return { subject, text, html, matchLabel: match };
}

/** What the job seeker and the admin may see of a submission. */
export function publicSubmission(record = {}, { now = Date.now() } = {}) {
  const saved = record?.pesoSubmission || {};
  let status = SUBMISSION_STATUSES.includes(saved.status) ? saved.status : 'not_sent';
  const attemptedAt = saved.attemptedAt ? new Date(saved.attemptedAt) : null;
  // A send that never finished is shown as failed so it can be retried.
  if (status === 'sending' && attemptedAt && now - attemptedAt.getTime() > STALE_SENDING_MS) status = 'failed';
  const iso = (value) => value ? new Date(value).toISOString() : null;
  return {
    status,
    recipient: status === 'not_sent' ? '' : String(saved.recipient || ''),
    subject: String(saved.subject || ''),
    attemptedAt: iso(saved.attemptedAt),
    sentAt: iso(saved.sentAt),
    messageId: String(saved.messageId || ''),
    matchScore: Number.isFinite(saved.matchScore) ? saved.matchScore : null,
    attempts: Number(saved.attempts) || 0,
    errorCode: status === 'failed' ? String(saved.errorCode || (saved.status === 'sending' ? 'send_interrupted' : '')) : '',
    errorMessage: status === 'failed'
      ? String(saved.errorMessage || (saved.status === 'sending' ? 'The last send did not finish. You can try again.' : ''))
      : '',
    history: (Array.isArray(saved.history) ? saved.history : []).slice(-MAX_HISTORY).map((item) => ({
      status: String(item?.status || ''), at: iso(item?.at), messageId: String(item?.messageId || ''),
      errorCode: String(item?.errorCode || ''),
    })),
  };
}

/** Plain-language reasons a provider refused the message; never raw provider text. */
function deliveryFailure(error) {
  const code = String(error?.code || '');
  const response = Number(error?.responseCode || 0);
  if (code === 'EAUTH' || response === 535 || response === 534) {
    return ['email_auth_failed', 'The JobKonek email account could not sign in. PESO staff have been alerted on the dashboard; please try again later.'];
  }
  if (['ECONNECTION', 'ETIMEDOUT', 'ESOCKET', 'EDNS', 'ECONNREFUSED'].includes(code)) {
    return ['email_connection_failed', 'The email server could not be reached. Check your connection and try again.'];
  }
  if (response >= 550 && response < 560) {
    return ['email_rejected', 'The email server refused the message. Please try again later.'];
  }
  return ['email_send_failed', 'Your application could not be sent. Please try again.'];
}

/**
 * Routes:
 *   GET  /api/applications/:id/peso-submission   readiness + email preview
 *   POST /api/applications/:id/peso-submission   confirm and send (once)
 * Both only ever touch the signed-in job seeker's own application and files.
 */
export function installPesoSubmissionRoutes({
  app, requireAuth, requireMongo, state, usersCollection, applicationsCollection,
  mailer, matchScoreFor, env = process.env, log = () => {}, onSent = null,
}) {
  const filesCollection = () => state.db.collection('profileArtifacts.files');

  async function readBytes(fileId) {
    const chunks = [];
    let total = 0;
    for await (const chunk of state.bucket.openDownloadStream(fileId)) {
      total += chunk.length;
      if (total > MAX_PDF_BYTES) throw new PesoSubmissionError('pdf_too_large', 'File too large.');
      chunks.push(chunk);
    }
    return Buffer.concat(chunks);
  }

  async function ownApplication(req) {
    const id = String(req.params.id || '');
    if (!ObjectId.isValid(id)) throw new PesoSubmissionError('application_not_found', 'Application not found.', 404);
    const record = await applicationsCollection().findOne({ _id: new ObjectId(id), uid: req.user.uid });
    if (!record) throw new PesoSubmissionError('application_not_found', 'Application not found.', 404);
    return record;
  }

  /** The latest saved Resume and NSRP files, checked, with readable problems. */
  async function documents(uid, { withBytes = false } = {}) {
    const files = await filesCollection().find({
      'metadata.ownerUid': uid,
      'metadata.category': { $in: [...RESUME_CATEGORIES, ...NSRP_CATEGORIES] },
    }).sort({ uploadDate: -1 }).toArray();
    const problems = [];
    const found = {};
    for (const [kind, categories, label, target] of [
      ['resume', RESUME_CATEGORIES, 'Resume', 'resume'],
      ['nsrp', NSRP_CATEGORIES, 'PESO Form (NSRP Form 1)', 'nsrp'],
    ]) {
      const file = files.find((item) => categories.includes(String(item.metadata?.category || '')));
      if (!file) {
        problems.push({ kind, target, code: kind + '_missing',
          message: kind === 'resume'
            ? 'You have no saved Resume yet. Finish and save your Resume first.'
            : 'You have no saved PESO Form yet. Finish and save your NSRP Form 1 first.' });
        continue;
      }
      if (String(file.metadata?.mimeType || '').toLowerCase() !== 'application/pdf') {
        problems.push({ kind, target, code: kind + '_not_pdf',
          message: 'Your saved ' + label + ' is a picture, not a PDF. Save it again as a PDF.' });
        continue;
      }
      let bytes = null;
      try { bytes = await readBytes(file._id); } catch (error) { log('[PESO send] read failed', error); }
      if (!isUsablePdf(bytes)) {
        problems.push({ kind, target, code: kind + '_pdf_damaged',
          message: 'Your saved ' + label + ' PDF could not be read. Open it and save it again.' });
        continue;
      }
      found[kind] = { file, bytes: withBytes ? bytes : null, label };
    }
    return { found, problems };
  }

  async function prepare(req, record, { withBytes = false } = {}) {
    const profile = await usersCollection().findOne({ uid: req.user.uid }) || {};
    const applicant = applicantDetails(profile, req.user);
    const { found, problems } = await documents(req.user.uid, { withBytes });
    if (!applicant.fullName) {
      problems.push({ kind: 'nsrp', target: 'nsrp', code: 'name_missing',
        message: 'Your name is missing. Fill in your name on the PESO Form and save it.' });
    }
    if (!applicant.email) {
      problems.push({ kind: 'account', target: 'settings', code: 'email_missing',
        message: 'Your account has no email address for PESO to reply to.' });
    }
    const job = ObjectId.isValid(String(record.jobId || ''))
      ? await state.db.collection('jobPostings').findOne({ _id: new ObjectId(String(record.jobId)) })
      : null;
    const jobTitle = jobTitleOf(job, record);
    let matchScore = null;
    try { matchScore = job ? await matchScoreFor({ profile, job }) : null; } catch (error) {
      log('[PESO send] match score unavailable', error);
    }
    const base = fileNamePart(applicant.fullName);
    const attachments = [
      found.resume && { kind: 'resume', label: 'Resume', fileName: base + '_Resume.pdf',
        artifactId: String(found.resume.file._id), sizeBytes: Number(found.resume.file.length || 0),
        bytes: found.resume.bytes },
      found.nsrp && { kind: 'nsrp', label: 'PESO Form', fileName: base + '_PESO_Form.pdf',
        artifactId: String(found.nsrp.file._id), sizeBytes: Number(found.nsrp.file.length || 0),
        bytes: found.nsrp.bytes },
    ].filter(Boolean);
    return { applicant, jobTitle, employer: clean(record.employer, 160), matchScore, problems, attachments };
  }

  function configured() {
    try { resolvePesoSubmissionConfig(env); return true; } catch { return false; }
  }

  function sendError(res, error) {
    return res.status(error.status || 400).json({ ok: false, error: error.code, message: error.message,
      ...(error.problems ? { problems: error.problems } : {}) });
  }

  app.get('/api/applications/:id/peso-submission', requireAuth, requireMongo, async (req, res, next) => {
    try {
      const record = await ownApplication(req);
      const prepared = await prepare(req, record);
      const email = buildPesoApplicationEmail({ ...prepared, date: new Date() });
      const config = configured() ? resolvePesoSubmissionConfig(env) : null;
      res.set('Cache-Control', 'no-store');
      return res.json({
        ok: true,
        submission: publicSubmission(record),
        ready: prepared.problems.length === 0,
        problems: prepared.problems,
        configured: Boolean(config),
        preview: {
          from: (prepared.applicant.fullName || 'Applicant') + ' via JobKonek' + (config ? ' <' + config.fromAddress + '>' : ''),
          replyTo: prepared.applicant.email,
          to: config ? 'PESO Montalban <' + config.to + '>' : 'PESO Montalban',
          subject: email.subject,
          text: email.text,
          html: email.html,
          matchPercentage: email.matchLabel,
        },
        attachments: prepared.attachments.map(({ bytes: _bytes, ...item }) => item),
      });
    } catch (error) {
      if (error instanceof PesoSubmissionError) return sendError(res, error);
      return next(error);
    }
  });

  app.post('/api/applications/:id/peso-submission', requireAuth, requireMongo, async (req, res, next) => {
    try {
      if (req.body?.confirm !== true) {
        throw new PesoSubmissionError('confirmation_required', 'Review the preview, then confirm to send.');
      }
      const record = await ownApplication(req);
      const current = publicSubmission(record);
      if (current.status === 'sent') {
        throw new PesoSubmissionError('already_sent', 'This application was already sent to PESO.', 409,
          { problems: undefined });
      }
      if (current.status === 'sending') {
        throw new PesoSubmissionError('send_in_progress', 'This application is being sent. Please wait.', 409);
      }
      const prepared = await prepare(req, record, { withBytes: true });
      if (prepared.problems.length) {
        throw new PesoSubmissionError('documents_incomplete',
          'Your Resume or PESO Form is not ready to send yet.', 409, { problems: prepared.problems });
      }
      const config = resolvePesoSubmissionConfig(env);
      const now = new Date();
      const email = buildPesoApplicationEmail({ ...prepared, date: now });

      // Claim the send. Only one request can move the status to "sending".
      const staleBefore = new Date(now.getTime() - STALE_SENDING_MS);
      const claim = await applicationsCollection().updateOne({
        _id: record._id, uid: req.user.uid,
        $or: [
          { 'pesoSubmission.status': { $exists: false } },
          { 'pesoSubmission.status': { $in: ['not_sent', 'failed'] } },
          { 'pesoSubmission.status': 'sending', 'pesoSubmission.attemptedAt': { $lt: staleBefore } },
        ],
      }, {
        $set: {
          'pesoSubmission.status': 'sending',
          'pesoSubmission.attemptedAt': now,
          'pesoSubmission.recipient': config.to,
          'pesoSubmission.subject': email.subject,
          'pesoSubmission.matchScore': Number.isFinite(prepared.matchScore) ? prepared.matchScore : null,
          'pesoSubmission.resumeArtifactId': prepared.attachments[0].artifactId,
          'pesoSubmission.nsrpArtifactId': prepared.attachments[1].artifactId,
          'pesoSubmission.errorCode': '',
          'pesoSubmission.errorMessage': '',
          applicantName: prepared.applicant.fullName,
          updatedAt: now,
        },
        $inc: { 'pesoSubmission.attempts': 1 },
      });
      if (!claim.matchedCount) {
        const latest = publicSubmission(await applicationsCollection().findOne({ _id: record._id }));
        throw new PesoSubmissionError(latest.status === 'sent' ? 'already_sent' : 'send_in_progress',
          latest.status === 'sent' ? 'This application was already sent to PESO.'
            : 'This application is being sent. Please wait.', 409);
      }

      // The email carries one PDF that combines the Resume and the PESO Form.
      // If merging ever fails, fall back to the two separate source PDFs so the
      // application can still be sent.
      let emailAttachments;
      try {
        const merged = await mergePdfAttachments(prepared.attachments);
        emailAttachments = [{
          filename: fileNamePart(prepared.applicant.fullName) + '_Resume_and_PESO_Form.pdf',
          content: merged,
          contentType: 'application/pdf',
        }];
      } catch (error) {
        log('[PESO send] PDF merge failed; sending separate attachments', error);
        emailAttachments = prepared.attachments.map((item) => ({
          filename: item.fileName, content: item.bytes, contentType: 'application/pdf',
        }));
      }

      let outcome;
      try {
        const transport = mailer.createTransport({
          host: config.host, port: config.port, secure: config.secure, auth: config.auth,
        });
        const info = await transport.sendMail({
          from: { name: prepared.applicant.fullName + ' via JobKonek', address: config.fromAddress },
          replyTo: { name: prepared.applicant.fullName, address: prepared.applicant.email },
          to: { name: 'PESO Montalban', address: config.to },
          subject: email.subject,
          text: email.text,
          html: email.html,
          attachments: emailAttachments,
        });
        const accepted = (info?.accepted || []).map((item) => String(item?.address || item).toLowerCase());
        if (!info?.messageId || !accepted.includes(config.to.toLowerCase())) {
          throw Object.assign(new Error('Recipient not accepted'), { code: 'NOT_ACCEPTED', responseCode: 550 });
        }
        outcome = { status: 'sent', messageId: String(info.messageId).slice(0, 300) };
      } catch (error) {
        log('[PESO send] delivery failed', error);
        const [errorCode, errorMessage] = deliveryFailure(error);
        outcome = { status: 'failed', errorCode, errorMessage };
      }

      const finishedAt = new Date();
      await applicationsCollection().updateOne({ _id: record._id, uid: req.user.uid }, {
        $set: {
          'pesoSubmission.status': outcome.status,
          'pesoSubmission.sentAt': outcome.status === 'sent' ? finishedAt : null,
          'pesoSubmission.messageId': outcome.messageId || '',
          'pesoSubmission.errorCode': outcome.errorCode || '',
          'pesoSubmission.errorMessage': outcome.errorMessage || '',
          updatedAt: finishedAt,
        },
        $push: { 'pesoSubmission.history': { $each: [{
          status: outcome.status, at: finishedAt, messageId: outcome.messageId || '',
          errorCode: outcome.errorCode || '',
        }], $slice: -MAX_HISTORY } },
      });
      const saved = publicSubmission(await applicationsCollection().findOne({ _id: record._id }));
      if (outcome.status === 'sent' && typeof onSent === 'function') {
        try { await onSent({ record, applicant: prepared.applicant, jobTitle: prepared.jobTitle }); } catch { /* bell only */ }
      }
      if (outcome.status !== 'sent') {
        return res.status(502).json({ ok: false, error: outcome.errorCode, message: outcome.errorMessage,
          submission: saved });
      }
      return res.json({ ok: true, submission: saved });
    } catch (error) {
      if (error instanceof PesoSubmissionError) return sendError(res, error);
      return next(error);
    }
  });
}
