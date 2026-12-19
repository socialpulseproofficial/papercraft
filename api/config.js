// Public Supabase settings for the browser (the anon key is meant to be public; security comes from the database rules).
module.exports=(req,res)=>{const u=process.env.SUPABASE_URL,k=process.env.SUPABASE_ANON_KEY;if(!u||!k)return res.status(404).json({});res.setHeader('Cache-Control','no-store');res.status(200).json({url:u,key:k})};
