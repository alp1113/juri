#!/usr/bin/env bash
# Applies every migration to a throwaway local Postgres and runs the SQL tests.
# Touches nothing outside a temporary folder.
#   test/sql/run.sh            (PGBIN=... if Postgres is somewhere else)
set -euo pipefail
R="$(cd "$(dirname "$0")/../.." && pwd)"
B="${PGBIN:-/opt/homebrew/opt/postgresql@15/bin}"
export LC_ALL=C
T="$(mktemp -d /tmp/juri-sql.XXXX)"
trap '"$B/pg_ctl" -D "$T/d" -m immediate stop >/dev/null 2>&1; rm -rf "$T"' EXIT
"$B/initdb" -D "$T/d" -U postgres -A trust >/dev/null
"$B/pg_ctl" -D "$T/d" -o "-k $T -c listen_addresses='' -c fsync=off" -l "$T/log" -w start >/dev/null
q() { "$B/psql" -h "$T" -U postgres -qAt -v ON_ERROR_STOP=1 "$@"; }
q -f "$R/test/sql/bootstrap.sql"
for f in "$R"/supabase/migrations/*.sql; do q -f "$f"; done
for t in community hardening scores; do q -f "$R/test/sql/${t}_test.sql" >/dev/null; echo "$t: pass"; done

# Forty people rate one match at the same moment; nobody may be lost.
q -c "insert into auth.users(id,raw_user_meta_data) select gen_random_uuid(), jsonb_build_object('username','fan'||n) from generate_series(1,40) n; update public.profiles set supported_club_id='3604';"
for n in $(seq 40); do
  q -c "insert into public.match_reviews(user_id,match_id,supporter_club_id,score) select id,'derby','3604',7 from public.profiles where username='fan$n'" &
done
wait
[ "$(q -c "select review_count from public.community_scores where subject_id='derby' and population=''")" = 40 ] && echo "concurrency: pass" || { echo "concurrency: FAIL"; exit 1; }

if [ "${1:-}" = "--size" ]; then
  # What a launch downloads: 200 matches rated by 2,000 people.
  q -c "insert into auth.users(id,raw_user_meta_data) select gen_random_uuid(), jsonb_build_object('username','crowd'||n) from generate_series(1,2000) n; update public.profiles set supported_club_id=(array['3604','3592','3590'])[1+floor(random()*3)::int];
   alter table public.reviews disable trigger community_score;
   insert into public.reviews(user_id,appearance_id,match_id,player_id,club_id,supporter_club_id,genel_puan,attributes) select id,'a'||a,'m','p','3604',supported_club_id,7,'{\"pas\":7,\"sut\":6,\"oyun_gorusu\":8,\"caba\":7}' from public.profiles, generate_series(1,100) a;
   select count(public.refresh_community_score('appearance','a'||a)) from generate_series(1,100) a" >/dev/null
  q -c "select 'ratings: '||count(*)||' rows, '||pg_size_pretty(sum(length(to_jsonb(r)::text))) from public.reviews r; select 'totals:  '||count(*)||' rows, '||pg_size_pretty(sum(length(to_jsonb(c)::text))) from public.community_scores c where kind='appearance'"
fi
