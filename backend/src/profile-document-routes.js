import { ObjectId } from 'mongodb';
import { timingSafeEqual } from 'node:crypto';
import { MAX_ARTIFACT_BYTES, isAllowedMimeType } from './security.js';
import {
  createJobkonekProfileMcpHandler,
} from './jobkonek-profile-mcp.js';
import {
  createOrReuseProfileJob,
  dispatchDueProfileJobs,
  dispatchProfileJobById,
  getProfileJobForUser,
  withWorkerLock,
} from './profile-document-jobs.js';

import {
  ACTIVE_OWNER, PROFILE_CATEGORIES as PROFILE_DOCUMENT_CATEGORIES,
  latestProfileFiles, hasProcessingConsent,
} from './profile-document-scope.js';

const MAX_DOCUMENTS = 8;
const MAX_SUPPLEMENTAL_TEXT = 120_000;

function supportedFile(file) {
  return isAllowedMimeType(file.metadata?.mimeType || file.contentType) &&
    Number.isSafeInteger(file.length) && file.length > 0 && file.length <= MAX_ARTIFACT_BYTES;
}

function send(res, status, payload) {
  if (typeof res.setHeader === 'function') {
    res.setHeader('Cache-Control', 'private, no-store, no-cache, max-age=0, must-revalidate');
    res.setHeader('Pragma', 'no-cache');
  }
  return res.status(status).json({
    ok: status < 400,
    ...payload,
  });
}

function normalizedIds(value) {
  if (!Array.isArray(value)) return [];
  return [...new Set(value.map((item) => String(item || '').trim()).filter(Boolean))];
}

const SUPPLEMENTAL_JOB_FIELD = /\b(skills?|training|education|educational|course|school|college|university|vocational|tesda|experience|employment|occupation|work history|certification|certificate|qualification|professional|position held|job title|computer|software|degree|seminar|graduat)\b/i;
const SUPPLEMENTAL_PRIVATE_FIELD = /\b(first name|last name|middle name|full name|birth|dob|age|gender|sex|civil status|marital|religion|nationality|ethnicity|disability|pwd|email|phone|mobile|contact|address|barangay|postcode|zip code|tin|sss|gsis|philhealth|pag.?ibig|umid|passport|voter|national id|government id|household|father|mother|spouse|license number|licence number|license code|driver.?s? license|bank|account number|password|signature)\b/i;
const SUPPLEMENTAL_PRIVATE_VALUE = /\b\d{8,}\b|[\w.+-]+@[\w.-]+\.[a-z]{2,}|(?:\+?63[\s.-]?)?0?9\d{2}[\s.-]?\d{3}[\s.-]?\d{4}/i;

export function sanitizeSupplementalProfileEvidence(value) {
  if (typeof value !== 'string') return '';
  const output = [];
  const seen = new Set();
  for (const rawLine of value.split(/[\r\n]+/).slice(0, 500)) {
    const line = rawLine.trim().replace(/\s+/g, ' ');
    const colon = line.indexOf(':');
    if (colon <= 0 || colon > 140) continue;
    const label = line.slice(0, colon).trim();
    const content = line.slice(colon + 1).trim();
    if (!label || !content || !SUPPLEMENTAL_JOB_FIELD.test(label) ||
        SUPPLEMENTAL_PRIVATE_FIELD.test(label) || SUPPLEMENTAL_PRIVATE_VALUE.test(content)) continue;
    const safeLine = label.slice(0, 140) + ': ' + content.slice(0, 600);
    const key = safeLine.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      output.push(safeLine);
    }
  }
  return output.join('\n').slice(0, 8500);
}

