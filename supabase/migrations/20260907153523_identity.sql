-- Supporter identity.
--
-- Auth is email + password underneath, because a password reset needs a real
-- inbox and the alternative is resetting friends' accounts by hand. The
-- username is what the app shows and what people type to log in; the RPC at
-- the bottom of this file turns one into the other without ever handing an
-- email to an unauthenticated caller.

create extension if not exists pgcrypto with schema extensions;

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null,
  supported_club_id text,
  club_changed_at timestamptz,
  created_at timestamptz not null default now(),

  -- ASCII only, deliberately. Turkish casing is locale-dependent — 'İ' lowers
  -- to 'i̇' under a Turkish locale and 'İ' under an invariant one — so a
  -- username set with Turkish letters could resolve differently depending on
  -- who is asking. Mixed scripts also make impersonation trivial in a product
  -- whose whole premise is which stand somebody is speaking from.
  constraint profiles_username_shape check (username ~ '^[a-z0-9_]{3,20}$')
);

create unique index profiles_username_key on public.profiles (username);
create index profiles_club_idx on public.profiles (supported_club_id);

comment on column public.profiles.supported_club_id is
  'Null until the reader picks a club. The app routes a null straight to '
  'onboarding, so an account always reaches the feed with an identity.';

-- Every auth user gets exactly one profile, carrying the username chosen at
-- signup. An absent or malformed username fails the check constraint and the
-- signup rolls back: no account may exist without one.
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, username)
  values (new.id, lower(coalesce(new.raw_user_meta_data ->> 'username', '')));
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Records when the supporter identity last moved. The brief wants club
-- changes restricted rather than casual; the column is here from the start so
-- a cooldown is a policy change and not a migration.
create function public.touch_club_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.supported_club_id is distinct from old.supported_club_id then
    new.club_changed_at := now();
  end if;
  return new;
end;
$$;

create trigger profiles_club_change
  before update on public.profiles
  for each row execute function public.touch_club_change();

-- Signup can ask whether a name is free. This leaks nothing a signup form
-- does not leak by existing.
create function public.username_available(p_username text)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select p_username ~ '^[a-z0-9_]{3,20}$'
     and not exists (
       select 1 from public.profiles where username = lower(p_username)
     );
$$;

-- Login by username.
--
-- The email comes back only when the password already matched, so usernames
-- cannot be walked to harvest addresses — the obvious version of this RPC,
-- which returns the email for any username, is an email-harvesting endpoint
-- with extra steps. The client then calls signInWithPassword with what it got.
create function public.email_for_login(p_username text, p_password text)
returns text
language plpgsql
security definer
stable
set search_path = ''
as $$
declare
  v_email text;
begin
  select u.email
    into v_email
    from public.profiles p
    join auth.users u on u.id = p.id
   where p.username = lower(p_username)
     and u.encrypted_password = extensions.crypt(p_password, u.encrypted_password);
  return v_email;
end;
$$;

revoke all on function public.username_available(text) from public;
revoke all on function public.email_for_login(text, text) from public;
grant execute on function public.username_available(text) to anon, authenticated;
grant execute on function public.email_for_login(text, text) to anon;
