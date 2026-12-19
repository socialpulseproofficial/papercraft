-- PaperCraft: invite-only multi-school backend for Supabase.
-- Run this whole file once in Supabase > SQL Editor. Before anyone signs up, run the owner line at the bottom.

-- ===== Tables =====
create table public.platform_settings (key text primary key, value text not null);
alter table public.platform_settings enable row level security; -- no policies: unreachable from the API

create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 email text not null, full_name text not null default '',
 is_super_admin boolean not null default false, disabled boolean not null default false,
 created_at timestamptz not null default now());

create table public.schools (
 id uuid primary key default gen_random_uuid(),
 name text not null check (length(name) between 2 and 200),
 address text not null default '', motto text not null default '', logo_path text,
 status text not null default 'active' check (status in ('active','suspended')),
 created_by uuid references auth.users(id), created_at timestamptz not null default now());

create table public.school_members (
 school_id uuid not null references public.schools(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null check (role in ('school_admin','teacher')),
 status text not null default 'active' check (status in ('active','removed')),
 perms jsonb not null default '{"create_paper":true,"use_ai":true,"edit_shared_bank":false,"view_school_papers":false}',
 created_at timestamptz not null default now(), primary key (school_id, user_id));

create table public.invitations (
 id uuid primary key default gen_random_uuid(),
 school_id uuid not null references public.schools(id) on delete cascade,
 email text not null, role text not null check (role in ('school_admin','teacher')),
 invited_by uuid references auth.users(id),
 expires_at timestamptz not null default now() + interval '14 days',
 accepted_at timestamptz, created_at timestamptz not null default now());
create unique index invitations_open on public.invitations (school_id, lower(email)) where accepted_at is null;

create table public.papers (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 school_id uuid not null references public.schools(id) on delete cascade,
 status text not null default 'draft' check (status in ('draft','final','archived')),
 data jsonb not null check (pg_column_size(data) < 3000000),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), deleted_at timestamptz);

create table public.bank_questions (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 school_id uuid not null references public.schools(id) on delete cascade,
 shared boolean not null default false,
 data jsonb not null check (pg_column_size(data) < 1000000),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), deleted_at timestamptz);

create table public.templates (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 school_id uuid not null references public.schools(id) on delete cascade,
 name text not null check (length(name) between 1 and 100), shared boolean not null default false,
 data jsonb not null check (pg_column_size(data) < 100000),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now());

create table public.user_settings (
 user_id uuid primary key references auth.users(id) on delete cascade,
 data jsonb not null default '{}' check (pg_column_size(data) < 500000),
 updated_at timestamptz not null default now());

create table public.ai_usage (
 id bigint generated always as identity primary key,
 user_id uuid not null, school_id uuid, kind text not null default 'generate',
 created_at timestamptz not null default now());
create index ai_usage_user_time on public.ai_usage (user_id, created_at);

create table public.audit_logs (
 id bigint generated always as identity primary key,
 at timestamptz not null default now(), actor_id uuid, school_id uuid,
 action text not null, entity text, entity_id text, meta jsonb not null default '{}');
create index audit_school_time on public.audit_logs (school_id, at desc);

-- ===== Helper functions =====
create function public.is_super_admin() returns boolean language sql stable security definer set search_path = public as $$
 select coalesce((select p.is_super_admin and not p.disabled from profiles p where p.id = auth.uid()), false) $$;
create function public.is_member(sid uuid) returns boolean language sql stable security definer set search_path = public as $$
 select exists (select 1 from school_members m join schools s on s.id = m.school_id join profiles p on p.id = m.user_id
  where m.school_id = sid and m.user_id = auth.uid() and m.status = 'active' and s.status = 'active' and not p.disabled) $$;
create function public.is_school_admin(sid uuid) returns boolean language sql stable security definer set search_path = public as $$
 select exists (select 1 from school_members m join schools s on s.id = m.school_id join profiles p on p.id = m.user_id
  where m.school_id = sid and m.user_id = auth.uid() and m.role = 'school_admin' and m.status = 'active' and s.status = 'active' and not p.disabled) $$;
