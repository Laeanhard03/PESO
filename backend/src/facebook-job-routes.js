/** Admin-only Facebook Page/manual post intake routes. */
export function installFacebookJobRoutes(app,{
  ingestion,requireAuth,requireAdmin,requireMongo,
}={}) {
  if (!app || typeof app.get !== 'function' || typeof app.post !== 'function') throw new TypeError('An Express-compatible app is required.');
  if (!ingestion || typeof ingestion.getStatus !== 'function' || typeof ingestion.listPosts !== 'function') throw new TypeError('Facebook job ingestion is required.');
  for (const middleware of [requireAuth,requireAdmin,requireMongo]) {
    if (typeof middleware !== 'function') throw new TypeError('Existing auth, admin and Mongo middleware are required.');
  }
  const guard = [requireAuth,requireAdmin,requireMongo];
  const fail = (error,res,next) => {
    if (Number.isInteger(error?.status) && error.status >= 400 && error.status <= 599) {
      return res.status(error.status).json({
        ok:false,error:String(error.code || 'facebook_job_request_failed'),
        message:String(error.message || 'The Facebook job request could not be completed.'),
      });
    }
    return next(error);
  };

  app.get('/api/admin/facebook/jobs/status',...guard,(_req,res)=>res.json(ingestion.getStatus()));
  app.get('/api/admin/facebook/jobs',...guard,async(req,res,next)=>{
    try { return res.json({ok:true,posts:await ingestion.listPosts({status:req.query?.status || 'all',limit:req.query?.limit || 200})}); }
    catch(error) { return fail(error,res,next); }
  });
  app.post('/api/admin/facebook/jobs',...guard,async(req,res,next)=>{
    try {
      const result=await ingestion.submitManual(req.body || {},req.user.uid);
      return res.status(result.existing ? 200 : 201).json({ok:true,...result});
    } catch(error) { return fail(error,res,next); }
  });
  app.post('/api/admin/facebook/jobs/sync',...guard,async(_req,res,next)=>{
    try { return res.json(await ingestion.syncPageFeed()); }
    catch(error) { return fail(error,res,next); }
  });
  app.post('/api/admin/facebook/jobs/:id/poster',...guard,async(req,res,next)=>{
    try {
      const result=await ingestion.uploadPoster(req.params.id,req.body || {},req.user.uid);
      return res.status(201).json({ok:true,...result});
    } catch(error) { return fail(error,res,next); }
  });
  app.post('/api/admin/facebook/jobs/:id/poster/ocr',...guard,async(req,res,next)=>{
    try {
      const record=await ingestion.reprocessPosterOcr(req.params.id);
      return res.json({ok:true,record});
    } catch(error) { return fail(error,res,next); }
  });
  app.get('/api/admin/facebook/jobs/:id/poster',...guard,async(req,res,next)=>{
    try {
      const poster=await ingestion.readPoster(req.params.id);
      res.set({
        'Content-Type':poster.mimeType,
        'Content-Disposition':'inline; filename="' + poster.fileName + '"',
        'Content-Length':String(poster.sizeBytes),
        'Cache-Control':'private, no-store, max-age=0',
        'X-Content-Type-Options':'nosniff',
      });
      poster.stream.on('error',()=>{
        if(!res.headersSent) res.status(404).end();
        else res.destroy();
      });
      return poster.stream.pipe(res);
    } catch(error) { return fail(error,res,next); }
  });  app.post('/api/admin/facebook/jobs/:id/publish',...guard,async(req,res,next)=>{
    try {
      const result=await ingestion.publishPost(req.params.id,req.body?.job,req.user.uid);
      return res.status(result.existing ? 200 : 201).json({ok:true,...result});
    } catch(error) { return fail(error,res,next); }
  });
  app.post('/api/admin/facebook/jobs/:id/reject',...guard,async(req,res,next)=>{
    try {
      const source=await ingestion.rejectPost(req.params.id,req.body?.reason,req.user.uid);
      return res.json({ok:true,source});
    } catch(error) { return fail(error,res,next); }
  });
}
