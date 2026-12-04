import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ObjectId } from 'mongodb';
import { Readable, Writable } from 'node:stream';
import {
  createFacebookJobIngestion,
  normalizeFacebookPermalink,
  FacebookJobIngestionError,
} from './facebook-job-ingestion.js';
import { publicJobPosting } from './job_postings.js';

class MemoryCollection {
  constructor() { this.rows=[]; this.indexes=[]; }
  async createIndex(keys,options) { this.indexes.push({keys,options}); return options?.name || 'index'; }
  matches(row,filter) {
    return Object.entries(filter || {}).every(([key,value]) => {
      const actual = key.split('.').reduce((current,part) => current?.[part],row);
      if (value && typeof value === 'object' && '$exists' in value) {
        return (actual !== undefined) === value.$exists;
      }
      if (key === '_id' && actual && value && typeof actual.equals === 'function') return actual.equals(value);
      return actual === value;
    });
  }
  async findOne(filter) { return this.rows.find(row=>this.matches(row,filter)) || null; }
  async insertOne(value) {
    if (value.sourceFingerprint && this.rows.some(row=>row.sourceFingerprint===value.sourceFingerprint)) {
      const error=new Error('duplicate'); error.code=11000; throw error;
    }
    if (value.sourceFacebookFingerprint && this.rows.some(row=>row.sourceFacebookFingerprint===value.sourceFacebookFingerprint)) {
      const error=new Error('duplicate'); error.code=11000; throw error;
    }
    const row={...value,_id:value._id || new ObjectId()};
    this.rows.push(row);
    return {insertedId:row._id};
  }
  async updateOne(filter,update,{upsert=false}={}) {
    let row=this.rows.find(item=>this.matches(item,filter));
    if (!row && upsert) {
      row={...filter,...(update.$set || {}),_id:filter._id || new ObjectId()};
      this.rows.push(row);
      return {matchedCount:0,upsertedId:row._id};
    }
    if (!row) return {matchedCount:0};
    Object.assign(row,update.$set || {});
    return {matchedCount:1};
  }
  find(filter) {
    let rows=this.rows.filter(row=>this.matches(row,filter));
    const cursor={
      sort:()=>{rows=rows.slice().sort((a,b)=>new Date(b.createdAt)-new Date(a.createdAt));return cursor;},
      limit:(n)=>{rows=rows.slice(0,n);return cursor;},
      toArray:async()=>rows,
    };
    return cursor;
  }
}
class MemoryBucket {
  constructor() { this.files = new Map(); }
  openUploadStream(filename, options) {
    const bucket = this;
    const id = new ObjectId();
    const chunks = [];
    const stream = new Writable({
      write(chunk, _encoding, callback) { chunks.push(Buffer.from(chunk)); callback(); },
      final(callback) {
        const bytes = Buffer.concat(chunks);
        bucket.files.set(String(id), {
          _id:id, filename, contentType:options.contentType,
          length:bytes.length, metadata:options.metadata, bytes,
        });
        callback();
      },
    });
    stream.id = id;
    return stream;
  }
  async delete(id) { this.files.delete(String(id)); }
  find(filter = {}) {
    const rows = [...this.files.values()].filter(file =>
      !filter._id || file._id.equals(filter._id));
    return { toArray:async()=>rows };
  }
  openDownloadStream(id) {
    const file = this.files.get(String(id));
    return Readable.from(file ? [file.bytes] : []);
  }
}
function fixture({env={},fetchImpl,extractImageTexts}={}) {
  const collections=new Map();
  const bucket = new MemoryBucket();
  const db={collection(name){if(!collections.has(name))collections.set(name,new MemoryCollection());return collections.get(name);}};
  const ocr = extractImageTexts || (async () => [{
    status:'readable', text:'HIRING: Machine Operator. Bring resume to PESO Rodriguez.',
    confidence:96,
  }]);
  const ingestion=createFacebookJobIngestion({
    getDb:()=>db,getBucket:()=>bucket,extractImageTexts:ocr,env,fetchImpl,
  });
  return {db,bucket,ingestion,collections};
}
const manual={
  pageName:'PESO Rodriguez Jobs',
  permalink:'https://www.facebook.com/pesorodriguez/posts/123?fbclid=tracking',
  sourceText:'Hiring: customer service associate. Applicants may submit a resume at the PESO office.',
  postedAt:'2026-12-03T08:00:00Z',
  pageId:'page-1',postId:'post-1',
};
const validJob={
  title:'Customer Service Associate',company:'Example Company',location:'Rodriguez, Rizal',
  salary:'To be discussed',employmentType:'Full-time',
  description:'Customer service role. Applicants assist customers and handle inquiries.',
  requirements:['Good communication skills'],vacancies:2,category:'walk_in_application',
};

