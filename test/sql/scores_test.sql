\set ON_ERROR_STOP on
begin;
create function public.test_assert(ok boolean, message text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'ASSERT: %',message; end if; end; $$;
create function public.score(k text, s text, p text) returns public.community_scores language sql as $$
  select c from public.community_scores c where kind=k and subject_id=s and population=p $$;
insert into auth.users(id,email,raw_user_meta_data)
 select ('00000000-0000-0000-0000-00000000000'||n)::uuid, n||'@x', jsonb_build_object('username','user'||n) from generate_series(1,4) n;
update public.profiles set supported_club_id = case when username in ('user1','user2') then '3604' else '3592' end;
alter table public.reviews drop constraint reviews_attributes_valid;
insert into public.reviews(user_id,appearance_id,match_id,player_id,club_id,supporter_club_id,genel_puan,attributes)
 select id,'a','m','p','3604',supported_club_id, case username when 'user1' then 9 when 'user2' then 8 when 'user3' then 2 else 5 end,
  case username when 'user1' then '{"pas":8}' when 'user2' then '{"pas":7.5,"sut":6}' when 'user3' then '{"pas":"junk","sut":99}' else '{}' end::jsonb
 from public.profiles;
select public.test_assert((r).review_count=4 and (r).score_sum=24 and (r).distribution='{1,0,1,1,1}' and (r).attributes='{"pas":[2,15.5],"sut":[1,6]}','everybody, junk ignored') from (select public.score('appearance','a','') r) x;
select public.test_assert((public.score('appearance','a','3604')).score_sum=17,'own stand');
select public.test_assert(public.score('appearance','a','3592') is null,'other stands are not kept for a player');
insert into public.match_reviews(user_id,match_id,supporter_club_id,score) select id,'m',supported_club_id,7 from public.profiles;
select public.test_assert((select count(*)=3 from public.community_scores where kind='match'),'a match keeps every stand');
create temp table stamp as select max(updated_at) at from public.community_scores;
select set_config('juri.internal_write','on',true);
update public.reviews set like_count=5;
select public.test_assert((select max(updated_at) from public.community_scores)=(select at from stamp),'votes do not recompute scores');
update public.reviews set hidden=true where genel_puan=9;
select public.test_assert((public.score('appearance','a','')).score_sum=15,'hidden ratings drop out');
delete from auth.users where email in ('1@x','2@x');
select public.test_assert((public.score('appearance','a','3604')).review_count=0 and (public.score('appearance','a','3604')).updated_at>(select at from stamp),'an emptied stand reads zero, and as changed');
set local role anon;
select public.test_assert((select count(*)>0 from public.community_scores),'guests can read scores');
do $$ begin
 begin update public.community_scores set score_sum=99; raise exception 'write accepted'; exception when insufficient_privilege then null; end;
 begin perform public.refresh_community_score('match','m'); raise exception 'refresh accepted'; exception when insufficient_privilege then null; end;
 begin perform 1 from public.all_ratings; raise exception 'view readable'; exception when insufficient_privilege then null; end;
end $$;
rollback;
