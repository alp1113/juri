"""Süper Lig live scores and lineups from Mackolik's public feeds."""

from __future__ import annotations

import json
import re
import time
import unicodedata
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

import requests

LIVEDATA_URL = "https://vd.mackolik.com/livedata"
MATCH_URL = "https://arsiv.mackolik.com/Match/Default.aspx"
MATCH_DATA_URL = "https://arsiv.mackolik.com/Match/MatchData.aspx"
STANDINGS_URL = "https://arsiv.mackolik.com/Standings/Data/LiveStandingData.aspx"
ISTANBUL = ZoneInfo("Europe/Istanbul")
COMPETITION = "Süper Lig"
COUNTRY = "Türkiye"
SEASON_DISPLAY = "2026–2027"

DEFAULT_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
    ),
    "Accept": "*/*",
    "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.8",
}

CLUB_ALIASES = {
    "galatasaray": "3604",
    "besiktas": "3590",
    "fenerbahce": "3592",
    "trabzonspor": "3596",
    "genclerbirligi": "3606",
    "amed": "3678",
    "amed sk": "3678",
    "kocaelispor": "132",
    "caykur rizespor": "3631",
    "rizespor": "3631",
    "kasimpasa": "39",
    "istanbul basaksehir": "3665",
    "basaksehir": "3665",
    "basaksehir fk": "3665",
    "samsunspor": "3597",
    "alanyaspor": "51",
    "corendon alanyaspor": "51",
    "gaziantep": "3672",
    "gaziantep fk": "3672",
    "erzurumspor": "4123",
    "erzurumspor fk": "4123",
    "eyupspor": "3610",
    "goztepe": "3688",
    "corum": "3199",
    "corum fk": "3199",
    "arca corum fk": "3199",
    "konyaspor": "3600",
    "tumosan konyaspor": "3600",
}

_JS_LIST = re.compile(r"(homePlayerList|awayPlayerList)\s*=\s*(\[.*?\]);", re.S)


