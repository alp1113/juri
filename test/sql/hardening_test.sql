\set ON_ERROR_STOP on
begin;
create function public.test_assert(ok boolean, message text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'ASSERT: %',message; end if; end; $$;
insert into auth.users(id,email,encrypted_password,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000001','one@example.test',extensions.crypt('right',extensions.gen_salt('bf',4)),'{"username":"one"}'),
 ('00000000-0000-0000-0000-000000000002','two@example.test','x','{"username":"two"}');
update public.profiles set supported_club_id='3604';
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
do $$ declare bad jsonb; begin
 foreach bad in array array['{"pas":"boom"}','{"pas":99}','{"pas":null}','{"pas":[1]}']::jsonb[] loop
  begin insert into public.reviews(user_id,appearance_id,match_id,player_id,club_id,supporter_club_id,genel_puan,attributes)
    values(auth.uid(),'bad','m','p','3604','3604',8,bad); raise exception 'accepted %',bad;
  exception when check_violation then null; end;
 end loop;
end$$;
insert into public.reviews(id,user_id,appearance_id,match_id,player_id,club_id,supporter_club_id,genel_puan,attributes,body)
 values('10000000-0000-0000-0000-000000000001',auth.uid(),'a','m','p','3604','3604',8,'{"pas":7.5}','Take');
update public.reviews set genel_puan=8 where appearance_id='a';
select public.test_assert((select edited_at is null from public.reviews),'a no-op write is not an edit');
update public.profiles set supported_club_id='3592' where id=auth.uid();
update public.reviews set genel_puan=3 where appearance_id='a';
select public.test_assert((select edited_at is not null and genel_puan=3 and supporter_club_id='3604' from public.reviews),'an old rating stays editable, badge intact');
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
insert into public.replies(review_id,user_id,supporter_club_id,body) values('10000000-0000-0000-0000-000000000001',auth.uid(),'3604','Reply');
insert into public.take_votes(review_id,user_id,value) values('10000000-0000-0000-0000-000000000001',auth.uid(),1);
set local role anon;
set local request.jwt.claim.sub = '';
set local request.headers = '{"cf-connecting-ip":"1.1.1.1"}';
select public.test_assert(public.email_for_login('ONE','right')='one@example.test','right password resolves');
do $$ begin
 for i in 1..10 loop perform public.test_assert(public.email_for_login('one','wrong') is null,'wrong password'); end loop;
 begin perform public.email_for_login('one','right'); raise exception 'not limited';
 exception when sqlstate 'PT429' then null; end;
 begin perform public.delete_account(); raise exception 'guest deletion accepted';
 exception when insufficient_privilege then null; end;
end$$;
set local request.headers = '{"cf-connecting-ip":"2.2.2.2"}';
select public.test_assert(public.email_for_login('one','right') is not null,'owner elsewhere is not locked out');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select public.delete_account();
reset role;
select public.test_assert((select count(*) from auth.users)=1 and (select count(*) from public.profiles)=1,'only the owner is deleted');
select public.test_assert((select count(*) from public.reviews)+(select count(*) from public.replies)+(select count(*) from public.take_votes)+(select coalesce(sum(review_count),0) from public.community_scores)+(select count(*) from public.activity)=0,'their content goes with them');
rollback;
