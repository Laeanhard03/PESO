const VERSION='2025-03-26', MAX_DOCS=8, MAX_PAGES=120, MAX_CHARS=72000;
const texts=r=>(r?.content||[]).filter(x=>x?.type==='text').map(x=>String(x.text||''));
const jsonText=(r,op)=>{const s=texts(r).join('\n').trim();try{return JSON.parse(s)}catch{throw Object.assign(new Error('Invalid MCP '+op+' result.'),{code:'jobkonek_mcp_invalid_result'})}};
export function createJobkonekMcpClient({endpoint,sharedToken,capabilityToken,protectionBypass,fetchImpl=fetch,timeoutMs=30000}={}){
 const url=new URL(String(endpoint||''));if(url.protocol!=='https:'&&url.hostname!=='127.0.0.1'&&url.hostname!=='localhost')throw new TypeError('JobKonek MCP requires HTTPS.');
 const bearer=String(sharedToken||'').trim(),cap=String(capabilityToken||'').trim(),bypass=String(protectionBypass||'').trim();
 if(bearer.length<32||cap.length<16||cap.length>4096||typeof fetchImpl!=='function')throw new TypeError('JobKonek MCP credentials or fetch client are invalid.');
 let n=0,session=null,ready=false;
 async function rpc(method,params={},notification=false){
  const headers={Authorization:'Bearer '+bearer,'X-JobKonek-Capability':cap,'Content-Type':'application/json',Accept:'application/json, text/event-stream'};
  if(bypass)headers['x-vercel-protection-bypass']=bypass;
  if(session){headers['Mcp-Session-Id']=session;headers['MCP-Protocol-Version']=VERSION}
  const body={jsonrpc:'2.0',method,params};if(!notification)body.id=++n;
  let res;try{res=await fetchImpl(url,{method:'POST',headers,body:JSON.stringify(body),signal:AbortSignal.timeout(timeoutMs),redirect:'manual'})}catch{throw Object.assign(new Error('JobKonek MCP is unreachable.'),{code:'jobkonek_mcp_unreachable'})}
  if(res.headers.get('mcp-session-id'))session=res.headers.get('mcp-session-id');
  const raw=await res.text();if(!res.ok)throw Object.assign(new Error('JobKonek MCP HTTP '+res.status),{code:res.status===401?'jobkonek_mcp_unauthorized':'jobkonek_mcp_http_error'});
  if(notification&&[202,204].includes(res.status))return null;
  let data;try{if((res.headers.get('content-type')||'').includes('text/event-stream')){const a=raw.split(/\r?\n/).filter(x=>x.startsWith('data:')).map(x=>x.slice(5).trim()).filter(Boolean);data=JSON.parse(a.at(-1))}else data=JSON.parse(raw)}catch{throw Object.assign(new Error('Invalid MCP protocol response.'),{code:'jobkonek_mcp_invalid_response'})}
  if(data.error)throw Object.assign(new Error('JobKonek MCP rejected '+method+': '+String(data.error.message||'error').slice(0,100)),{code:'jobkonek_mcp_rpc_error'});
  return data;
 }
 async function initialize(){
  if(ready)return;
  const init=await rpc('initialize',{protocolVersion:VERSION,capabilities:{},clientInfo:{name:'peso-chatgpt-cloud-worker',version:'1.0.0'}});
  if(!init?.result?.protocolVersion)throw new Error('MCP initialize failed.');
  await rpc('notifications/initialized',{},true);
  const list=await rpc('tools/list'),names=new Set((list.result?.tools||[]).map(x=>x.name));
  for(const name of ['jobkonek_get_profile_job_context','jobkonek_list_profile_documents','jobkonek_read_profile_document_pages','jobkonek_save_profile_extraction_draft'])if(!names.has(name))throw new Error('Required JobKonek MCP tool is missing: '+name);
  if((list.result?.tools||[]).some(t=>Object.hasOwn(t.inputSchema?.properties||{},'capabilityToken')))throw new Error('MCP exposes a forbidden capability argument.');
  ready=true;
 }
 async function tool(name,args){await initialize();const r=await rpc('tools/call',{name,arguments:args});if(r.result?.isError)throw Object.assign(new Error('JobKonek tool failed: '+name),{code:'jobkonek_mcp_tool_error'});return r.result}
 async function collectEvidence(jobId){
  const id=String(jobId||'').trim();if(!id)throw new TypeError('A JobKonek job ID is required.');
  const context=jsonText(await tool('jobkonek_get_profile_job_context',{jobId:id}),'context');
  if(context.jobId!==id)throw new Error('JobKonek returned a mismatched job.');
  const docs=jsonText(await tool('jobkonek_list_profile_documents',{jobId:id}),'document list');
  if(!Array.isArray(docs)||docs.length>MAX_DOCS||(!docs.length&&!String(context.supplementalFormEvidence||'').trim()))throw new Error('No supported documents or supplemental evidence.');
  const pages=[],coverage=[];
  for(const doc of docs){
   const documentId=String(doc.documentId||'');if(!documentId)throw new Error('Document ID missing.');
   let start=1,total=null;
   while(total===null||start<=total){
    const count=start===1?1:Math.min(3,total-start+1);
    const result=await tool('jobkonek_read_profile_document_pages',{jobId:id,documentId,pageStart:start,pageCount:count});
    const batch=texts(result).map(s=>{try{return JSON.parse(s)}catch{return null}}).filter(x=>x&&Number.isInteger(x.pageNumber));
    if(batch.length!==count)throw Object.assign(new Error('Document page batch incomplete.'),{code:'jobkonek_mcp_page_incomplete'});
    if(batch.some((page,index)=>page.pageNumber!==start+index))throw Object.assign(new Error('Document page range does not match the requested range.'),{code:'jobkonek_mcp_page_mismatch'});
    for(const page of batch){
     if(page.documentId!==documentId||!String(page.extractedText||'').trim())throw new Error('Invalid or unreadable document page.');
     if(total===null){total=Number(page.pageCount);if(!Number.isInteger(total)||total<1||total>MAX_PAGES)throw new Error('Invalid document page count.');if(pages.length+total>MAX_PAGES)throw Object.assign(new Error('Job exceeds the total page limit.'),{code:'jobkonek_mcp_page_limit'})}
     else if(Number(page.pageCount)!==total)throw new Error('Document page count changed.');
     pages.push({documentId,fileName:String(page.fileName||doc.fileName||'').slice(0,120),pageNumber:page.pageNumber,pageCount:total,extractedText:String(page.extractedText).slice(0,8000),ocrConfidence:Number.isFinite(page.ocrConfidence)?page.ocrConfidence:null,redactedRegions:Number.isFinite(page.redactedRegions)?page.redactedRegions:null});
    }
    start+=count;
   }
   coverage.push({documentId,pageCount:total,pagesRead:total});
  }
  const evidence={jobId:id,supplementalFormEvidence:String(context.supplementalFormEvidence||'').slice(0,12000),documents:docs.map(d=>({documentId:String(d.documentId),fileName:String(d.fileName||'').slice(0,120),mimeType:String(d.mimeType||'').slice(0,80),category:String(d.category||'').slice(0,80)})),pages,pageCoverage:coverage};
  if(JSON.stringify(evidence).length>MAX_CHARS)throw Object.assign(new Error('Redacted evidence exceeds the safe single-pass prompt limit.'),{code:'jobkonek_mcp_evidence_too_large'});
  return evidence;
 }
 async function saveDraft(jobId,draft){
  const r=await tool('jobkonek_save_profile_extraction_draft',{jobId:String(jobId||''),profile:draft?.profile&&typeof draft.profile==='object'?draft.profile:{},fieldEvidence:Array.isArray(draft?.fieldEvidence)?draft.fieldEvidence:[],conflicts:Array.isArray(draft?.conflicts)?draft.conflicts:[]});
  const s=jsonText(r,'draft save');if(s.status!=='draft_ready')throw new Error('JobKonek did not accept the extraction draft.');
  return {status:s.status,persisted:s.persisted===true,syntheticOnly:s.persisted===false,conflicts:Number(s.conflicts||0),duplicate:s.duplicate===true,goMiniAi:String(s.goMiniAi||'not_requested')};
 }
 return Object.freeze({initialize,collectEvidence,saveDraft});
}