import { createHash } from 'node:crypto';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { ObjectId } from 'mongodb';
import { createJobPostingRecord } from './job_postings.js';
import { extractPosterImageTexts } from './facebook-poster-ocr.js';

const HOSTS = new Set(['facebook.com','www.facebook.com','m.facebook.com','web.facebook.com','mbasic.facebook.com','fb.watch']);
const STATUSES = new Set(['awaiting_review','published','rejected']);
const TEXT_LIMIT = 30000;
const GRAPH_VERSION_DEFAULT = 'v27.0';
const MAX_POSTER_BYTES = 5 * 1024 * 1024;
const MAX_POSTER_TEXT = 35000;
const POSTER_MIME_TYPES = new Set(['image/jpeg','image/png','image/webp']);

export class FacebookJobIngestionError extends Error {
  constructor(code, message, status = 400) {
    super(message || code);
    this.name = 'FacebookJobIngestionError';
    this.code = code;
    this.status = status;
  }
}
const clean = (value, max = 1000) => typeof value === 'string' ? value.trim().slice(0, max) : '';
const duplicate = (error) => error?.code === 11000 || error?.codeName === 'DuplicateKey';

export function normalizeFacebookPermalink(value) {
  let url;
  try { url = new URL(String(value || '').trim()); }
  catch { throw new FacebookJobIngestionError('invalid_facebook_permalink','Enter a valid Facebook post permalink.'); }
  if (url.protocol !== 'https:' || !HOSTS.has(url.hostname.toLowerCase()) ||
      url.username || url.password || url.port || url.pathname === '/') {
    throw new FacebookJobIngestionError('invalid_facebook_permalink','Use a public HTTPS Facebook post, photo, video, or share permalink.');
  }
  url.hash = '';
  for (const key of ['fbclid','__tn__','mibextid','ref','refsrc']) url.searchParams.delete(key);
  url.searchParams.sort();
  return url.toString();
}
function fingerprintFor(pageId, postId, permalink) {
  const identity = pageId && postId ? 'facebook:' + pageId + ':' + postId
    : 'facebook-url:' + normalizeFacebookPermalink(permalink);
  return createHash('sha256').update(identity).digest('hex');
}
function parseDate(value) {
  if (!value) return null;
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) throw new FacebookJobIngestionError('invalid_posted_at','The Facebook post date is invalid.');
  return date;
}
function graphSettings(env) {
  const pageId = clean(env.FACEBOOK_PAGE_ID,128);
  const token = clean(env.FACEBOOK_PAGE_ACCESS_TOKEN,4096);
  const version = clean(env.FACEBOOK_GRAPH_API_VERSION,20) || GRAPH_VERSION_DEFAULT;
  if (!/^v\d+\.\d+$/.test(version)) throw new FacebookJobIngestionError('invalid_graph_api_version','FACEBOOK_GRAPH_API_VERSION must look like v27.0.',503);
  return { configured: Boolean(pageId && token), pageId, pageName: clean(env.FACEBOOK_PAGE_NAME,180), token, version };
}
function publicRecord(row) {
  if (!row) return null;
  return {
    id: String(row._id || ''), source: 'facebook',
    pageId: clean(row.pageId,128) || null, pageName: clean(row.pageName,180),
    postId: clean(row.postId,180) || null, permalink: clean(row.permalink,2048),
    postedAt: row.postedAt instanceof Date ? row.postedAt.toISOString() : row.postedAt || null,
    sourceText: clean(row.sourceText,TEXT_LIMIT),
    status: STATUSES.has(row.status) ? row.status : 'awaiting_review',
    intakeMethod: row.intakeMethod === 'meta_page_feed' ? 'meta_page_feed' : 'manual',
    createdAt: row.createdAt instanceof Date ? row.createdAt.toISOString() : row.createdAt || null,
    reviewedAt: row.reviewedAt instanceof Date ? row.reviewedAt.toISOString() : row.reviewedAt || null,
    rejectionReason: clean(row.rejectionReason,500) || null,
    publishedJobId: row.publishedJobId ? String(row.publishedJobId) : null,
    posterImage: row.posterImage ? {
      id: clean(row.posterImage.id,64),
      fileName: clean(row.posterImage.fileName,120),
      mimeType: clean(row.posterImage.mimeType,40),
      sizeBytes: Number(row.posterImage.sizeBytes) || 0,
      uploadedAt: row.posterImage.uploadedAt instanceof Date ? row.posterImage.uploadedAt.toISOString() : row.posterImage.uploadedAt || null,
      ocrStatus: clean(row.posterImage.ocrStatus,40) || 'pending',
      ocrText: clean(row.posterImage.ocrText,MAX_POSTER_TEXT),
      ocrConfidence: row.posterImage.ocrConfidence != null && Number.isFinite(Number(row.posterImage.ocrConfidence)) ? Number(row.posterImage.ocrConfidence) : null,
      ocrAt: row.posterImage.ocrAt instanceof Date ? row.posterImage.ocrAt.toISOString() : row.posterImage.ocrAt || null,
    } : null,
  };
}