create function public.has_perm(sid uuid, perm text) returns boolean language sql stable security definer set search_path = public as $$
 select exists (select 1 from school_members m join schools s on s.id = m.school_id join profiles p on p.id = m.user_id
  where m.school_id = sid and m.user_id = auth.uid() and m.status = 'active' and s.status = 'active' and not p.disabled
  and (m.role = 'school_admin' or coalesce((m.perms ->> perm)::boolean, false))) $$;

-- ===== Row Level Security (the central-control rules) =====
alter table public.profiles enable row level security;
alter table public.schools enable row level security;
alter table public.school_members enable row level security;
alter table public.invitations enable row level security;
alter table public.papers enable row level security;
alter table public.bank_questions enable row level security;
alter table public.templates enable row level security;
alter table public.user_settings enable row level security;
alter table public.ai_usage enable row level security;
alter table public.audit_logs enable row level security;

create policy profiles_read on public.profiles for select to authenticated using (
 id = auth.uid() or is_super_admin()
 or exists (select 1 from school_members a join school_members b on a.school_id = b.school_id
    where a.user_id = auth.uid() and a.role = 'school_admin' and a.status = 'active' and b.user_id = profiles.id));
create policy profiles_update_self on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

create policy schools_read on public.schools for select to authenticated using (is_member(id) or is_super_admin());
create policy schools_insert on public.schools for insert to authenticated with check (is_super_admin());
create policy schools_update on public.schools for update to authenticated using (is_super_admin() or is_school_admin(id)) with check (is_super_admin() or is_school_admin(id));
create policy schools_delete on public.schools for delete to authenticated using (is_super_admin());

create policy members_read on public.school_members for select to authenticated using (user_id = auth.uid() or is_member(school_id) or is_super_admin());
create policy members_insert on public.school_members for insert to authenticated with check (is_super_admin());
create policy members_update on public.school_members for update to authenticated using (is_super_admin() or is_school_admin(school_id)) with check (is_super_admin() or is_school_admin(school_id));
create policy members_delete on public.school_members for delete to authenticated using (is_super_admin());

create policy invites_read on public.invitations for select to authenticated using (is_super_admin() or is_school_admin(school_id));
create policy invites_insert on public.invitations for insert to authenticated with check (
 is_super_admin() or (is_school_admin(school_id) and role = 'teacher'));
create policy invites_delete on public.invitations for delete to authenticated using (is_super_admin() or is_school_admin(school_id));

create policy papers_read on public.papers for select to authenticated using (
 is_super_admin() or (owner_id = auth.uid() and is_member(school_id)) or has_perm(school_id, 'view_school_papers'));
create policy papers_insert on public.papers for insert to authenticated with check (owner_id = auth.uid() and has_perm(school_id, 'create_paper'));
create policy papers_update on public.papers for update to authenticated using (owner_id = auth.uid() and has_perm(school_id, 'create_paper')) with check (owner_id = auth.uid() and has_perm(school_id, 'create_paper'));
create policy papers_delete on public.papers for delete to authenticated using (owner_id = auth.uid() and is_member(school_id));

create policy bank_read on public.bank_questions for select to authenticated using (
 is_super_admin() or (is_member(school_id) and (owner_id = auth.uid() or shared)));
create policy bank_insert on public.bank_questions for insert to authenticated with check (
 owner_id = auth.uid() and is_member(school_id) and (not shared or has_perm(school_id, 'edit_shared_bank')));
create policy bank_update on public.bank_questions for update to authenticated using (
 is_member(school_id) and (owner_id = auth.uid() or (shared and has_perm(school_id, 'edit_shared_bank'))))
 with check (is_member(school_id) and (not shared or has_perm(school_id, 'edit_shared_bank')));
create policy bank_delete on public.bank_questions for delete to authenticated using (
 is_member(school_id) and (owner_id = auth.uid() or (shared and has_perm(school_id, 'edit_shared_bank'))));

create policy templates_read on public.templates for select to authenticated using (
 is_super_admin() or (is_member(school_id) and (owner_id = auth.uid() or shared)));
create policy templates_insert on public.templates for insert to authenticated with check (
 owner_id = auth.uid() and is_member(school_id) and (not shared or is_school_admin(school_id)));
create policy templates_update on public.templates for update to authenticated using (
 is_member(school_id) and (owner_id = auth.uid() or is_school_admin(school_id)))
 with check (is_member(school_id) and (not shared or is_school_admin(school_id)));
