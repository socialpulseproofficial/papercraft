// Vercel serverless function: proxies AI requests so API keys stay on the server.
// Uses Google Gemini when GEMINI_API_KEY is set, otherwise Anthropic Claude when ANTHROPIC_API_KEY is set.
const GKEY=process.env.GEMINI_API_KEY,GMODEL=process.env.GEMINI_MODEL||'gemini-3.5-flash',GBASE=process.env.GEMINI_BASE||'https://generativelanguage.googleapis.com';
const AKEY=process.env.ANTHROPIC_API_KEY,AMODEL=process.env.ANTHROPIC_MODEL||'claude-sonnet-5-5',ABASE=process.env.ANTHROPIC_BASE||'https://api.anthropic.com';
const SU=process.env.SUPABASE_URL,SA=process.env.SUPABASE_ANON_KEY,LIMIT=+process.env.RATE_LIMIT||30,hits=new Map(); // best effort only: serverless instances do not share memory
function limited(ip){const n=Date.now(),a=(hits.get(ip)||[]).filter(t=>n-t<36e5);a.push(n);hits.set(ip,a);return a.length>LIMIT}
async function gemini(msgs,imgs){
 const contents=msgs.map((m,i)=>({role:m.role==='assistant'?'model':'user',parts:[...(i===0?imgs.map(s=>({inline_data:{mime_type:'image/jpeg',data:s}})):[]),{text:m.content}]}));
 const r=await fetch(`${GBASE}/v1beta/models/${encodeURIComponent(GMODEL)}:generateContent`,{method:'POST',headers:{'content-type':'application/json','x-goog-api-key':GKEY},body:JSON.stringify({contents,generationConfig:{responseMimeType:'application/json',maxOutputTokens:8192}})});
 if(!r.ok)return null;const j=await r.json();
 return ((j.candidates&&j.candidates[0]&&j.candidates[0].content&&j.candidates[0].content.parts)||[]).map(p=>p.text||'').join('');
}
async function claude(msgs,imgs){
 if(imgs.length)msgs[0].content=[...imgs.map(s=>({type:'image',source:{type:'base64',media_type:'image/jpeg',data:s}})),{type:'text',text:msgs[0].content}];
 const r=await fetch(ABASE+'/v1/messages',{method:'POST',headers:{'content-type':'application/json','x-api-key':AKEY,'anthropic-version':'2023-06-01'},body:JSON.stringify({model:AMODEL,max_tokens:8000,messages:msgs})});
 if(!r.ok)return null;const j=await r.json();return (j.content||[]).filter(b=>b.type==='text').map(b=>b.text).join('');
}
// When SUPABASE_URL is set, only logged-in members of an active school (or the owner) may use the AI.
async function gate(req){const tok=String(req.headers.authorization||'').replace(/^Bearer\s+/i,'');if(!tok)return false;
 try{const r=await fetch(SU+'/rest/v1/rpc/ai_gate',{method:'POST',headers:{apikey:SA,Authorization:'Bearer '+tok,'content-type':'application/json'},body:JSON.stringify({lim:LIMIT})});return r.ok&&(await r.json())===true}catch(e){return false}}
module.exports=async(req,res)=>{
 if(req.method!=='POST')return res.status(405).json({error:'method not allowed'});
 if(!GKEY&&!AKEY)return res.status(503).json({error:'AI is not configured'});
 const ip=String(req.headers['x-forwarded-for']||'').split(',')[0].trim()||'unknown';
 if(SU){if(!(await gate(req)))return res.status(401).json({error:'Not allowed. Please log in with an approved account.'})}else if(limited(ip))return res.status(429).json({error:'Too many requests'});
 try{
  const d=typeof req.body==='string'?JSON.parse(req.body):req.body,m=d&&d.messages;
  if(!Array.isArray(m)||!m.length||m.length>8||!m[0]||m[0].role!=='user'||m[m.length-1].role!=='user')return res.status(400).json({error:'bad request'});
  const msgs=m.map(x=>{if(!x||!['user','assistant'].includes(x.role)||typeof x.content!=='string'||x.content.length>120000)throw new Error('bad');return{role:x.role,content:x.content}});
  const imgs=(Array.isArray(d.images)?d.images:[]).slice(0,5).filter(s=>typeof s==='string'&&s.length<4e6&&/^[A-Za-z0-9+\/=]+$/.test(s));
  const text=GKEY?await gemini(msgs,imgs):await claude(msgs,imgs);
  if(text==null)return res.status(502).json({error:'AI service error'});
  return res.status(200).json({text});
 }catch(e){return res.status(400).json({error:'bad request'})}
};
