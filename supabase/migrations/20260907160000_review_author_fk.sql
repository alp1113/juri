-- A review points at auth.users, which PostgREST cannot join to profiles on
-- its own — so a take could be fetched without the username that gives it a
-- voice. Naming profiles as the author gives the embed a path and states the
-- integrity rule properly: a take belongs to a supporter, not to a bare
-- credential. profiles.id already cascades from auth.users, so a deleted
-- account still takes its takes with it.
alter table public.reviews
  add constraint reviews_author_profile_fkey
  foreign key (user_id) references public.profiles (id) on delete cascade;