class MackolikClient:
    def __init__(self, delay: float = 1.0, timeout: int = 60, retries: int = 5) -> None:
        self.delay = delay
        self.timeout = timeout
        self.retries = retries
        self.session = requests.Session()
        self.session.headers.update(DEFAULT_HEADERS)
        self._last_request_at = 0.0

    def livedata(self, day: date) -> dict[str, Any]:
        payload = self._request(
            LIVEDATA_URL,
            params={"date": day.strftime("%d/%m/%Y")},
        ).json()
        if not isinstance(payload, dict):
            raise RuntimeError(f"Unexpected livedata payload for {day}")
        return payload

    def settled_livedata(self, day: date, cache: Path) -> dict[str, Any]:
        """One day's league rows, asked for until nothing on it can change.

        A day with a postponed or unfinished match is never kept, so the
        fixture is still picked up when it is finally played or moved."""
        held = cache / f"day-{day.isoformat()}.json"
        if held.exists():
            return json.loads(held.read_text(encoding="utf-8"))
        payload = self.livedata(day)
        rows = [r for r in payload.get("m") or [] if isinstance(r, list) and league_of(r)]
        if (date.today() - day).days >= 3 and all(status_of(r[6]) == "finished" for r in rows):
            cache.mkdir(parents=True, exist_ok=True)
            held.write_text(json.dumps({"m": rows}, ensure_ascii=False), encoding="utf-8")
        return {"m": rows}

    def match_html(self, match_id: int) -> str:
        response = self._request(MATCH_URL, params={"id": match_id})
        return response.content.decode("utf-8", errors="replace")

    def standings(self, season_id: int) -> list[Any]:
        payload = self._request(STANDINGS_URL, params={"id": season_id}).json()
        if not isinstance(payload, list):
            raise RuntimeError(f"Unexpected standings payload for {season_id}")
        return payload

    def match_detail(self, match_id: int) -> dict[str, Any]:
        response = self._request(
            MATCH_DATA_URL,
            params={"t": "dtl", "id": match_id, "s": 0},
        )
        payload = response.json()
        if not isinstance(payload, dict):
            raise RuntimeError(f"Unexpected match detail for {match_id}")
        return payload

    def settled_match_detail(self, match_id: int, day: date, cache: Path) -> dict[str, Any]:
        """A match's detail, asked for once. Lineups and events stop being
        corrected within a few days, so only older matches are kept."""
        held = cache / f"{match_id}.json"
        if held.exists():
            return json.loads(held.read_text(encoding="utf-8"))
        detail = self.match_detail(match_id)
        # An empty lineup is a match not played yet or not filled in yet.
        if (date.today() - day).days >= 3 and detail.get("h") and detail.get("a"):
            cache.mkdir(parents=True, exist_ok=True)
            held.write_text(json.dumps(detail, ensure_ascii=False), encoding="utf-8")
        return detail

    def settled_pitch(self, match_id: int, day: date, cache: Path) -> dict[str, Any]:
        """Where each side's players stood, by Mackolik id, asked for once.

        Only the drawing is decoration, so a page that cannot be read costs
        that match its pitch and never the run."""
        held = cache / f"{match_id}-pitch.json"
        if held.exists():
            return json.loads(held.read_text(encoding="utf-8"))
        try:
            home, away = parse_lineups(self.match_html(match_id))
        except (RuntimeError, ValueError) as exc:
            print(f"  no pitch positions for {match_id}: {exc}", flush=True)
            return {}
        pitch = {"h": home, "a": away}
        if (date.today() - day).days >= 3 and home and away:
            cache.mkdir(parents=True, exist_ok=True)
            held.write_text(json.dumps(pitch, ensure_ascii=False), encoding="utf-8")
        return pitch

    def _request(self, url: str, **kwargs: Any) -> requests.Response:
        last_error: Exception | None = None
        for attempt in range(1, self.retries + 1):
            self._throttle()
            try:
                response = self.session.get(url, timeout=self.timeout, **kwargs)
                if response.status_code in {429, 500, 502, 503, 504}:
                    raise requests.HTTPError(
                        f"{response.status_code} for {url}",
                        response=response,
                    )
                response.raise_for_status()
                return response
            except (requests.RequestException, OSError) as exc:
                last_error = exc
                limited = getattr(getattr(exc, "response", None), "status_code", None) == 429
                if limited:
                    # Told to slow down, so slow down: for as long as asked,
                    # or a minute more each time, and go gentler afterwards.
                    asked = exc.response.headers.get("retry-after", "")
                    time.sleep(int(asked) if asked.isdigit() else 60.0 * attempt)
                    self.delay = min(self.delay * 1.5, 10.0)
                else:
                    time.sleep(min(3.0 * attempt, 20.0))
        raise RuntimeError(f"GET {url} failed after {self.retries} tries") from last_error

    def _throttle(self) -> None:
        if self.delay <= 0:
            return
        wait = self._last_request_at + self.delay - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        self._last_request_at = time.monotonic()


def normalize_name(value: str) -> str:
    folded = value.replace("İ", "i").replace("I", "i")
    folded = unicodedata.normalize("NFKD", folded)
    folded = "".join(ch for ch in folded if not unicodedata.combining(ch))
    folded = folded.lower()
    for src, dst in {
        "ı": "i",
        "ş": "s",
        "ğ": "g",
        "ü": "u",
        "ö": "o",
        "ç": "c",
        "æ": "ae",
        "œ": "oe",
        "ß": "ss",
    }.items():
        folded = folded.replace(src, dst)
    folded = re.sub(r"[^a-z0-9]+", " ", folded)
    return re.sub(r"\s+", " ", folded).strip()


def club_key(name: str) -> str:
    key = normalize_name(name)
    for suffix in (" a s", " fk", " sk", " as"):
        if key.endswith(suffix):
            key = key[: -len(suffix)].strip()
    return key


def league_of(row: list[Any]) -> list[Any] | None:
    for item in row:
        if (
            isinstance(item, list)
            and len(item) >= 4
            and item[1] == COUNTRY
            and item[3] == COMPETITION
        ):
            return item
    return None


def status_of(raw: Any) -> str:
    text = "" if raw is None else str(raw).strip()
    upper = text.upper()
    if upper in {"MS", "FT", "BİTTİ", "BITTI"}:
        return "finished"
    if upper in {"ERTELENDI", "ERTELENDİ", "ERT.", "ERT"}:
        return "postponed"
    if not text or re.fullmatch(r"\d{1,2}:\d{2}", text):
        return "upcoming"
    return "finished"


def parse_kickoff(day: date, clock: str) -> str:
    hours, minutes = (int(part) for part in clock.split(":", 1))
    local = datetime(day.year, day.month, day.day, hours, minutes, tzinfo=ISTANBUL)
    return local.isoformat()


