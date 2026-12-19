# PaperCraft on GitHub + Vercel (free Gemini AI or Claude AI)

Files: `index.html` (the website), `api/ai.js` (AI proxy), `api/ping.js`, `vercel.json`, `package.json`.

## Steps
1. Create a GitHub repository and upload all these files (keep the `api` folder). Never put an API key in any file.
2. On vercel.com: Add New Project > import the repository > Framework Preset "Other" > Deploy.
3. Get a free Gemini key: open aistudio.google.com, sign in with a Google account, click "Get API key" > "Create API key".
4. In Vercel: Project > Settings > Environment Variables. Add `GEMINI_API_KEY` = your key. Then Redeploy.
5. Open your site and try the AI box with a topic like "Class 8 Science, photosynthesis".

## Which AI is used
- If `GEMINI_API_KEY` is set, Google Gemini is used (free tier, within Google's limits).
- Otherwise, if `ANTHROPIC_API_KEY` is set, Claude is used (paid API).
- Optional: `GEMINI_MODEL` (default `gemini-3.5-flash`; if you get errors, copy a current free-tier model name from AI Studio), `ANTHROPIC_MODEL`, `RATE_LIMIT` (requests per visitor per hour, default 30).

## Notes
- The free tier has rate limits and can run out if many people use your site. Check your limits in AI Studio.
- Anyone with your link can use your key's quota. The built-in rate limit is only best effort on Vercel.
- Vercel limits requests to about 4.5 MB, so very large scanned PDFs may be refused.
- Papers, question bank and templates stay in each visitor's own browser.

## Accounts, schools and cloud sync (optional)
See `supabase/SETUP.md`. With `SUPABASE_URL` and `SUPABASE_ANON_KEY` set in Vercel the site becomes invite-only with login, cloud sync and admin panels. Without them it works as before, using the browser only.
