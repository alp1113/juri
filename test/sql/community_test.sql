\set ON_ERROR_STOP on
begin;
create function public.test_assert(ok boolean, message text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'ASSERT: %',message; end if; end; $$;
insert into auth.users(id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-000000000001','one@example.test','{"username":"one"}'),
 ('00000000-0000-0000-0000-000000000002','two@example.test','{"username":"two"}'),
 ('00000000-0000-0000-0000-000000000003','mod@example.test','{"username":"moderator"}');
update public.profiles set supported_club_id='3604';
insert into public.moderators(user_id) values('00000000-0000-0000-0000-000000000003');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
insert into public.reviews(id,user_id,appearance_id,match_id,player_id,club_id,supporter_club_id,genel_puan,body)
 values('10000000-0000-0000-0000-000000000001',auth.uid(),'appearance-test','match-test','player-test','3604','3604',8,'A player verdict');
insert into public.match_reviews(id,user_id,match_id,supporter_club_id,score,body)
 values('20000000-0000-0000-0000-000000000001',auth.uid(),'match-test','3604',8,'A match verdict');
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000002';
insert into public.replies(id,review_id,user_id,supporter_club_id,body)
 values('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001',auth.uid(),'3604','A reply');
insert into public.match_replies(id,match_review_id,user_id,supporter_club_id,body)
 values('40000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',auth.uid(),'3604','A match reply');
insert into public.take_votes(review_id,user_id,value) values('10000000-0000-0000-0000-000000000001',auth.uid(),1);
select public.test_assert((select count(*) from public.activity)=0,'cannot read another account activity');
do $$begin
 begin perform public.moderation_queue(); raise exception 'unprivileged moderator accepted';
 exception when insufficient_privilege then null; end;
 begin update public.activity set actor_id=auth.uid(); raise exception 'activity actor update accepted';
 exception when insufficient_privilege then null; end;
 begin insert into public.poll_votes(match_id,user_id,player_id) values('made-up',auth.uid(),'made-up'); raise exception 'invalid vote accepted';
 exception when raise_exception then if sqlerrm='invalid vote accepted' then raise; end if; end;
end$$;
insert into public.reports(id,reply_id,reporter_id,reason) values('50000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',auth.uid(),'Test report');
insert into public.reports(id,match_review_id,reporter_id,reason) values('50000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001',auth.uid(),'Test report');
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select public.test_assert((select count(*) from public.activity)=3,'reply, match reply and reaction arrive');
update public.activity set read_at=now() where recipient_id=auth.uid();
select public.test_assert((select count(*) from public.activity where read_at is null)=0,'mark read');
set local role anon;
set local request.jwt.claim.sub = '';
select public.test_assert((select count(*) from public.reviews)=1,'guest can browse public opinions');
select public.test_assert((select count(*) from public.match_replies)=1,'guest can browse match replies');
select public.test_assert((select count(*) from public.reports)=0,'guest cannot read reports');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000003';
select public.test_assert(public.is_moderator(),'moderator membership');
select public.test_assert(jsonb_array_length(public.moderation_queue())=2,'queue contains both report types');
select public.resolve_report('50000000-0000-0000-0000-000000000001','hide');
select public.resolve_report('50000000-0000-0000-0000-000000000002','hide');
select public.test_assert(jsonb_array_length(public.moderation_queue())=0,'resolved reports leave queue');
set local role anon;
set local request.jwt.claim.sub = '';
select public.test_assert((select count(*) from public.replies)=0,'moderated reply hidden from guest');
select public.test_assert((select count(*) from public.match_reviews)=0,'moderated match take hidden');
select public.test_assert((select count(*) from public.match_replies)=0,'hidden parent hides replies');
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-000000000001';
select public.test_assert((select count(*) from public.activity)=1,'hidden content removed from activity');
reset role;
select public.test_assert((select count(*) from public.moderation_actions)=2,'actions audited');
rollback;
