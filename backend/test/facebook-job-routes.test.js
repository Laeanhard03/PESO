import assert from 'node:assert/strict';
import { test } from 'node:test';
import { FacebookJobIngestionError } from '../src/facebook-job-ingestion.js';
import { installFacebookJobRoutes } from '../src/facebook-job-routes.js';

function setup(overrides={}) {
  const routes=new Map();
  const app={
    get(path,...handlers){routes.set('GET '+path,handlers);},
    post(path,...handlers){routes.set('POST '+path,handlers);},
  };
  const ingestion={
    getStatus:()=>({ok:true,manualSubmissionAvailable:true}),
    listPosts:async()=>[],
    submitManual:async()=>({record:{id:'queue-1'},existing:false}),
    syncPageFeed:async()=>({ok:true,added:1}),
    uploadPoster:async()=>({record:{id:'queue-1',posterImage:{ocrStatus:'readable'}},ocrStatus:'readable'}),
    reprocessPosterOcr:async()=>({id:'queue-1',posterImage:{ocrStatus:'readable'}}),
    readPoster:async()=>({
      fileName:'poster.png',mimeType:'image/png',sizeBytes:4,
      stream:{on(){return this;},pipe(res){res.streamPiped=true;return res;}},
    }),
    publishPost:async()=>({jobId:'job-1',existing:false}),
    rejectPost:async()=>({id:'queue-1',status:'rejected'}),
    ...overrides,
  };
  const requireAuth=(req,res,next)=>{
    if(!req.user) return res.status(401).json({ok:false,error:'unauthorized'});
    return next();
  };
  const requireAdmin=(req,res,next)=>{
    if(req.user.role!=='admin') return res.status(403).json({ok:false,error:'admin_required'});
    return next();
  };
  const requireMongo=(req,res,next)=>next();
  installFacebookJobRoutes(app,{ingestion,requireAuth,requireAdmin,requireMongo});
  return {routes,ingestion,requireAuth,requireAdmin,requireMongo};
}

async function request(route,req={}) {
  const res={
    statusCode:200,payload:null,headers:{},streamPiped:false,
    status(code){this.statusCode=code;return this;},
    json(payload){this.payload=payload;return this;},
    set(headers){this.headers=headers;return this;},
    end(){this.ended=true;return this;},
    destroy(){this.destroyed=true;return this;},
  };
  let index=-1;
  const handlers=route;
  const next=async(error)=>{
    if(error) throw error;
    index+=1;
    if(index>=handlers.length) return;
    return handlers[index](req,res,next);
  };
  await next();
  return res;
}

test('all Facebook intake endpoints are registered behind existing auth/admin/Mongo middleware',()=>{
  const {routes,requireAuth,requireAdmin,requireMongo}=setup();
  assert.equal(routes.size,9);
  for(const handlers of routes.values()) {
    assert.equal(handlers[0],requireAuth);
    assert.equal(handlers[1],requireAdmin);
    assert.equal(handlers[2],requireMongo);
  }
});

test('anonymous and ordinary jobseeker requests cannot access Facebook admin routes',async()=>{
  const {routes}=setup();
  const anonymous=await request(routes.get('GET /api/admin/facebook/jobs/status'),{});
  assert.equal(anonymous.statusCode,401);
  const seeker=await request(routes.get('GET /api/admin/facebook/jobs'),{
    user:{uid:'seeker-1',role:'job_seeker'},query:{},
  });
  assert.equal(seeker.statusCode,403);
});

test('IT Admin can view status and submit a manual post to the review queue',async()=>{
  const {routes}=setup();
  const admin={uid:'admin-1',role:'admin'};
  const status=await request(routes.get('GET /api/admin/facebook/jobs/status'),{user:admin});
  assert.equal(status.payload.manualSubmissionAvailable,true);
  const submitted=await request(routes.get('POST /api/admin/facebook/jobs'),{
    user:admin,body:{pageName:'PESO Jobs'},
  });
  assert.equal(submitted.statusCode,201);
  assert.equal(submitted.payload.record.id,'queue-1');
});

test('poster upload and OCR retry remain protected by existing IT Admin guards',async()=>{
  const {routes}=setup();
  const route=routes.get('POST /api/admin/facebook/jobs/:id/poster');
  const anonymous=await request(route,{params:{id:'queue-1'},body:{}});
  assert.equal(anonymous.statusCode,401);
  const seeker=await request(route,{
    user:{uid:'seeker-1',role:'job_seeker'},params:{id:'queue-1'},body:{},
  });
  assert.equal(seeker.statusCode,403);
  const admin=await request(route,{
    user:{uid:'admin-1',role:'admin'},params:{id:'queue-1'},body:{},
  });
  assert.equal(admin.statusCode,201);
  assert.equal(admin.payload.record.posterImage.ocrStatus,'readable');
  const retry=await request(routes.get('POST /api/admin/facebook/jobs/:id/poster/ocr'),{
    user:{uid:'admin-1',role:'admin'},params:{id:'queue-1'},body:{},
  });
  assert.equal(retry.statusCode,200);
  assert.equal(retry.payload.record.posterImage.ocrStatus,'readable');
});

test('poster preview is private, content-typed and served only through the admin route',async()=>{
  const {routes}=setup();
  const response=await request(routes.get('GET /api/admin/facebook/jobs/:id/poster'),{
    user:{uid:'admin-1',role:'admin'},params:{id:'queue-1'},
  });
  assert.equal(response.statusCode,200);
  assert.equal(response.headers['Content-Type'],'image/png');
  assert.equal(response.headers['Cache-Control'],'private, no-store, max-age=0');
  assert.equal(response.headers['X-Content-Type-Options'],'nosniff');
  assert.equal(response.streamPiped,true);
});

test('Meta failures become bounded API errors without exposing upstream payloads',async()=>{
  const {routes}=setup({
    syncPageFeed:async()=>{throw new FacebookJobIngestionError('facebook_graph_api_error','Meta permissions are not sufficient.',502);},
  });
  const response=await request(routes.get('POST /api/admin/facebook/jobs/sync'),{
    user:{uid:'admin-1',role:'admin'},body:{},
  });
  assert.equal(response.statusCode,502);
  assert.equal(response.payload.error,'facebook_graph_api_error');
  assert.equal(response.payload.message,'Meta permissions are not sufficient.');
});