create policy templates_delete on public.templates for delete to authenticated using (
 is_member(school_id) and (owner_id = auth.uid() or is_school_admin(school_id)));

create policy settings_all on public.user_settings for all to authenticated using (user_id = auth.uid() and (is_super_admin() or exists (select 1 from school_members m where m.user_id = auth.uid() and m.status = 'active')))
 with check (user_id = auth.uid() and (is_super_admin() or exists (select 1 from school_members m where m.user_id = auth.uid() and m.status = 'active')));
create policy usage_read on public.ai_usage for select to authenticated using (user_id = auth.uid() or is_super_admin());
create policy audit_read on public.audit_logs for select to authenticated using (is_super_admin() or (school_id is not null and is_school_admin(school_id)));

-- Users may change only their own name; everything else on profiles/schools is restricted by column grants.
revoke update on public.profiles from authenticated;
grant update (full_name) on public.profiles to authenticated;
revoke update on public.schools from authenticated;
grant update (name, address, motto, logo_path) on public.schools to authenticated;
revoke update on public.school_members from authenticated;
grant update (role, status, perms) on public.school_members to authenticated;
-- Audit log is append-only: nobody can write it from the API; only the trigger functions below can.
revoke insert, update, delete on public.audit_logs from authenticated, anon;
revoke insert, update, delete on public.ai_usage from authenticated, anon;
revoke all on all tables in schema public from anon;

-- ===== Timestamps and audit trail =====
create function public.touch() returns trigger language plpgsql as $$ begin new.updated_at = now(); return new; end $$;
create trigger papers_touch before update on public.papers for each row execute function public.touch();
create trigger bank_touch before update on public.bank_questions for each row execute function public.touch();
create trigger templates_touch before update on public.templates for each row execute function public.touch();
create trigger settings_touch before update on public.user_settings for each row execute function public.touch();

create function public.log_audit() returns trigger language plpgsql security definer set search_path = public as $$
declare j jsonb; sid uuid; eid text;
begin
 j := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
 sid := coalesce((j ->> 'school_id')::uuid, case when tg_table_name = 'schools' then (j ->> 'id')::uuid end);
 eid := coalesce(j ->> 'id', j ->> 'user_id');
 insert into audit_logs (actor_id, school_id, action, entity, entity_id, meta)
 values (auth.uid(), sid, lower(tg_table_name || '.' || tg_op), tg_table_name, eid,
  case tg_table_name when 'school_members' then jsonb_build_object('role', j ->> 'role', 'status', j ->> 'status')
   when 'papers' then jsonb_build_object('status', j ->> 'status') when 'invitations' then jsonb_build_object('email', j ->> 'email', 'role', j ->> 'role')
   when 'schools' then jsonb_build_object('name', j ->> 'name', 'status', j ->> 'status') else '{}'::jsonb end);
 return null;
end $$;
create trigger audit_schools after insert or update or delete on public.schools for each row execute function public.log_audit();
create trigger audit_members after insert or update or delete on public.school_members for each row execute function public.log_audit();
create trigger audit_invites after insert or delete on public.invitations for each row execute function public.log_audit();
create trigger audit_papers_ins after insert or delete on public.papers for each row execute function public.log_audit();
create trigger audit_papers_upd after update of status, deleted_at on public.papers for each row execute function public.log_audit();

-- ===== Invite-only sign-up: an account can be created only for the owner email or an invited email =====
create function public.handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
declare owner text;
begin
 select value into owner from platform_settings where key = 'owner_email';
 if lower(new.email) <> lower(coalesce(owner, '')) and not exists (
   select 1 from invitations i where lower(i.email) = lower(new.email) and i.accepted_at is null and i.expires_at > now()) then
  raise exception 'This email has not been invited to PaperCraft';
 end if;
 insert into profiles (id, email, full_name, is_super_admin)
 values (new.id, new.email, coalesce(new.raw_user_meta_data ->> 'full_name', ''), lower(new.email) = lower(coalesce(owner, '')));
 return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

