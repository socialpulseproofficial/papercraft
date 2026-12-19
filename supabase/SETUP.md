# Supabase setup: invite-only PaperCraft (owner has central control)

1. supabase.com > New project (free plan). Save the database password.
2. Authentication > Providers > Email: keep "Confirm email" ON. (Optional: turn "Allow new users to sign up" ON; the database blocks every email that was not invited.)
3. SQL Editor > paste `schema.sql`. Before running, scroll to the last line and run it separately with YOUR email:
   `insert into public.platform_settings (key, value) values ('owner_email', 'you@example.com');`
4. SQL Editor > paste `tests.sql` and run. You should see "ALL CHECKS PASSED". It changes nothing (it rolls back). If a CHECK fails, send me the message.
5. Sign up on the site with the owner email, confirm the email: you are now the only super admin.
6. Settings > API: copy the Project URL and the `anon` public key. In Vercel add environment variables `SUPABASE_URL` and `SUPABASE_ANON_KEY`. Never use or share the `service_role` key.
7. Add a school (as owner): `select create_school('School name', 'Address', 'admin@school.com');` The school admin signs up with that email and is attached automatically. Admins then invite teachers.

How control works: nobody can create an account unless the owner (or an approved school admin) invited that email. A school you suspend loses access at once. Every important action is written to an append-only audit log.

## After step 7 (what the website does)
- In Supabase > Authentication > URL Configuration set **Site URL** to your Vercel address, so confirmation emails return to the site.
- Vercel needs `SUPABASE_URL` and `SUPABASE_ANON_KEY` (the `api/config.js` function hands them to the page). Add `GEMINI_API_KEY` for AI.
- Add yourself to a school to test: `select create_school('My Test School','Faisalabad','your-email@example.com');` then log in: you become that school's admin and also stay the owner.
- Invitations do not send an email. Tell the person to sign up on the site with exactly the invited email.
- Known gaps: the "Forgot password" email works, but the page for typing the new password is not built yet; shared school templates and shared question banks are not in the screens yet (the database supports them).