export function createFacebookJobIngestion({ getDb, getBucket, extractImageTexts = extractPosterImageTexts, env = process.env, fetchImpl = globalThis.fetch, now = () => new Date(), createJob = createJobPostingRecord } = {}) {
  if (typeof getDb !== 'function') throw new TypeError('A MongoDB getter is required.');
  if (typeof fetchImpl !== 'function') throw new TypeError('A fetch implementation is required.');
  if (typeof getBucket !== 'function') throw new TypeError('A GridFS bucket getter is required.');
  if (typeof extractImageTexts !== 'function') throw new TypeError('An image OCR function is required.');
  let indexesReady = null;
  let syncInFlight = null;
  const dbOrThrow = () => {
    const db = getDb();
    if (!db) throw new FacebookJobIngestionError('mongodb_not_ready','MongoDB is not connected.',503);
    return db;
  };
  async function ensureIndexes(db) {
    if (!indexesReady) {
      indexesReady = Promise.all([
        db.collection('facebookJobPosts').createIndex({sourceFingerprint:1},{unique:true,name:'uniq_facebook_job_source_fingerprint'}),
        db.collection('jobPostings').createIndex({sourceFacebookFingerprint:1},{unique:true,name:'uniq_job_facebook_source_fingerprint',partialFilterExpression:{sourceFacebookFingerprint:{$type:'string'}}}),
      ]).catch((error) => { indexesReady = null; throw error; });
    }
    await indexesReady;
  }
  async function ingest(input, method) {
    const db = dbOrThrow();
    await ensureIndexes(db);
    const pageId = clean(input.pageId,128);
    const pageName = clean(input.pageName,180);
    const postId = clean(input.postId,180);
    const permalink = normalizeFacebookPermalink(input.permalink);
    const sourceText = clean(input.sourceText,TEXT_LIMIT);
    if (!pageName) throw new FacebookJobIngestionError('page_name_required','Enter the Facebook Page name.');
    if (sourceText.length < 10) throw new FacebookJobIngestionError('post_text_required','Paste the Facebook post text so the reviewer can verify the vacancy details.');
    const postedAt = parseDate(input.postedAt);
    const sourceFingerprint = fingerprintFor(pageId,postId,permalink);
    const collection = db.collection('facebookJobPosts');
    const existing = await collection.findOne({sourceFingerprint});
    if (existing) return {record:publicRecord(existing),existing:true};
    const createdAt = now();
    const record = {
      source:'facebook',sourceFingerprint,pageId:pageId || null,pageName,postId:postId || null,
      permalink,postedAt,sourceText,status:'awaiting_review',intakeMethod:method,createdAt,
      createdBy:method === 'manual' ? clean(input.actorUid,128) : 'meta_page_feed',updatedAt:createdAt,
    };
    try {
      const result = await collection.insertOne(record);
      return {record:publicRecord({...record,_id:result.insertedId}),existing:false};
    } catch (error) {
      if (!duplicate(error)) throw error;
      const winner = await collection.findOne({sourceFingerprint});
      if (!winner) throw error;
      return {record:publicRecord(winner),existing:true};
    }
  }
  function getStatus() {
    const settings = graphSettings(env);
    return {ok:true,manualSubmissionAvailable:true,metaPageSyncConfigured:settings.configured,
      pageId:settings.pageId || null,pageName:settings.pageName || null,graphApiVersion:settings.version,
      accessTokenStoredServerSide:settings.configured,autoSyncEnabled:false};
  }
  async function listPosts({status = 'all',limit = 200} = {}) {
    const db = dbOrThrow();
    await ensureIndexes(db);
    const selected = clean(status,40) || 'all';
    if (selected !== 'all' && !STATUSES.has(selected)) throw new FacebookJobIngestionError('invalid_queue_status','Choose a valid Facebook intake status.');
    const bounded = Math.max(1,Math.min(200,Number.isInteger(Number(limit)) ? Number(limit) : 200));
    const rows = await db.collection('facebookJobPosts').find(selected === 'all' ? {} : {status:selected})
      .sort({createdAt:-1}).limit(bounded).toArray();
    return rows.map(publicRecord);
  }
  async function submitManual(input,actorUid) { return ingest({...input,actorUid},'manual'); }

  async function syncPageFeed() {
    if (syncInFlight) return syncInFlight;
    syncInFlight = (async () => {
      const settings = graphSettings(env);
      if (!settings.configured) {
        throw new FacebookJobIngestionError('facebook_api_not_configured',
          'Manual Facebook post submission is available. Configure an authorized Page ID and Page access token on the server to enable Page sync.',409);
      }
      const db = dbOrThrow();
      await ensureIndexes(db);
      const stateCollection = db.collection('facebookJobIngestionState');
      const prior = await stateCollection.findOne({_id:'official_page_feed'});
      let after = clean(prior?.nextAfter,1000) || null;
      const baseUrl = new URL('https://graph.facebook.com/' + settings.version + '/' + encodeURIComponent(settings.pageId) + '/feed');
      baseUrl.searchParams.set('fields','id,message,story,created_time,permalink_url,is_published');
      baseUrl.searchParams.set('limit','100');
      if (!after && prior?.lastSyncedAt) {
        const since = new Date(prior.lastSyncedAt).getTime() - 5 * 60 * 1000;
        if (Number.isFinite(since) && since > 0) baseUrl.searchParams.set('since',String(Math.floor(since/1000)));
      }
      let added=0,duplicates=0,scanned=0,pages=0,hasMore=false;
      try {
        while (pages < 3) {
          const requestUrl = new URL(baseUrl);
          if (after) requestUrl.searchParams.set('after',after);
          const response = await fetchImpl(requestUrl,{
            method:'GET',
            headers:{Authorization:'Bearer '+settings.token,Accept:'application/json'},
            signal:AbortSignal.timeout(20000),
          });
          let payload;
          try { payload = await response.json(); } catch { payload = null; }
          if (!response.ok || !payload || payload.error) {
            throw new FacebookJobIngestionError('facebook_graph_api_error',
              'Meta could not return Page posts. Check the Page permissions, token, Page assignment, and Graph API access.',502);
          }
          const posts = Array.isArray(payload.data) ? payload.data : [];
          pages += 1;
          scanned += posts.length;
          for (const post of posts) {
            if (post?.is_published === false) continue;
            const sourceText = [post?.message,post?.story].map((part)=>clean(part,TEXT_LIMIT)).filter(Boolean).join('\n\n');
            if (!sourceText || !post?.permalink_url) continue;
            const result = await ingest({
              pageId:settings.pageId,pageName:settings.pageName || settings.pageId,postId:post.id,
              permalink:post.permalink_url,postedAt:post.created_time,sourceText,
            },'meta_page_feed');
            if (result.existing) duplicates += 1; else added += 1;
          }
          const nextAfter = clean(payload?.paging?.cursors?.after,1000);
          hasMore = Boolean(nextAfter && posts.length >= 100);
          after = hasMore ? nextAfter : null;
          if (!hasMore) break;
        }
      } catch (error) {
        if (error instanceof FacebookJobIngestionError) throw error;
        if (error?.name === 'TimeoutError' || error?.name === 'AbortError') {
          throw new FacebookJobIngestionError('facebook_graph_timeout','Meta Page sync timed out. Try again later.',504);
        }
        throw new FacebookJobIngestionError('facebook_graph_unavailable','Meta Page sync is temporarily unavailable. Try again later.',502);
      }
      const syncedAt = now();
      await stateCollection.updateOne({_id:'official_page_feed'},{$set:{
        pageId:settings.pageId,lastSyncedAt:syncedAt,nextAfter:after,updatedAt:syncedAt,
        lastResult:{pages,scanned,added,duplicates,hasMore},
      }},{upsert:true});
      return {ok:true,pages,scanned,added,duplicates,hasMore,nextBatchAvailable:hasMore};
    })();
    try { return await syncInFlight; } finally { syncInFlight = null; }
  }

  function bucketOrThrow() {
    const bucket = getBucket();
    if (!bucket || typeof bucket.openUploadStream !== 'function') {
      throw new FacebookJobIngestionError('gridfs_not_ready','Private poster storage is not available.',503);
    }
    return bucket;
  }

  function decodePoster(input) {
    const raw = String(input?.base64 || '');
    const comma = raw.indexOf(',');
    const encoded = raw.startsWith('data:') && comma >= 0 ? raw.slice(comma + 1) : raw;
    if (!encoded || encoded.length > Math.ceil(MAX_POSTER_BYTES * 4 / 3) + 8 ||
        !/^[A-Za-z0-9+/]*={0,2}$/.test(encoded) || encoded.length % 4 === 1) {
      throw new FacebookJobIngestionError('invalid_poster_image','Choose a valid JPG, PNG or WEBP poster image.');
    }
    const bytes = Buffer.from(encoded,'base64');
    if (!bytes.length || bytes.length > MAX_POSTER_BYTES) {
      throw new FacebookJobIngestionError('poster_image_too_large','Poster images must be 5 MB or smaller.',413);
    }
    return bytes;
  }

  function hasPosterSignature(bytes,mimeType) {
    if (mimeType === 'image/jpeg') return bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
    if (mimeType === 'image/png') return bytes.length >= 8 &&
      bytes.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]));
    if (mimeType === 'image/webp') return bytes.length >= 12 &&
      bytes.toString('ascii',0,4) === 'RIFF' && bytes.toString('ascii',8,12) === 'WEBP';
    return false;
  }

  function safePosterName(value) {
    const leaf = String(value || 'facebook-poster').split(/[\\/]/).at(-1) || 'facebook-poster';
    return leaf.replace(/[^A-Za-z0-9._ -]/g,'_').slice(0,120) || 'facebook-poster';
  }

  async function recognizePoster(bytes,mimeType) {
    try {
      const language = clean(env.PESO_FACEBOOK_POSTER_OCR_LANGS,40) || clean(env.PESO_PUBLIC_PDF_OCR_LANGS,40) || 'eng+fil';
      const output = await extractImageTexts([{bytes,mimeType}],{maxImages:1,language});
      const result = output?.[0] || {};
      const status = ['readable','low_confidence','no_text','invalid_dimensions','image_ocr_failed'].includes(result.status)
        ? result.status : 'image_ocr_failed';
      return {
        status,
        text: clean(result.text,MAX_POSTER_TEXT),
        confidence: result.confidence != null && Number.isFinite(Number(result.confidence)) ? Number(result.confidence) : null,
        at: now(),
      };
    } catch {
      return {status:'ocr_failed',text:'',confidence:null,at:now()};
    }
  }
  async function uploadPoster(id,input,actorUid) {
    const db = dbOrThrow();
    await ensureIndexes(db);
    if (!ObjectId.isValid(String(id))) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    const collection = db.collection('facebookJobPosts');
    const source = await collection.findOne({_id:new ObjectId(String(id))});
    if (!source) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    if (source.status !== 'awaiting_review') throw new FacebookJobIngestionError('facebook_post_not_reviewable','Only posts awaiting review can receive poster images.',409);
    const mimeType = clean(input?.mimeType,40).toLowerCase();
    if (!POSTER_MIME_TYPES.has(mimeType)) throw new FacebookJobIngestionError('unsupported_poster_type','Use a JPG, PNG or WEBP poster image.',415);
    const bytes = decodePoster(input);
    if (!hasPosterSignature(bytes,mimeType)) throw new FacebookJobIngestionError('invalid_poster_signature','The selected file does not match its image type.',415);
    const bucket = bucketOrThrow();
    const fileName = safePosterName(input?.fileName);
    let uploadedId = null;
    try {
      const upload = bucket.openUploadStream(fileName,{
        contentType:mimeType,
        metadata:{
          category:'facebook_job_poster',
          facebookPostId:String(source._id),
          uploadedByUid:clean(actorUid,128),
          mimeType,
          originalFileName:fileName,
        },
      });
      uploadedId = upload.id;
      await pipeline(Readable.from([bytes]),upload);
      const ocr = await recognizePoster(bytes,mimeType);
      const posterImage = {
        id:String(uploadedId),fileName,mimeType,sizeBytes:bytes.length,
        uploadedAt:now(),uploadedByUid:clean(actorUid,128),
        ocrStatus:ocr.status,ocrText:ocr.text,ocrConfidence:ocr.confidence,ocrAt:ocr.at,
      };
      const filter = {_id:source._id,status:'awaiting_review'};
      const oldId = source.posterImage?.id;
      if (oldId) filter['posterImage.id'] = oldId;
      else filter.posterImage = {$exists:false};
      const updated = await collection.updateOne(filter,{$set:{posterImage,updatedAt:now()}});
      if (updated.matchedCount !== 1) {
        throw new FacebookJobIngestionError('facebook_post_changed','This post changed while its poster was uploading. Refresh the queue and try again.',409);
      }
      if (oldId && ObjectId.isValid(String(oldId))) {
        try { await bucket.delete(new ObjectId(String(oldId))); } catch {}
      }
      const saved = await collection.findOne({_id:source._id});
      return {record:publicRecord(saved),ocrStatus:ocr.status};
    } catch (error) {
      if (uploadedId) {
        try { await bucket.delete(uploadedId); } catch {}
      }
      if (error instanceof FacebookJobIngestionError) throw error;
      throw new FacebookJobIngestionError('poster_upload_failed','The poster image could not be stored. Try again.',500);
    }
  }
  async function readPoster(id) {
    const db = dbOrThrow();
    if (!ObjectId.isValid(String(id))) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    const source = await db.collection('facebookJobPosts').findOne({_id:new ObjectId(String(id))});
    if (!source?.posterImage?.id || !ObjectId.isValid(String(source.posterImage.id))) {
      throw new FacebookJobIngestionError('poster_image_not_found','This Facebook post has no saved poster image.',404);
    }
    const bucket = bucketOrThrow();
    const fileId = new ObjectId(String(source.posterImage.id));
    const files = await bucket.find({_id:fileId}).toArray();
    const file = files[0];
    if (!file || file.metadata?.category !== 'facebook_job_poster' ||
        file.metadata?.facebookPostId !== String(source._id) ||
        !POSTER_MIME_TYPES.has(String(file.contentType || file.metadata?.mimeType || ''))) {
      throw new FacebookJobIngestionError('poster_image_not_found','This Facebook poster image is unavailable.',404);
    }
    return {
      fileName:safePosterName(file.filename),
      mimeType:String(file.contentType || file.metadata.mimeType),
      sizeBytes:Number(file.length) || Number(source.posterImage.sizeBytes) || 0,
      stream:bucket.openDownloadStream(fileId),
    };
  }

  async function reprocessPosterOcr(id) {
    const db = dbOrThrow();
    if (!ObjectId.isValid(String(id))) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    const collection = db.collection('facebookJobPosts');
    const source = await collection.findOne({_id:new ObjectId(String(id))});
    if (!source) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    if (source.status !== 'awaiting_review') throw new FacebookJobIngestionError('facebook_post_not_reviewable','Only posts awaiting review can be reprocessed.',409);
    const poster = source.posterImage;
    if (!poster?.id || !ObjectId.isValid(String(poster.id))) throw new FacebookJobIngestionError('poster_image_not_found','This Facebook post has no saved poster image.',404);
    const bucket = bucketOrThrow();
    const fileId = new ObjectId(String(poster.id));
    const files = await bucket.find({_id:fileId}).toArray();
    const file = files[0];
    const mimeType = String(file?.contentType || file?.metadata?.mimeType || poster.mimeType || '');
    if (!file || file.metadata?.category !== 'facebook_job_poster' ||
        file.metadata?.facebookPostId !== String(source._id) || !POSTER_MIME_TYPES.has(mimeType)) {
      throw new FacebookJobIngestionError('poster_image_not_found','This Facebook poster image is unavailable.',404);
    }
    const chunks = [];
    let total = 0;
    for await (const chunk of bucket.openDownloadStream(fileId)) {
      total += chunk.length;
      if (total > MAX_POSTER_BYTES) throw new FacebookJobIngestionError('poster_image_too_large','The stored poster image exceeds the OCR size limit.',413);
      chunks.push(chunk);
    }
    const bytes = Buffer.concat(chunks);
    if (!bytes.length || !hasPosterSignature(bytes,mimeType)) throw new FacebookJobIngestionError('invalid_poster_signature','The stored poster image is invalid.',415);
    const ocr = await recognizePoster(bytes,mimeType);
    const posterImage = {...poster,ocrStatus:ocr.status,ocrText:ocr.text,ocrConfidence:ocr.confidence,ocrAt:ocr.at};
    const updated = await collection.updateOne(
      {_id:source._id,status:'awaiting_review','posterImage.id':String(poster.id)},
      {$set:{posterImage,updatedAt:now()}},
    );
    if (updated.matchedCount !== 1) throw new FacebookJobIngestionError('facebook_post_changed','This post changed while OCR was running. Refresh the queue.',409);
    return publicRecord(await collection.findOne({_id:source._id}));
  }
  async function publishPost(id,jobInput,actorUid) {
    const db = dbOrThrow();
    await ensureIndexes(db);
    if (!ObjectId.isValid(String(id))) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    const queue = db.collection('facebookJobPosts');
    const source = await queue.findOne({_id:new ObjectId(String(id))});
    if (!source) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    const jobs = db.collection('jobPostings');
    const existingJob = await jobs.findOne({sourceFacebookFingerprint:source.sourceFingerprint});
    if (existingJob) {
      await queue.updateOne({_id:source._id},{$set:{
        status:'published',publishedJobId:existingJob._id,reviewedAt:source.reviewedAt || now(),
        reviewedBy:source.reviewedBy || clean(actorUid,128),updatedAt:now(),
      }});
      return {jobId:String(existingJob._id),existing:true,
        source:publicRecord({...source,status:'published',publishedJobId:existingJob._id})};
    }
    if (source.status !== 'awaiting_review') throw new FacebookJobIngestionError('facebook_post_not_reviewable','Only Facebook posts awaiting review can be published.',409);
    let job;
    try { job = createJob(jobInput || {},actorUid,now()); }
    catch (error) {
      if (error?.status === 400) throw new FacebookJobIngestionError('invalid_job_posting',error.message,400);
      throw error;
    }
    const reviewedAt = now();
    job.sourceFacebookFingerprint = source.sourceFingerprint;
    job.facebookSource = {
      pageId:source.pageId || null,pageName:source.pageName,postId:source.postId || null,
      permalink:source.permalink,postedAt:source.postedAt || null,sourceText:source.sourceText,posterImage:source.posterImage ? {...source.posterImage} : null,
      importedAt:source.createdAt,intakeMethod:source.intakeMethod,reviewedAt,reviewedBy:clean(actorUid,128),
    };
    let inserted;
    try { inserted = await jobs.insertOne(job); }
    catch (error) {
      if (!duplicate(error)) throw error;
      const winner = await jobs.findOne({sourceFacebookFingerprint:source.sourceFingerprint});
      if (!winner) throw error;
      inserted = {insertedId:winner._id};
    }
    await queue.updateOne({_id:source._id},{$set:{
      status:'published',publishedJobId:inserted.insertedId,reviewedAt,
      reviewedBy:clean(actorUid,128),updatedAt:reviewedAt,
    }});
    return {jobId:String(inserted.insertedId),existing:false,
      source:publicRecord({...source,status:'published',publishedJobId:inserted.insertedId,reviewedAt})};
  }

  async function rejectPost(id,reason,actorUid) {
    const db = dbOrThrow();
    await ensureIndexes(db);
    if (!ObjectId.isValid(String(id))) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    const collection = db.collection('facebookJobPosts');
    const source = await collection.findOne({_id:new ObjectId(String(id))});
    if (!source) throw new FacebookJobIngestionError('facebook_post_not_found','The Facebook intake record was not found.',404);
    if (source.status === 'published') throw new FacebookJobIngestionError('facebook_post_already_published','A published Facebook post cannot be rejected. Deactivate the linked job posting instead.',409);
    const reviewedAt = now();
    const rejectionReason = clean(reason,500);
    await collection.updateOne({_id:source._id},{$set:{
      status:'rejected',rejectionReason,reviewedAt,reviewedBy:clean(actorUid,128),updatedAt:reviewedAt,
    }});
    return publicRecord({...source,status:'rejected',rejectionReason,reviewedAt});
  }

  return Object.freeze({getStatus,listPosts,submitManual,syncPageFeed,uploadPoster,readPoster,reprocessPosterOcr,publishPost,rejectPost});
}
