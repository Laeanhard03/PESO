import { Readable } from 'node:stream';
import { ObjectId } from 'mongodb';
import { createJobkonekProfileMcpHandler } from './jobkonek-profile-mcp.js';

export const SYNTHETIC_PROFILE_JOB_ID = 'jobkonek-preview-synthetic-smoke-v1';
const SYNTHETIC_UID = 'synthetic-peso-preview-user';
const SYNTHETIC_DOCUMENT_ID = '64b000000000000000000001';
const SYNTHETIC_JOB_OBJECT_ID = '64b000000000000000000002';
const SYNTHETIC_FILE_BYTES = Buffer.from('%PDF-1.4\n% SYNTHETIC PESO JOBKONEK PREVIEW FIXTURE\n%%EOF', 'utf8');

export const SYNTHETIC_PAGE_TRANSCRIPTS = Object.freeze({
  1: [
    'Education: Synthetic Senior High School',
    'Training: TESDA Cookery NC II',
    'Skills: Microsoft Excel',
  ].join('\n'),
  2: [
    'Employment History: Synthetic Cashier 2022 to 2024',
    'Skills: Customer service',
  ].join('\n'),
});

function matchesStatus(actual, filter) {
  if (typeof filter === 'string') return actual === filter;
  if (Array.isArray(filter?.$in)) return filter.$in.includes(actual);
  return true;
}

function setPath(target, dottedPath, value) {
  const parts = dottedPath.split('.');
  let cursor = target;
  for (const part of parts.slice(0, -1)) {
    cursor[part] ||= {};
    cursor = cursor[part];
  }
  cursor[parts.at(-1)] = value;
}
function getPath(target, dottedPath) {
  return dottedPath.split('.').reduce((value, part) => value?.[part], target);
}

function syntheticState(now) {
  const documentId = new ObjectId(SYNTHETIC_DOCUMENT_ID);
  const job = {
    _id: new ObjectId(SYNTHETIC_JOB_OBJECT_ID),
    jobId: SYNTHETIC_PROFILE_JOB_ID,
    uid: SYNTHETIC_UID,
    documentIds: [SYNTHETIC_DOCUMENT_ID],
    supplementalText: 'Education: Synthetic Senior High School\nTraining: TESDA Cookery NC II\nSkills: Microsoft Excel',
    persist: false,
    processingConsentAt: new Date(now()),
    status: 'processing',
    expiresAt: new Date(now() + 60 * 60 * 1000),
    pagesReadCount: 0,
    pageManifest: { [SYNTHETIC_DOCUMENT_ID]: { pageCount: 2 } },
    pageEvidence: {},
    pageTranscriptRecorded: {},
  };
  const file = {
    _id: documentId,
    filename: 'synthetic-resume.pdf',
    length: SYNTHETIC_FILE_BYTES.length,
    contentType: 'application/pdf',
    metadata: {
      ownerUid: SYNTHETIC_UID,
      category: 'resume_pdf',
      mimeType: 'application/pdf',
      originalFileName: 'SYNTHETIC-resume-example.pdf',
    },
  };

  const db = {
    collection(name) {
      if (name === 'users') return { findOne: async ({ uid }) => uid === job.uid ? { uid } : null };
      if (name === 'aiProfileProcessingJobs') {
        return {
          async findOne(filter = {}) {
            if (filter.jobId && filter.jobId !== job.jobId) return null;
            if (filter._id && String(filter._id) !== String(job._id)) return null;
            if (filter.uid && filter.uid !== job.uid) return null;
            if (filter.status && !matchesStatus(job.status, filter.status)) return null;
            if (filter.expiresAt?.$gt && job.expiresAt.getTime() <= new Date(filter.expiresAt.$gt).getTime()) return null;
            return job;
          },
          async updateOne(filter = {}, update = {}) {
            if (filter.jobId && filter.jobId !== job.jobId) return { matchedCount: 0 };
            if (filter._id && String(filter._id) !== String(job._id)) return { matchedCount: 0 };
            if (filter.uid && filter.uid !== job.uid) return { matchedCount: 0 };
            if (filter.status && !matchesStatus(job.status, filter.status)) return { matchedCount: 0 };
            if (filter.expiresAt?.$gt && job.expiresAt.getTime() <= new Date(filter.expiresAt.$gt).getTime()) return { matchedCount: 0 };
            if (Array.isArray(filter.$or)) {
              const any = filter.$or.some((condition) => {
                if ('saveUntil' in condition) return !job.saveUntil || (condition.saveUntil?.$lte >= job.saveUntil);
                if (condition.pagesReadCount?.$exists === false) return job.pagesReadCount == null;
                if (Number.isFinite(condition.pagesReadCount?.$lt)) return Number(job.pagesReadCount || 0) < condition.pagesReadCount.$lt;
                return false;
              });
              if (!any) return { matchedCount: 0 };
            }
            for (const [key, condition] of Object.entries(filter)) {
              if (key.startsWith('pageEvidence.') && condition?.$exists === false) {
                const pageKey = key.slice('pageEvidence.'.length);
                if (Object.prototype.hasOwnProperty.call(job.pageEvidence || {}, pageKey)) return { matchedCount: 0 };
              }
            }
            for (const [key, value] of Object.entries(update.$set || {})) setPath(job, key, value);
            for (const [key, amount] of Object.entries(update.$inc || {})) {
              setPath(job, key, Number(getPath(job, key) || 0) + Number(amount || 0));
            }
            for (const [key, value] of Object.entries(update.$addToSet || {})) {
              const current = getPath(job, key);
              const next = Array.isArray(current) ? current : [];
              if (!next.includes(value)) next.push(value);
              setPath(job, key, next);
            }
            return { matchedCount: 1 };
          },
        };
      }
      if (name === 'profileArtifacts.files') {
        return {
          find(filter = {}) {
            const ids = filter._id?.$in?.map(String) || [];
            const categories = filter['metadata.category']?.$in || [];
            const found = ids.includes(String(file._id)) &&
              (!filter['metadata.ownerUid'] || filter['metadata.ownerUid'] === file.metadata.ownerUid) &&
              (!categories.length || categories.includes(file.metadata.category));
            return { toArray: async () => found ? [file] : [] };
          },
          async findOne(filter = {}) {
            const id = String(filter._id?.$in?.[0] || filter._id || '');
            if (id !== String(file._id)) return null;
            if (filter['metadata.ownerUid'] && filter['metadata.ownerUid'] !== file.metadata.ownerUid) return null;
            const categories = filter['metadata.category']?.$in || [];
            if (categories.length && !categories.includes(file.metadata.category)) return null;
            return file;
          },
        };
      }
      throw new Error('synthetic_collection_not_allowed');
    },
  };

  const bucket = {
    openDownloadStream(fileId) {
      if (String(fileId) !== String(file._id)) throw new Error('synthetic_document_not_found');
      return Readable.from([Buffer.from(SYNTHETIC_FILE_BYTES)]);
    },
  };

  return { db, bucket, job, file };
}

