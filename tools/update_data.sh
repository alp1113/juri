#!/usr/bin/env bash
# Refreshes the season after a round: fixtures, lineups, table, poll voters.
#
#   tools/update_data.sh
#
# Changes local files only. Publishing stays two deliberate steps, printed at
# the end. Finished matches are cached, so a weekly run asks for that week.
set -euo pipefail
cd "$(dirname "$0")/.."

NEW="$(mktemp -d)"
trap 'rm -rf "$NEW"' EXIT
.venv/bin/python tool/scrape_mackolik_matches.py --out "$NEW/matches.json"

# A partial answer from the source must never replace a good season.
python3 - "$NEW/matches.json" data/matches.json <<'PY'
import json, sys
new, old = (json.load(open(p)) for p in sys.argv[1:3])
done = lambda d: {m["id"] for m in d["matches"] if m["status"] == "finished"}
lost = done(old) - done(new)
if lost:
    sys.exit(f"refusing: {len(lost)} finished matches disappeared: {sorted(lost)[:5]}")
if len(new["standings"]) != len(old["standings"]):
    sys.exit("refusing: the league table changed size")
print(f"finished matches: {len(done(old))} -> {len(done(new))}")
PY
cp "$NEW/matches.json" data/matches.json

SEED="supabase/migrations/$(date -u +%Y%m%d%H%M%S)_poll_candidates.sql"
python3 tools/seed_poll_candidates.py > "$SEED"

flutter test
echo
echo "Data is current. To publish it:"
echo "  supabase db push          # registers $SEED"
echo "  CONTACT_EMAIL=... tools/deploy_web.sh <git-remote-url> juri"