def parse_lineups(html: str) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    found = {name: payload for name, payload in _JS_LIST.findall(html)}
    return _js_objects(found.get("homePlayerList")), _js_objects(found.get("awayPlayerList"))


def _js_objects(raw: str | None) -> list[dict[str, Any]]:
    if not raw:
        return []
    normalized = re.sub(r"([{\s,])([A-Za-z_][A-Za-z0-9_]*)\s*:", r'\1"\2":', raw)
    normalized = normalized.replace("'", '"')
    data = json.loads(normalized)
    return [item for item in data if isinstance(item, dict)]


def is_starter(player: dict[str, Any]) -> bool:
    try:
        x = int(player.get("x") or 0)
        y = int(player.get("y") or 0)
    except (TypeError, ValueError):
        return False
    return x > 0 and 0 < y < 100


def build_club_index(app: dict[str, Any]) -> dict[str, str]:
    index = dict(CLUB_ALIASES)
    for club in app.get("clubs", []):
        cid = str(club["id"])
        for field in (club.get("display_name"), club.get("name"), club.get("short_name")):
            if field:
                index.setdefault(club_key(str(field)), cid)
    return index


def resolve_club(name: str, index: dict[str, str]) -> str:
    key = club_key(name)
    if key in index:
        return index[key]
    for alias, cid in index.items():
        if key == alias or key in alias or alias in key:
            return cid
    raise RuntimeError(f"Unmapped Mackolik club: {name}")


def build_player_index(app: dict[str, Any]) -> dict[str, list[dict[str, Any]]]:
    by_club: dict[str, list[dict[str, Any]]] = {}
    for player in app.get("players", []):
        by_club.setdefault(str(player["club_id"]), []).append(player)
    return by_club


def resolve_player(
    name: str,
    club_id: str,
    by_club: dict[str, list[dict[str, Any]]],
) -> dict[str, Any] | None:
    wanted = normalize_name(name)
    if not wanted:
        return None
    roster = by_club.get(club_id, [])
    exact: list[dict[str, Any]] = []
    last_hits: list[dict[str, Any]] = []
    wanted_last = wanted.split()[-1]
    for player in roster:
        names = [
            normalize_name(str(player.get(field) or ""))
            for field in ("display_name", "official_name", "name")
        ]
        names = [item for item in names if item]
        if wanted in names or any(_name_match(wanted, item) for item in names):
            exact.append(player)
        elif any(item.split()[-1] == wanted_last for item in names):
            last_hits.append(player)
    if len(exact) == 1:
        return exact[0]
    if len(exact) > 1:
        return exact[0]
    if len(last_hits) == 1:
        return last_hits[0]
    return None


def _name_match(left: str, right: str) -> bool:
    if left == right:
        return True
    left_tokens = left.split()
    right_tokens = right.split()
    if left_tokens[-1] == right_tokens[-1] and (
        set(left_tokens) <= set(right_tokens) or set(right_tokens) <= set(left_tokens)
    ):
        return True
    compact = lambda tokens: " ".join(tokens[-2:]) if len(tokens) >= 2 else tokens[-1]
    return compact(left_tokens) == compact(right_tokens)


def template_for(player: dict[str, Any] | None) -> str:
    if player and player.get("position_group") == "GK":
        return "goalkeeper.v1"
    return "outfield.v1"


def appearance_from(
    match_id: str,
    club_id: str,
    player: dict[str, Any],
    *,
    role: str,
    minutes: int | None,
) -> dict[str, Any]:
    return {
        "id": f"a-{match_id}-{player['id']}",
        "matchId": match_id,
        "playerId": str(player["id"]),
        "clubId": club_id,
        "role": role,
        "minutes": minutes,
        "minutesUnresolved": minutes is None,
        "template": template_for(player),
        "verified": True,
        "positionNote": None,
    }


# Mackolik files every substitution as an event of kind 4, shaped
#   [side, minute, incomingId, incomingName, 4, {"d": outgoingId, "sub": name}]
# so the player coming on is the row subject and the one making way sits in
# the detail map. Both identifiers are Mackolik's own, which is what the
# team-sheet rows are keyed by, so the pairing never goes through name
# matching.
SUBSTITUTION = 4
RED_CARD = 3