export function createSyntheticJobkonekProfileMcpHandler({
  env = process.env,
  now = () => Date.now(),
  oauthAccessTokenVerifier,
  oauthChallenge,
} = {}) {
  if (String(env.VERCEL_ENV || '') !== 'preview' ||
      String(env.JOBKONEK_MCP_SYNTHETIC_MODE || '') !== '1') {
    return null;
  }
  const sharedToken = String(env.JOBKONEK_MCP_SHARED_TOKEN || '');
  const capabilitySecret = String(env.PESO_JOBKONEK_MCP_JOB_SECRET || '');
  if ((sharedToken.length < 32 && typeof oauthAccessTokenVerifier !== 'function') || capabilitySecret.length < 32) return null;

  const state = syntheticState(now);
  return createJobkonekProfileMcpHandler({
    ...state,
    sharedToken,
    capabilitySecret,
    oauthAccessTokenVerifier,
    oauthChallenge,
    onDraftReady: async ({ draft }) => ({
      saved: false,
      conflicts: [],
      jobMatching: { status: 'synthetic_preview_only_not_persisted' },
      syntheticDraftAccepted: Boolean(draft && draft.fieldEvidence?.length),
    }),
    now,
    pdfPageRenderer: async (_bytes, pageNumbers) => {
      const { createCanvas } = await import('@napi-rs/canvas');
      return pageNumbers.map((pageNumber) => {
        const canvas = createCanvas(1240, 1600);
        const context = canvas.getContext('2d');
        context.fillStyle = '#fff';
        context.fillRect(0, 0, 1240, 1600);
        context.fillStyle = '#18324a';
        context.font = 'bold 44px Arial';
        context.fillText('SYNTHETIC JOBKONEK RESUME', 90, 120);
        context.font = '32px Arial';
        const lines = (SYNTHETIC_PAGE_TRANSCRIPTS[pageNumber] || '').split('\n');
        lines.forEach((line, index) => context.fillText(line, 90, 240 + index * 60));
        context.font = '24px Arial';
        context.fillText('Synthetic page ' + pageNumber + ' of 2', 90, 1510);
        const image = canvas.toBuffer('image/jpeg', 88);
        canvas.width = 0;
        canvas.height = 0;
        return { pageNumber, pageCount: 2, image };
      });
    },
  });
}