-- ===== Functions the app calls =====
create function public.claim_invitations() returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; r record; em text;
begin
 select u.email into em from auth.users u where u.id = auth.uid() and u.email_confirmed_at is not null;
 if em is null then return 0; end if;
 for r in select i.* from invitations i join schools s on s.id = i.school_id
   where lower(i.email) = lower(em) and i.accepted_at is null and i.expires_at > now() and s.status = 'active' loop
  insert into school_members (school_id, user_id, role) values (r.school_id, auth.uid(), r.role)
   on conflict (school_id, user_id) do update set role = excluded.role, status = 'active';
  update invitations set accepted_at = now() where id = r.id;
  insert into audit_logs (actor_id, school_id, action, entity, entity_id) values (auth.uid(), r.school_id, 'invitation.accepted', 'invitations', r.id::text);
  n := n + 1;
 end loop;
 return n;
end $$;

create function public.my_access() returns jsonb language sql stable security definer set search_path = public as $$
 select jsonb_build_object(
  'user_id', auth.uid(), 'is_super_admin', is_super_admin(),
  'disabled', coalesce((select p.disabled from profiles p where p.id = auth.uid()), true),
  'schools', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'address', s.address, 'motto', s.motto,
      'logo_path', s.logo_path, 'role', m.role, 'perms', m.perms))
    from school_members m join schools s on s.id = m.school_id
    where m.user_id = auth.uid() and m.status = 'active' and s.status = 'active'), '[]'::jsonb)) $$;

create function public.create_school(p_name text, p_address text, p_admin_email text) returns uuid language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
 if not is_super_admin() then raise exception 'Only the platform owner can add schools'; end if;
 insert into schools (name, address, created_by) values (p_name, coalesce(p_address, ''), auth.uid()) returning id into sid;
 insert into invitations (school_id, email, role, invited_by) values (sid, lower(trim(p_admin_email)), 'school_admin', auth.uid());
 return sid;
end $$;

create function public.admin_set_school_status(p_school uuid, p_status text) returns void language plpgsql security definer set search_path = public as $$
begin
 if not is_super_admin() then raise exception 'Not allowed'; end if;
 if p_status not in ('active','suspended') then raise exception 'Bad status'; end if;
 update schools set status = p_status where id = p_school;
end $$;

create function public.admin_set_user_disabled(p_user uuid, p_disabled boolean) returns void language plpgsql security definer set search_path = public as $$
begin
 if not is_super_admin() then raise exception 'Not allowed'; end if;
 if p_user = auth.uid() then raise exception 'You cannot disable yourself'; end if;
 update profiles set disabled = p_disabled where id = p_user;
 insert into audit_logs (actor_id, action, entity, entity_id, meta) values (auth.uid(), case when p_disabled then 'user.disabled' else 'user.enabled' end, 'profiles', p_user::text, '{}');
end $$;

-- Called by the AI endpoint with the user's own token: allows the request and counts it.
create function public.ai_gate(lim int default 30) returns boolean language plpgsql security definer set search_path = public as $$
declare sid uuid; ok boolean := false; n int;
begin
 if auth.uid() is null or exists (select 1 from profiles p where p.id = auth.uid() and p.disabled) then return false; end if;
 if is_super_admin() then ok := true;
 else
  select m.school_id into sid from school_members m join schools s on s.id = m.school_id
   where m.user_id = auth.uid() and m.status = 'active' and s.status = 'active'
   and (m.role = 'school_admin' or coalesce((m.perms ->> 'use_ai')::boolean, false)) limit 1;
  ok := sid is not null;
 end if;
 if not ok then return false; end if;
 select count(*) into n from ai_usage where user_id = auth.uid() and created_at > now() - interval '1 hour';
 if n >= lim then return false; end if;
 insert into ai_usage (user_id, school_id) values (auth.uid(), sid);
 return true;
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function public.is_super_admin(), public.is_member(uuid), public.is_school_admin(uuid), public.has_perm(uuid, text),
 public.claim_invitations(), public.my_access(), public.create_school(text, text, text), public.admin_set_school_status(uuid, text),
 public.admin_set_user_disabled(uuid, boolean), public.ai_gate(int) to authenticated;

-- ===== RUN THIS LINE BEFORE ANYONE SIGNS UP (put YOUR email) =====
-- insert into public.platform_settings (key, value) values ('owner_email', 'your-email@example.com');