def parse_substitutions(
    raw_events: list[Any],
) -> tuple[dict[str, int], dict[str, int]]:
    """Minute each player entered and left, keyed by Mackolik player id."""
    came_on: dict[str, int] = {}
    went_off: dict[str, int] = {}
    for row in raw_events:
        if not isinstance(row, list) or len(row) < 5:
            continue
        try:
            minute = int(row[1] or 0)
            kind = int(row[4])
        except (TypeError, ValueError):
            continue
        extra = row[5] if len(row) > 5 and isinstance(row[5], dict) else {}
        if kind == SUBSTITUTION:
            incoming = str(row[2] or "")
            outgoing = str(extra.get("d") or "")
            # Keep the earliest entry and the earliest exit: a player can only
            # come on once, but a feed correction can repeat the row.
            if incoming and incoming not in came_on:
                came_on[incoming] = minute
            if outgoing and outgoing not in went_off:
                went_off[outgoing] = minute
        elif kind == RED_CARD:
            # A sending-off ends that player's match as surely as a swap does.
            dismissed = str(row[2] or "")
            if dismissed and dismissed not in went_off:
                went_off[dismissed] = minute
    return came_on, went_off


def match_length(detail: dict[str, Any], raw_events: list[Any]) -> int:
    """Regulation length in minutes, stretched only for extra time.

    Mackolik reports 90 for a normal fixture and 120 once extra time is
    played; stoppage is never published, so a player who saw only added time
    is credited with a single minute rather than none.
    """
    reported = 0
    clock = (detail.get("d") or {}).get("time")
    try:
        reported = int(clock or 0)
    except (TypeError, ValueError):
        reported = 0
    latest = 0
    for row in raw_events:
        if isinstance(row, list) and len(row) >= 2:
            try:
                latest = max(latest, int(row[1] or 0))
            except (TypeError, ValueError):
                continue
    return max(90, reported, latest)


def parse_match_events(
    raw_events: list[Any],
    *,
    home_id: str,
    away_id: str,
    resolve: Any,
) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    for row in raw_events:
        if not isinstance(row, list) or len(row) < 5:
            continue
        side = int(row[0])
        minute = int(row[1] or 0)
        name = str(row[3] or "")
        kind = int(row[4])
        extra = row[5] if len(row) > 5 and isinstance(row[5], dict) else {}
        scored_for = home_id if side == 1 else away_id
        other = away_id if side == 1 else home_id
        detail = extra.get("d")
        own_goal = kind == 1 and detail == 3
        player = resolve(name, other if own_goal else scored_for) or resolve(
            name, scored_for if own_goal else other
        )
        if player is None:
            continue
        player_id = str(player["id"])
        club_id = str(player.get("club_id") or scored_for)
        if kind == 1:
            if own_goal:
                events.append(_event(minute, "own_goal", player_id, club_id))
                continue
            goal: dict[str, Any] = _event(
                minute,
                "goal",
                player_id,
                club_id,
                detail="penalty" if detail == 2 else None,
            )
            assist_name = str(extra.get("astName") or "")
            if assist_name:
                assist = resolve(assist_name, club_id)
                if assist is not None:
                    assist_id = str(assist["id"])
                    goal["assistPlayerId"] = assist_id
                    events.append(
                        _event(minute, "assist", assist_id, club_id)
                    )
            events.append(goal)
        elif kind == 2:
            events.append(_event(minute, "yellow", player_id, club_id))
        elif kind == 3:
            events.append(
                _event(
                    minute,
                    "red",
                    player_id,
                    club_id,
                    detail="second_yellow" if extra.get("d") == 1 else None,
                )
            )
    events.sort(key=lambda item: (item["minute"], item["type"]))
    return events


def _event(
    minute: int,
    type_name: str,
    player_id: str,
    club_id: str,
    *,
    detail: str | None = None,
    assist_player_id: str | None = None,
) -> dict[str, Any]:
    item = {
        "minute": minute,
        "type": type_name,
        "playerId": player_id,
        "clubId": club_id,
    }
    if detail:
        item["detail"] = detail
    if assist_player_id:
        item["assistPlayerId"] = assist_player_id
    return item


STARTING_XI = 11