test('Facebook permalink normalization accepts Facebook URLs and strips tracking only',()=>{
  assert.equal(normalizeFacebookPermalink(manual.permalink),'https://www.facebook.com/pesorodriguez/posts/123');
  assert.throws(()=>normalizeFacebookPermalink('https://facebook.com.evil.example/posts/1'),FacebookJobIngestionError);
  assert.throws(()=>normalizeFacebookPermalink('http://www.facebook.com/posts/1'),/Facebook/);
  assert.throws(()=>normalizeFacebookPermalink('https://www.facebook.com/'),FacebookJobIngestionError);
});

test('manual submissions are idempotent and remain separate from public job postings',async()=>{
  const {db,ingestion}=fixture();
  const first=await ingestion.submitManual(manual,'admin-1');
  const retry=await ingestion.submitManual({...manual,permalink:'https://www.facebook.com/pesorodriguez/posts/123?ref=share'},'admin-1');
  assert.equal(first.existing,false);
  assert.equal(retry.existing,true);
  assert.equal(first.record.id,retry.record.id);
  assert.equal((await ingestion.listPosts()).length,1);
  assert.equal((await ingestion.listPosts())[0].status,'awaiting_review');
  assert.equal(db.collection('jobPostings').rows.length,0);
  assert.equal(first.record.permalink,'https://www.facebook.com/pesorodriguez/posts/123');
});

test('Meta Page Feed sync uses a server-side bearer token and queues evidence only',async()=>{
  const token='do-not-return-this-token';
  let observed;
  const {db,ingestion}=fixture({
    env:{FACEBOOK_PAGE_ID:'page-77',FACEBOOK_PAGE_NAME:'PESO Official Page',FACEBOOK_PAGE_ACCESS_TOKEN:token,FACEBOOK_GRAPH_API_VERSION:'v27.0'},
    fetchImpl:async(url,options)=>{
      observed={url:new URL(url),options};
      return {ok:true,status:200,json:async()=>({data:[{
        id:'page-77_9001',message:'Hiring factory workers. Send resume to the PESO office.',
        created_time:'2026-12-03T08:00:00+0000',
        permalink_url:'https://www.facebook.com/pesorodriguez/posts/9001',is_published:true,
      }]})};
    },
  });
  const status=ingestion.getStatus();
  assert.equal(status.metaPageSyncConfigured,true);
  assert.equal(status.accessTokenStoredServerSide,true);
  assert.equal(JSON.stringify(status).includes(token),false);
  const result=await ingestion.syncPageFeed();
  assert.equal(result.added,1);
  assert.equal(result.scanned,1);
  assert.equal(observed.url.hostname,'graph.facebook.com');
  assert.equal(observed.url.pathname,'/v27.0/page-77/feed');
  assert.equal(observed.url.searchParams.get('fields'),'id,message,story,created_time,permalink_url,is_published');
  assert.equal(observed.url.searchParams.has('access_token'),false);
  assert.equal(observed.options.headers.Authorization,'Bearer '+token);
  assert.equal(JSON.stringify(result).includes(token),false);
  assert.equal(db.collection('facebookJobPosts').rows[0].status,'awaiting_review');
  assert.equal(db.collection('jobPostings').rows.length,0);
});

test('Page sync refuses to run before the Page ID and token are configured',async()=>{
  const {ingestion}=fixture();
  assert.equal(ingestion.getStatus().metaPageSyncConfigured,false);
  await assert.rejects(()=>ingestion.syncPageFeed(),error=>error.code==='facebook_api_not_configured' && error.status===409);
});

