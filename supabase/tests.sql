-- Self-check for the security rules. Run in Supabase > SQL Editor AFTER schema.sql. It changes nothing (ends with ROLLBACK).
-- A failed check stops with an error message; if you reach "ALL CHECKS PASSED", the rules behave as designed.
begin;
insert into public.platform_settings values ('owner_email', 'owner@test.local') on conflict (key) do update set value = excluded.value;
do $$
declare owner uuid := gen_random_uuid(); ta uuid := gen_random_uuid(); tb uuid := gen_random_uuid(); stranger uuid := gen_random_uuid();
 sa uuid; sb uuid; n int; pa uuid;
begin
 -- 1. only the owner and invited emails can create accounts
 begin
  insert into auth.users (id, email, email_confirmed_at) values (stranger, 'stranger@test.local', now());
  raise exception 'CHECK 1 FAILED: uninvited email could sign up';
 exception when others then if sqlerrm like 'CHECK%' then raise; end if; end;
 insert into auth.users (id, email, email_confirmed_at) values (owner, 'owner@test.local', now());
 if not (select is_super_admin from profiles where id = owner) then raise exception 'CHECK 2 FAILED: owner is not super admin'; end if;

 -- 3. owner adds two schools, each with an invited admin
 perform set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated')::text, true);
 set local role authenticated;
 sa := create_school('School A', 'Faisalabad', 'ta@test.local');
 sb := create_school('School B', 'Lahore', 'tb@test.local');
 reset role;
 insert into auth.users (id, email, email_confirmed_at) values (ta, 'ta@test.local', now()), (tb, 'tb@test.local', now());
 perform set_config('request.jwt.claims', json_build_object('sub', ta, 'role', 'authenticated')::text, true);
 set local role authenticated;
 if claim_invitations() <> 1 then raise exception 'CHECK 4 FAILED: invitation not claimed'; end if;
 insert into papers (owner_id, school_id, data) values (ta, sa, '{"x":1}');
 reset role;
 perform set_config('request.jwt.claims', json_build_object('sub', tb, 'role', 'authenticated')::text, true);
 set local role authenticated;
 perform claim_invitations();
 -- 5. School B cannot see School A's data, schools, members or audit log
 select count(*) into n from papers; if n <> 0 then raise exception 'CHECK 5 FAILED: cross-school paper leak'; end if;
 select count(*) into n from schools where id = sa; if n <> 0 then raise exception 'CHECK 5b FAILED: school leak'; end if;
 select count(*) into n from school_members where school_id = sa; if n <> 0 then raise exception 'CHECK 5c FAILED: member leak'; end if;
 select count(*) into n from audit_logs where school_id = sa; if n <> 0 then raise exception 'CHECK 5d FAILED: audit leak'; end if;
 begin insert into papers (owner_id, school_id, data) values (tb, sa, '{}'); raise exception 'CHECK 6 FAILED: wrote into another school';
 exception when insufficient_privilege or check_violation then null; end;
 begin insert into schools (name) values ('Fake School'); raise exception 'CHECK 7 FAILED: non-owner created a school';
 exception when insufficient_privilege or check_violation then null; end;
 begin update audit_logs set action = 'x'; raise exception 'CHECK 8 FAILED: audit log editable';
 exception when insufficient_privilege then null; end;
 reset role;
 -- 9. the owner can see everything; a suspended school locks its members out
 perform set_config('request.jwt.claims', json_build_object('sub', owner, 'role', 'authenticated')::text, true);
 set local role authenticated;
 select count(*) into n from papers; if n <> 1 then raise exception 'CHECK 9 FAILED: owner cannot see papers'; end if;
 perform admin_set_school_status(sa, 'suspended');
 reset role;
 perform set_config('request.jwt.claims', json_build_object('sub', ta, 'role', 'authenticated')::text, true);
 set local role authenticated;
 select count(*) into n from papers; if n <> 0 then raise exception 'CHECK 10 FAILED: suspended school still has access'; end if;
 if ai_gate(30) then raise exception 'CHECK 11 FAILED: suspended school can use AI'; end if;
 reset role;
 raise notice 'ALL CHECKS PASSED';
end $$;
rollback;