def appearances_from_detail(
    rows: list[Any],
    *,
    match_id: str,
    club_id: str,
    resolve: Any,
    unmapped: list[dict[str, str]],
    came_on: dict[str, int] | None = None,
    went_off: dict[str, int] | None = None,
    full_time: int = 90,
) -> list[dict[str, Any]]:
    """Turn one team sheet into appearances with roles and minutes resolved.

    The detail rows are ``[mackolikId, name, shirt]`` with the starting eleven
    first and the bench behind it. Crossing them with the substitution events
    is what separates a substitute who actually played from one who watched:
    without it every bench name looks identical to the app.
    """
    came_on = came_on or {}
    went_off = went_off or {}
    appearances: list[dict[str, Any]] = []
    for index, row in enumerate(rows):
        if not isinstance(row, list) or len(row) < 2:
            continue
        source_id = str(row[0] or "")
        name = str(row[1] or "")
        player = resolve(name, club_id)
        if player is None:
            unmapped.append({"matchId": match_id, "clubId": club_id, "name": name})
            continue
        entered = came_on.get(source_id)
        left = went_off.get(source_id)
        if index < STARTING_XI:
            role = "starter"
            minutes = left if left is not None else full_time
        elif entered is not None:
            role = "substitute"
            # Substituted substitutes and second-half red cards both end early.
            exit_at = left if left is not None and left > entered else full_time
            # Coming on in stoppage still counts as having played.
            minutes = max(1, exit_at - entered)
        else:
            role = "unusedSubstitute"
            minutes = 0
        appearances.append(
            appearance_from(match_id, club_id, player, role=role, minutes=minutes)
        )
    return appearances


def lineup_from_pitch(
    rows: list[Any],
    pitch: list[dict[str, Any]],
    *,
    club_id: str,
    is_home: bool,
    resolve: Any,
    raw_events: list[Any],
) -> list[dict[str, Any]]:
    """A starting eleven with shirt numbers and places on the pitch.

    ``x`` is depth from the side's own goal and ``y`` runs from its own left
    to its own right. The source draws the two sides facing each other, so the
    visitors' ``y`` is turned round here. Unless all eleven are placed the side
    gets nothing: a formation with a hole in it would be a wrong one.
    """
    placed = {str(p.get("id")): p for p in pitch if is_starter(p)}
    subbed_off = {
        str(row[5].get("d") or "")
        for row in raw_events
        if isinstance(row, list)
        and len(row) > 5
        and str(row[4]) == str(SUBSTITUTION)
        and isinstance(row[5], dict)
    }
    lineup: list[dict[str, Any]] = []
    for row in rows[:STARTING_XI]:
        if not isinstance(row, list) or len(row) < 2:
            return []
        spot = placed.get(str(row[0]))
        if spot is None:
            return []
        player = resolve(str(row[1]), club_id)
        y = int(spot["y"])
        lineup.append(
            {
                "clubId": club_id,
                "playerId": str(player["id"]) if player else None,
                "name": str(row[1]),
                "shirt": int(spot["shirt"]) if spot.get("shirt") else None,
                "x": int(spot["x"]),
                "y": y if is_home else 100 - y,
                "subbedOff": str(row[0]) in subbed_off,
            }
        )
    return lineup if len(lineup) == STARTING_XI else []


# The live table splits every column into a home and an away figure, in pairs:
#   [teamId, ?, playedH, playedA, wonH, wonA, drawnH, drawnA, lostH, lostA,
#    gfH, gfA, gaH, gaA, pointsH, pointsA, ?, ?, "", rank, rank]
# Summing each pair reproduces the published table exactly, deductions included,
# which is why this is preferred over arithmetic on the fixtures.
_STANDING_PAIRS = {
    "played": (2, 3),
    "won": (4, 5),
    "drawn": (6, 7),
    "lost": (8, 9),
    "goals_for": (10, 11),
    "goals_against": (12, 13),
    "points": (14, 15),
}


def standings_from_table(
    rows: list[Any],
    *,
    season: str,
    team_ids: dict[int, str],
    unmapped: list[int] | None = None,
) -> list[dict[str, Any]]:
    """The published league table, keyed onto our own club ids."""
    table: list[dict[str, Any]] = []
    for row in rows:
        if not isinstance(row, list) or len(row) < 16:
            continue
        try:
            club_id = team_ids[int(row[0])]
        except (KeyError, TypeError, ValueError):
            if unmapped is not None and isinstance(row[0], int):
                unmapped.append(row[0])
            continue
        entry: dict[str, Any] = {"club_id": club_id, "season": season}
        for field, (home, away) in _STANDING_PAIRS.items():
            entry[field] = int(row[home] or 0) + int(row[away] or 0)
        entry["goal_diff"] = entry["goals_for"] - entry["goals_against"]
        table.append(entry)
    table.sort(
        key=lambda r: (-r["points"], -r["goal_diff"], -r["goals_for"], r["club_id"])
    )
    for position, entry in enumerate(table, start=1):
        entry["rank"] = position
    return table