test('admin publication uses the shared jobPostings collection and retains private source provenance',async()=>{
  const {db,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const published=await ingestion.publishPost(submitted.record.id,validJob,'admin-1');
  assert.equal(published.existing,false);
  assert.equal(db.collection('jobPostings').rows.length,1);
  const job=db.collection('jobPostings').rows[0];
  assert.equal(job.title,validJob.title);
  assert.equal(job.facebookSource.permalink,submitted.record.permalink);
  assert.equal(job.facebookSource.sourceText,manual.sourceText);
  assert.equal(job.facebookSource.reviewedBy,'admin-1');
  assert.equal(job.sourceFacebookFingerprint.length,64);
  assert.equal((await ingestion.listPosts())[0].status,'published');
  const retry=await ingestion.publishPost(submitted.record.id,validJob,'admin-1');
  assert.equal(retry.existing,true);
  assert.equal(db.collection('jobPostings').rows.length,1);
});

test('invalid job details block publishing and the source remains awaiting review',async()=>{
  const {ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  await assert.rejects(()=>ingestion.publishPost(submitted.record.id,{title:'Missing fields'},'admin-1'),error=>error.code==='invalid_job_posting' && error.status===400);
  assert.equal((await ingestion.listPosts())[0].status,'awaiting_review');
});

test('rejection keeps the original post evidence and cannot delete an intake record',async()=>{
  const {db,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const rejected=await ingestion.rejectPost(submitted.record.id,'Not a vacancy','admin-1');
  assert.equal(rejected.status,'rejected');
  assert.equal(rejected.rejectionReason,'Not a vacancy');
  assert.equal(rejected.sourceText,manual.sourceText);
  assert.equal(db.collection('facebookJobPosts').rows.length,1);
  await assert.rejects(()=>ingestion.publishPost(submitted.record.id,validJob,'admin-1'),error=>error.code==='facebook_post_not_reviewable');
});

test('public JobKonek serialization never exposes Facebook review evidence or fingerprints',async()=>{
  const {db,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  await ingestion.publishPost(submitted.record.id,validJob,'admin-1');
  const internal=db.collection('jobPostings').rows[0];
  const publicJob=publicJobPosting(internal);
  assert.equal(publicJob.title,validJob.title);
  assert.equal(Object.hasOwn(publicJob,'facebookSource'),false);
  assert.equal(Object.hasOwn(publicJob,'sourceFacebookFingerprint'),false);
  assert.equal(JSON.stringify(publicJob).includes(manual.sourceText),false);
  assert.equal(JSON.stringify(publicJob).includes(submitted.record.permalink),false);
});
test('poster upload is signature-checked, privately stored and transcribed as review evidence',async()=>{
  const {db,bucket,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const image=Buffer.from([137,80,78,71,13,10,26,10,1,2,3,4]);
  const result=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'peso-job-fair.png',mimeType:'image/png',base64:image.toString('base64'),
  },'admin-1');
  assert.equal(result.ocrStatus,'readable');
  assert.equal(result.record.posterImage.ocrText,'HIRING: Machine Operator. Bring resume to PESO Rodriguez.');
  assert.equal(result.record.posterImage.ocrConfidence,96);
  assert.equal(bucket.files.size,1);
  const stored=[...bucket.files.values()][0];
  assert.equal(stored.metadata.category,'facebook_job_poster');
  assert.equal(stored.metadata.facebookPostId,submitted.record.id);
  assert.equal(stored.metadata.uploadedByUid,'admin-1');
  assert.equal(db.collection('jobPostings').rows.length,0);
});

test('poster preview is tied to its Facebook queue record and OCR can be retried',async()=>{
  let attempts=0;
  const {bucket,ingestion}=fixture({
    extractImageTexts:async()=>[{
      status:attempts++===0?'low_confidence':'readable',
      text:'Hiring office assistants and administrative clerks in Rodriguez.',
      confidence:attempts===1?30:92,
    }],
  });
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const image=Buffer.from([137,80,78,71,13,10,26,10,5,6,7,8]);
  const uploaded=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'poster.png',mimeType:'image/png',base64:image.toString('base64'),
  },'admin-1');
  assert.equal(uploaded.record.posterImage.ocrStatus,'low_confidence');
  const preview=await ingestion.readPoster(submitted.record.id);
  assert.equal(preview.mimeType,'image/png');
  assert.equal(preview.sizeBytes,image.length);
  const chunks=[];
  for await (const chunk of preview.stream) chunks.push(Buffer.from(chunk));
  assert.deepEqual(Buffer.concat(chunks),image);
  const retried=await ingestion.reprocessPosterOcr(submitted.record.id);
  assert.equal(retried.posterImage.ocrStatus,'readable');
  assert.equal(retried.posterImage.ocrConfidence,92);
  assert.equal(attempts,2);
  assert.equal(bucket.files.size,1);
});

test('poster uploads reject mismatched image signatures and oversized data before GridFS writes',async()=>{
  const {bucket,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  await assert.rejects(()=>ingestion.uploadPoster(submitted.record.id,{
    fileName:'wrong.png',mimeType:'image/png',base64:Buffer.from('not a png').toString('base64'),
  },'admin-1'),error=>error.code==='invalid_poster_signature' && error.status===415);
  await assert.rejects(()=>ingestion.uploadPoster(submitted.record.id,{
    fileName:'large.png',mimeType:'image/png',
    base64:Buffer.alloc(5*1024*1024+1,1).toString('base64'),
  },'admin-1'),error=>error.code==='poster_image_too_large' && error.status===413);
  assert.equal(bucket.files.size,0);
});

test('published job keeps poster OCR provenance internally but public job JSON omits it',async()=>{
  const {db,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const image=Buffer.from([137,80,78,71,13,10,26,10,9,9,9,9]);
  const uploaded=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'hiring.png',mimeType:'image/png',base64:image.toString('base64'),
  },'admin-1');
  const published=await ingestion.publishPost(submitted.record.id,validJob,'admin-1');
  const internal=db.collection('jobPostings').rows[0];
  assert.equal(internal.facebookSource.posterImage.ocrText,uploaded.record.posterImage.ocrText);
  assert.equal(internal.facebookSource.posterImage.id,uploaded.record.posterImage.id);
  const publicJob=publicJobPosting(internal);
  assert.equal(Object.hasOwn(publicJob,'facebookSource'),false);
  assert.equal(JSON.stringify(publicJob).includes(uploaded.record.posterImage.ocrText),false);
  assert.equal(published.existing,false);
});
test('missing OCR confidence remains unknown instead of being reported as zero',async()=>{
  const {ingestion}=fixture({
    extractImageTexts:async()=>[{status:'no_text',text:'',confidence:null}],
  });
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const image=Buffer.from([137,80,78,71,13,10,26,10,3,4,5,6]);
  const uploaded=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'no-text.png',mimeType:'image/png',base64:image.toString('base64'),
  },'admin-1');
  assert.equal(uploaded.record.posterImage.ocrStatus,'no_text');
  assert.equal(uploaded.record.posterImage.ocrConfidence,null);
});
test('replacing a poster removes the previous GridFS object after the new record is saved',async()=>{
  const {bucket,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const first=Buffer.from([137,80,78,71,13,10,26,10,1,1,1,1]);
  const second=Buffer.from([137,80,78,71,13,10,26,10,2,2,2,2]);
  const original=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'first.png',mimeType:'image/png',base64:first.toString('base64'),
  },'admin-1');
  const oldId=original.record.posterImage.id;
  const replacement=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'replacement.png',mimeType:'image/png',base64:second.toString('base64'),
  },'admin-1');
  assert.notEqual(replacement.record.posterImage.id,oldId);
  assert.equal(bucket.files.has(oldId),false);
  assert.equal(bucket.files.size,1);
});

test('poster preview rejects a GridFS file tagged to a different Facebook post',async()=>{
  const {bucket,ingestion}=fixture();
  const submitted=await ingestion.submitManual(manual,'admin-1');
  const image=Buffer.from([137,80,78,71,13,10,26,10,7,7,7,7]);
  const uploaded=await ingestion.uploadPoster(submitted.record.id,{
    fileName:'private.png',mimeType:'image/png',base64:image.toString('base64'),
  },'admin-1');
  bucket.files.get(uploaded.record.posterImage.id).metadata.facebookPostId='another-queue-record';
  await assert.rejects(
    ()=>ingestion.readPoster(submitted.record.id),
    error=>error.code==='poster_image_not_found' && error.status===404,
  );
});