export function createProfileDocumentRouteHandlers({
  getDb,
  getBucket,
  env = process.env,
  now = () => Date.now(),
  fetchImpl = globalThis.fetch,
  createJob = createOrReuseProfileJob,
  getJob = getProfileJobForUser,
  dispatchJob = dispatchProfileJobById,
  dispatchDueJobs = dispatchDueProfileJobs,
  stopWorkerWhenIdle = null,
  scheduleBackground = (promise) => { void promise.catch(() => {}); },
  createMcpHandler = createJobkonekProfileMcpHandler,
  mcpOAuthService,
  onDraftReady,
} = {}) {
  if (typeof getDb !== 'function' || typeof getBucket !== 'function') {
    throw new TypeError('Database and GridFS providers are required.');
  }
  if (typeof onDraftReady !== 'function') {
    throw new TypeError('A profile-draft completion callback is required.');
  }

  function scheduleJobDispatch(db, uid, jobId) {
    if (!jobId || typeof dispatchJob !== 'function') return;
    // The monitor has an independent lifetime even if this invocation ends.
    if (env.VERCEL_ENV === 'production') {
      const monitor = import('./profile-recovery-queue.js').then(m => m.scheduleRecovery())
        .catch(() => console.warn('[profile-jobs] queue publish failed, daily scan remains enabled'));
      scheduleBackground(monitor);
    }
    const pending = Promise.resolve().then(() => dispatchJob({
      db,
      uid,
      jobId,
      capabilitySecret: env.PESO_JOBKONEK_MCP_JOB_SECRET,
      workerUrl: env.PESO_CHATGPT_WORKER_URL,
      workerServiceSecret: env.PESO_CHATGPT_WORKER_SERVICE_SECRET,
      workerProtectionBypass: env.PESO_CHATGPT_WORKER_VERCEL_BYPASS,
      fetchImpl,
      now,
    }));
    const observed = pending.catch(() => console.warn('[profile-jobs] dispatch deferred to recovery'));
    try { scheduleBackground(observed); } catch { /* The durable job is already queued. */ }
  }

  async function create(req, res, next) {
    try {
      const uid = String(req.user?.uid || '').trim();
      if (!uid) return send(res, 401, { error: 'authentication_required' });

      const body = req.body && typeof req.body === 'object' && !Array.isArray(req.body)
        ? req.body : {};
      let documentIds = normalizedIds(body.artifactIds);
      const supplementalText = sanitizeSupplementalProfileEvidence(body.rawText);
      const persist = body.persist !== false;

      if (documentIds.length > MAX_DOCUMENTS) {
        return send(res, 400, { error: 'too_many_profile_documents' });
      }
      if (!documentIds.length && !supplementalText) {
        return send(res, 400, { error: 'no_resume_or_form_data' });
      }
      if (documentIds.some((id) => !ObjectId.isValid(id))) {
        return send(res, 400, { error: 'invalid_profile_document_id' });
      }

      const db = getDb();
      if (!db) return send(res, 503, { error: 'mongodb_not_ready' });

      if (documentIds.length) {
        const ids = documentIds.map((id) => new ObjectId(id));
        const files = await db.collection('profileArtifacts.files').find({
          _id: { $in: ids },
          'metadata.ownerUid': uid,
          'metadata.category': { $in: PROFILE_DOCUMENT_CATEGORIES },
        }).toArray();

        if (files.length !== documentIds.length) {
          return send(res, 404, { error: 'profile_document_not_found' });
        }
        for (const file of files) {
          const mimeType = String(file.metadata?.mimeType || file.contentType || '').toLowerCase();
          if (!isAllowedMimeType(mimeType)) {
            return send(res, 415, { error: 'unsupported_profile_document_type' });
          }
          if (!Number.isSafeInteger(file.length) || file.length < 1 || file.length > MAX_ARTIFACT_BYTES) {
            return send(res, 413, { error: 'profile_document_size_limit' });
          }
        }
      }

      if (String(env.PESO_JOBKONEK_MCP_JOB_SECRET || '').length < 32) {
        return send(res, 503, { error: 'profile_worker_not_configured' });
      }

      if (persist && documentIds.length) {
        const latest = await latestProfileFiles(db, uid);
        if (!latest.length || documentIds.some(id => !latest.some(file => String(file._id) === id))) {
          return send(res, 409, { error: 'documents_changed' });
        }
        if (!latest.every(supportedFile)) return send(res, 415, { error: 'unsupported_profile_document_type' });
        documentIds = latest.map(file => String(file._id));
      }
      const processingConsentAt = new Date(now());
      if (body.profileProcessingConsent === true && persist) {
        const consent = await db.collection('users').updateOne({ uid, ...ACTIVE_OWNER }, {
          $set: { profileDocumentProcessingConsentAt: processingConsentAt,
            profileDocumentProcessingConsentVersion: '2026-12' },
        });
        if (!consent.matchedCount) return send(res, 403, { error: 'profile_owner_unavailable' });
      } else if (body.profileProcessingConsent !== true && !(await hasProcessingConsent(db, uid))) {
        return send(res, 403, { error: 'processing_consent_required' });
      }
      // Preview consent authorizes only this job, never automatic future processing.
      const job = await createJob({
        db, uid, documentIds, supplementalText, persist, processingConsentAt, retryAuthentication: true,
        capabilitySecret: env.PESO_JOBKONEK_MCP_JOB_SECRET,
        workerProtectionBypass: env.PESO_CHATGPT_WORKER_VERCEL_BYPASS, now,
      });
      scheduleJobDispatch(db, uid, job?.jobId);
      return send(res, 202, { job });
    } catch (error) {
      if (typeof next === 'function') return next(error);
      return send(res, Number(error?.status) || 500, { error: error?.code || 'profile_job_create_failed' });
    }
  }

  async function status(req, res, next) {
    try {
      const uid = String(req.user?.uid || '').trim();
      const jobId = String(req.params?.jobId || '').trim();
      if (!uid) return send(res, 401, { error: 'authentication_required' });
      if (!/^[A-Za-z0-9._-]{1,128}$/.test(jobId)) {
        return send(res, 400, { error: 'invalid_profile_job_id' });
      }
      const job = await getJob({
        db: getDb(),
        uid,
        jobId,
        capabilitySecret: env.PESO_JOBKONEK_MCP_JOB_SECRET,
        workerUrl: env.PESO_CHATGPT_WORKER_URL,
        workerServiceSecret: env.PESO_CHATGPT_WORKER_SERVICE_SECRET,
        workerProtectionBypass: env.PESO_CHATGPT_WORKER_VERCEL_BYPASS,
        fetchImpl,
        now,
      });
      if (!job) return send(res, 404, { error: 'profile_job_not_found' });
      return send(res, 200, { job });
    } catch (error) {
      if (typeof next === 'function') return next(error);
      return send(res, Number(error?.status) || 500, { error: error?.code || 'profile_job_status_failed' });
    }
  }

  async function enqueueForUser({ uid }) {
    const db = getDb();
    if (!uid || !db || !(await hasProcessingConsent(db, uid))) return null;
    const files = await latestProfileFiles(db, uid);
    if (!files.length || !files.every(supportedFile)) return null;
    const job = await createJob({
      db, uid, documentIds: files.map(file => String(file._id)),
      processingConsentAt: new Date(now()), persist: true,
      capabilitySecret: env.PESO_JOBKONEK_MCP_JOB_SECRET, now,
    });
    scheduleJobDispatch(db, uid, job?.jobId);
    return job;
  }

  async function recover() {
    const db = getDb();
    if (!db) throw new Error('mongodb_not_ready');
    const result = await dispatchDueJobs({
      db, capabilitySecret: env.PESO_JOBKONEK_MCP_JOB_SECRET,
      workerUrl: env.PESO_CHATGPT_WORKER_URL,
      workerServiceSecret: env.PESO_CHATGPT_WORKER_SERVICE_SECRET,
      workerProtectionBypass: env.PESO_CHATGPT_WORKER_VERCEL_BYPASS, fetchImpl, now,
    });
    const activeCount = () => db.collection('aiProfileProcessingJobs').countDocuments({
      expiresAt: { $gt: new Date(now()) },
      $or: [{ status: 'processing' }, { status: 'queued', safeErrorCode: { $ne: 'chatgpt_login_required' } }],
    });
    const activeWork = await activeCount();
    const idleStop = !activeWork && stopWorkerWhenIdle
      ? await withWorkerLock(db, now, async () => await activeCount() ? null : stopWorkerWhenIdle())
      : null;
    return { result, activeWork, idleStop };
  }

  async function dispatch(req, res, next) {
    try {
      const configured = String(env.CRON_SECRET || '');
      const bearer = /^Bearer\s+([^\s]+)$/i.exec(String(req.headers?.authorization || ''))?.[1] || '';
      const left = Buffer.from(bearer);
      const right = Buffer.from(configured);
      const authorized = configured.length >= 32 && left.length === right.length && timingSafeEqual(left, right);
      if (!authorized) return send(res, 401, { error: 'unauthorized' });
      const result = await recover();
      if (result.activeWork && env.VERCEL_ENV === 'production') {
        const { scheduleRecovery } = await import('./profile-recovery-queue.js');
        await scheduleRecovery();
      }
      return send(res, 200, result);
    } catch (error) {
      if (typeof next === 'function') return next(error);
      return send(res, 503, { error: 'profile_job_dispatch_failed' });
    }
  }

  async function mcp(req, res, next) {
    try {
      const sharedToken = String(env.JOBKONEK_MCP_SHARED_TOKEN || '');
      const capabilitySecret = String(env.PESO_JOBKONEK_MCP_JOB_SECRET || '');
      if ((sharedToken.length < 32 && typeof mcpOAuthService?.verifyAccessToken !== 'function') ||
          capabilitySecret.length < 32) {
        return send(res, 503, { error: 'profile_mcp_not_configured' });
      }
      const handler = createMcpHandler({
        db: getDb(),
        bucket: getBucket(),
        bucketName: 'profileArtifacts',
        sharedToken,
        capabilitySecret,
        oauthAccessTokenVerifier: mcpOAuthService?.verifyAccessToken,
        oauthChallenge: mcpOAuthService?.challenge,
        onDraftReady,
        now,
      });
      return await handler(req, res);
    } catch (error) {
      if (typeof next === 'function') return next(error);
      return send(res, 500, { error: 'profile_mcp_unavailable' });
    }
  }

  return Object.freeze({ create, status, dispatch, recover, enqueueForUser, mcp });
}

export const PROFILE_DOCUMENT_CATEGORIES_FOR_AI = PROFILE_DOCUMENT_CATEGORIES;