def standings_from_matches(
    matches: list[dict[str, Any]], *, season: str
) -> list[dict[str, Any]]:
    """The same table computed from the fixtures, used only as a cross-check."""
    tally: dict[str, dict[str, Any]] = {}
    for match in matches:
        if match["status"] != "finished":
            continue
        home_goals, away_goals = match["homeGoals"], match["awayGoals"]
        if home_goals is None or away_goals is None:
            continue
        sides = (
            (match["homeClubId"], home_goals, away_goals),
            (match["awayClubId"], away_goals, home_goals),
        )
        for club_id, scored, conceded in sides:
            row = tally.setdefault(
                club_id,
                {
                    "club_id": club_id,
                    "season": season,
                    "played": 0,
                    "won": 0,
                    "drawn": 0,
                    "lost": 0,
                    "goals_for": 0,
                    "goals_against": 0,
                    "points": 0,
                },
            )
            row["played"] += 1
            row["goals_for"] += scored
            row["goals_against"] += conceded
            if scored > conceded:
                row["won"] += 1
                row["points"] += 3
            elif scored == conceded:
                row["drawn"] += 1
                row["points"] += 1
            else:
                row["lost"] += 1
    table = list(tally.values())
    for row in table:
        row["goal_diff"] = row["goals_for"] - row["goals_against"]
    table.sort(
        key=lambda r: (-r["points"], -r["goal_diff"], -r["goals_for"], r["club_id"])
    )
    for position, row in enumerate(table, start=1):
        row["rank"] = position
    return table


def compare_standings(
    published: list[dict[str, Any]], derived: list[dict[str, Any]]
) -> list[str]:
    """Clubs where the published table and the fixtures disagree.

    A mismatch is a real signal, not noise: either the fixture scrape has a
    hole, or the federation applied a points deduction the arithmetic cannot
    know about. Either way the run should say so rather than pick silently.
    """
    by_club = {row["club_id"]: row for row in derived}
    notes: list[str] = []
    for row in published:
        other = by_club.get(row["club_id"])
        if other is None:
            notes.append(f"{row['club_id']}: no finished fixtures scraped")
            continue
        for field in ("played", "won", "drawn", "lost", "points"):
            if row[field] != other[field]:
                notes.append(
                    f"{row['club_id']}: {field} table={row[field]} fixtures={other[field]}"
                )
    return notes


def weekend_days(start: date, end: date):
    for day in iter_days(start, end):
        if day.weekday() in {3, 4, 5, 6, 0}:
            yield day


def iter_days(start: date, end: date):
    current = start
    while current <= end:
        yield current
        current += timedelta(days=1)


