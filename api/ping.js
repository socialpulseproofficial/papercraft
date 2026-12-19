module.exports=(req,res)=>{const ok=!!(process.env.GEMINI_API_KEY||process.env.ANTHROPIC_API_KEY);res.status(ok?200:503).json({ok})};
