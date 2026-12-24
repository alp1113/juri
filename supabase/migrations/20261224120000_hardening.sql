-- Hardening after the December review. Additive and safe to run on live data.

-- 1. Attribute scores are written by clients, so the server has to say what
-- one is. A single row holding a word instead of a number used to break the
-- community read for every reader.
create function public.valid_attributes(p jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p) <> 'object' then false else
    (select count(*) <= 40 and coalesce(bool_and(
       char_length(e.key) <= 64
       and case when jsonb_typeof(e.value) = 'number'
                then (e.value #>> '{}')::numeric between 1 and 10
                else false end), true)
     from jsonb_each(p) e) end;
$$;
-- NOT VALID: enforced on every write from now on, without failing the
-- migration over a bad row that is already there. The app skips those.
alter table public.reviews add constraint reviews_attributes_valid
  check (public.valid_attributes(attributes)) not valid;
alter table public.coach_reviews add constraint coach_reviews_attributes_valid
  check (public.valid_attributes(attributes)) not valid;
alter table public.president_reviews add constraint president_reviews_attributes_valid
  check (public.valid_attributes(attributes)) not valid;

-- 2. An update that changes nothing is not an edit. Named to sort after the
-- *_guard triggers, which stamp edited_at unconditionally.
create function public.keep_edited_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  if to_jsonb(new) - 'edited_at' = to_jsonb(old) - 'edited_at' then
    new.edited_at := old.edited_at;
  end if;
  return new;
end;
$$;
create trigger zz_keep_edited_at before update on public.reviews
  for each row execute function public.keep_edited_at();
create trigger zz_keep_edited_at before update on public.match_reviews
  for each row execute function public.keep_edited_at();
create trigger zz_keep_edited_at before update on public.coach_reviews
  for each row execute function public.keep_edited_at();
create trigger zz_keep_edited_at before update on public.president_reviews
  for each row execute function public.keep_edited_at();
create trigger zz_keep_edited_at before update on public.replies
  for each row execute function public.keep_edited_at();

-- 3. Login by username checks a password outside GoTrue, so it needs its own
-- limit. Only failures are counted: 10 per username and address, 50 per
-- username from anywhere, 50 per address, in any fifteen minutes.
create table public.login_failures (
  username text not null,
  ip text not null,
  at timestamptz not null default now()
);
create index login_failures_username on public.login_failures (username, at);
create index login_failures_ip on public.login_failures (ip, at);
alter table public.login_failures enable row level security;
revoke all on public.login_failures from anon, authenticated;

create or replace function public.email_for_login(p_username text, p_password text)
returns text language plpgsql security definer volatile set search_path = '' as $$
declare
  v_headers jsonb := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb;
  -- Cloudflare sets cf-connecting-ip itself; x-forwarded-for is a fallback a
  -- caller can influence, which is why the per-username ceiling exists too.
  v_ip text := left(coalesce(v_headers ->> 'cf-connecting-ip',
    split_part(v_headers ->> 'x-forwarded-for', ',', 1), ''), 64);
  v_username text := left(lower(coalesce(p_username, '')), 64);
  v_email text;
  v_pair integer; v_user integer; v_addr integer;
begin
  delete from public.login_failures where at < now() - interval '15 minutes';
  select count(*) filter (where username = v_username and ip = v_ip),
         count(*) filter (where username = v_username),
         count(*) filter (where ip = v_ip and v_ip <> '')
    into v_pair, v_user, v_addr
    from public.login_failures where username = v_username or ip = v_ip;
  if v_pair >= 10 or v_user >= 50 or v_addr >= 50 then
    raise exception 'too many login attempts' using errcode = 'PT429';
  end if;

  select u.email into v_email
    from public.profiles p join auth.users u on u.id = p.id
   where p.username = v_username
     and u.encrypted_password = extensions.crypt(p_password, u.encrypted_password);
  if v_email is null then
    insert into public.login_failures (username, ip) values (v_username, v_ip);
  end if;
  return v_email;
end;
$$;
revoke all on function public.email_for_login(text, text) from public;
grant execute on function public.email_for_login(text, text) to anon;

-- 4. Account deletion, by its owner only. Everything the account wrote hangs
-- off auth.users or profiles with ON DELETE CASCADE.
create function public.delete_account() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;
revoke all on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