def scrape_superlig_matches(
    client: MackolikClient,
    *,
    start: date,
    end: date,
    app_path: Path,
    include_lineups: bool = True,
    weekends_only: bool = False,
) -> dict[str, Any]:
    app = json.loads(app_path.read_text(encoding="utf-8"))
    clubs = build_club_index(app)
    players = build_player_index(app)
    matches: list[dict[str, Any]] = []
    appearances: list[dict[str, Any]] = []
    unmapped: list[dict[str, str]] = []
    seen: set[int] = set()
    # Mackolik's own team ids, harvested from the fixture rows. The league
    # table is keyed by these and carries no names, so this is what lets it be
    # mapped onto our clubs without another round of name matching.
    team_ids: dict[int, str] = {}
    season_id: int | None = None
    days = weekend_days(start, end) if weekends_only else iter_days(start, end)

    for day in days:
        payload = client.settled_livedata(day, app_path.parent / "mackolik_cache")
        for row in payload.get("m") or []:
            league = league_of(row) if isinstance(row, list) else None
            if not league:
                continue
            if season_id is None and len(league) > 4:
                try:
                    season_id = int(league[4])
                except (TypeError, ValueError):
                    season_id = None
            mackolik_id = int(row[0])
            if mackolik_id in seen:
                continue
            seen.add(mackolik_id)
            home_name = str(row[2])
            away_name = str(row[4])
            home_id = resolve_club(home_name, clubs)
            away_id = resolve_club(away_name, clubs)
            for slot, club_id in ((1, home_id), (3, away_id)):
                try:
                    team_ids[int(row[slot])] = club_id
                except (TypeError, ValueError):
                    pass
            match_id = f"mk-{mackolik_id}"
            status = status_of(row[6])
            home_goals = int(row[12]) if row[12] not in (None, "") else None
            away_goals = int(row[13]) if row[13] not in (None, "") else None
            if status == "upcoming":
                home_goals = None
                away_goals = None

            events: list[dict[str, Any]] = []
            lineup: list[dict[str, Any]] = []
            if include_lineups and status != "upcoming":
                detail = (
                    client.settled_match_detail(
                        mackolik_id, day, app_path.parent / "mackolik_cache"
                    )
                    if status == "finished"
                    else client.match_detail(mackolik_id)
                )
                raw_events = detail.get("e") or []
                came_on, went_off = parse_substitutions(raw_events)
                full_time = match_length(detail, raw_events)

                def resolve(name: str, club_id: str) -> dict[str, Any] | None:
                    return resolve_player(name, club_id, players)

                pitch = (
                    client.settled_pitch(
                        mackolik_id, day, app_path.parent / "mackolik_cache"
                    )
                    if status == "finished"
                    else {}
                )
                for side, side_club in (("h", home_id), ("a", away_id)):
                    lineup.extend(
                        lineup_from_pitch(
                            detail.get(side) or [],
                            pitch.get(side) or [],
                            club_id=side_club,
                            is_home=side == "h",
                            resolve=resolve,
                            raw_events=raw_events,
                        )
                    )
                    appearances.extend(
                        appearances_from_detail(
                            detail.get(side) or [],
                            match_id=match_id,
                            club_id=side_club,
                            resolve=resolve,
                            unmapped=unmapped,
                            came_on=came_on,
                            went_off=went_off,
                            full_time=full_time,
                        )
                    )
                events = parse_match_events(
                    raw_events,
                    home_id=home_id,
                    away_id=away_id,
                    resolve=resolve,
                )

            matches.append(
                {
                    "id": match_id,
                    "competition": COMPETITION,
                    "season": SEASON_DISPLAY,
                    "homeClubId": home_id,
                    "awayClubId": away_id,
                    "kickoff": parse_kickoff(day, str(row[16])),
                    "status": status,
                    "homeGoals": home_goals,
                    "awayGoals": away_goals,
                    "isDemo": False,
                    "events": events,
                    "lineup": lineup,
                    "source": {
                        "provider": "mackolik",
                        "matchId": mackolik_id,
                        "homeName": home_name,
                        "awayName": away_name,
                    },
                }
            )

    matches.sort(key=lambda item: item["kickoff"])

    standings: list[dict[str, Any]] = []
    standings_notes: list[str] = []
    unmapped_teams: list[int] = []
    if season_id is not None:
        standings = standings_from_table(
            client.standings(season_id),
            season=SEASON_DISPLAY,
            team_ids=team_ids,
            unmapped=unmapped_teams,
        )
        standings_notes = compare_standings(
            standings, standings_from_matches(matches, season=SEASON_DISPLAY)
        )
        if unmapped_teams:
            standings_notes.append(
                f"{len(unmapped_teams)} table rows had no fixture in range: "
                + ", ".join(str(t) for t in unmapped_teams)
            )

    return {
        "meta": {
            "source": "mackolik",
            "competition": COMPETITION,
            "season": SEASON_DISPLAY,
            "from": start.isoformat(),
            "to": end.isoformat(),
            "scraped_at": datetime.now(timezone.utc).isoformat(),
            "match_count": len(matches),
            "appearance_count": len(appearances),
            "event_count": sum(len(item["events"]) for item in matches),
            "substitute_count": sum(
                1 for item in appearances if item["role"] == "substitute"
            ),
            "unused_substitute_count": sum(
                1 for item in appearances if item["role"] == "unusedSubstitute"
            ),
            "unmapped_players": unmapped,
            "season_id": season_id,
            "standing_count": len(standings),
            "standing_notes": standings_notes,
        },
        "matches": matches,
        "standings": standings,
        "appearances": appearances,
        "users": [],
        "reviews": [],
    }


def write_matches(payload: dict[str, Any], path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
