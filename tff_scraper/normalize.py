from __future__ import annotations

import csv
import json
import re
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Any

from .transfermarkt import fold

SEASON = "2026-2027"
ISO_DATE = re.compile(r"^(\d{4})-(\d{2})-(\d{2})$")
DOT_DATE = re.compile(r"^(\d{1,2})\.(\d{1,2})\.(\d{4})$")
TR_DATE = re.compile(r"^(\d{1,2})\s+([A-Za-zÇĞİÖŞÜçğıöşü.]+)\s+(\d{4})$")
PITCH_RE = re.compile(r"(\d+)\s*[xX×]\s*(\d+)")

MONTHS = {
    "ocak": 1, "oca": 1,
    "subat": 2, "sub": 2,
    "mart": 3, "mar": 3,
    "nisan": 4, "nis": 4,
    "mayis": 5, "may": 5,
    "haziran": 6, "haz": 6,
    "temmuz": 7, "tem": 7,
    "agustos": 8, "agu": 8,
    "eylul": 9, "eyl": 9,
    "ekim": 10, "eki": 10,
    "kasim": 11, "kas": 11,
    "aralik": 12, "ara": 12,
}

CLUB_DISPLAY = {
    "3604": ("Galatasaray", "GS"),
    "3590": ("Beşiktaş", "BJK"),
    "3606": ("Gençlerbirliği", "GB"),
    "3592": ("Fenerbahçe", "FB"),
    "3678": ("Amed", "Amed"),
    "132": ("Kocaelispor", "Koc"),
    "3631": ("Çaykur Rizespor", "Rize"),
    "39": ("Kasımpaşa", "Ksş"),
    "3665": ("İstanbul Başakşehir", "BŞH"),
    "3597": ("Samsunspor", "Sam"),
    "3596": ("Trabzonspor", "TS"),
    "51": ("Alanyaspor", "Ala"),
    "3672": ("Gaziantep", "Gzt"),
    "4123": ("Erzurumspor", "Erz"),
    "3610": ("Eyüpspor", "Eyü"),
    "3688": ("Göztepe", "Göz"),
    "3199": ("Çorum FK", "Çor"),
    "3600": ("Konyaspor", "Kon"),
}

POSITION_GROUP = {
    "kaleci": "GK",
    "stoper": "DF",
    "sol bek": "DF",
    "sag bek": "DF",
    "defans": "DF",
    "on libero": "MF",
    "merkez orta saha": "MF",
    "on numara": "MF",
    "orta saha": "MF",
    "orta saha sag": "MF",
    "orta saha sol": "MF",
    "defansif orta saha": "MF",
    "ofansif orta saha": "MF",
    "sol kanat": "FW",
    "sag kanat": "FW",
    "santrafor": "FW",
    "forvet": "FW",
}


def normalize_app_data(output_dir: Path | str = "data") -> dict[str, Any]:
    output = Path(output_dir)
    raw_path = output / "superlig.json"
    players_csv = output / "players.csv"
    if not raw_path.exists():
        raise RuntimeError(f"Missing {raw_path}. Run scrape.py first.")

    raw = json.loads(raw_path.read_text(encoding="utf-8"))
    csv_by_id = _load_player_csv(players_csv)
    today = date.today()

    clubs: list[dict[str, Any]] = []
    stadiums: list[dict[str, Any]] = []
    standings: list[dict[str, Any]] = []
    players: list[dict[str, Any]] = []
    career: list[dict[str, Any]] = []

    for club in raw.get("clubs") or []:
        club_id = str(club["kulup_id"])
        display, short = CLUB_DISPLAY.get(club_id, (pretty_name(club.get("name")), None))
        clubs.append(
            {
                "id": club_id,
                "name": empty_to_none(club.get("name")),
                "display_name": display,
                "short_name": short,
                "slug": slugify(display),
                "code": empty_to_none(club.get("club_code")),
                "city": pretty_name(club.get("city")),
                "region": empty_to_none(club.get("region")),
                "address": empty_to_none(club.get("address")),
                "phone": normalize_phone(club.get("phone")),
                "fax": normalize_phone(club.get("fax")),
                "president": pretty_name(club.get("president")),
                "website": empty_to_none(club.get("website")),
                "logo_url": empty_to_none(club.get("logo_url")),
                "tff_url": empty_to_none(club.get("url")),
                "kits": [
                    {"url": kit.get("url"), "kind": kit.get("kind")}
                    for kit in club.get("kits") or []
                    if kit.get("url")
                ],
            }
        )

        stadium = club.get("stadium")
        if stadium and (stadium.get("name") or stadium.get("capacity")):
            stadiums.append(
                {
                    "id": club_id,
                    "club_id": club_id,
                    "name": pretty_name(stadium.get("name")),
                    "capacity": to_int(stadium.get("capacity")),
                    "city": pretty_name(stadium.get("city")),
                    "description": empty_to_none(stadium.get("description")),
                    "pitch_size": normalize_pitch(stadium.get("pitch_size")),
                    "surface": empty_to_none(stadium.get("surface")),
                    "lighting": yes_no(stadium.get("lighting")),
                    "seating": empty_to_none(stadium.get("seating")),
                    "disabled_tribune": yes_no(stadium.get("disabled_tribune")),
                    "cctv": yes_no(stadium.get("cctv")),
                    "photos": [url for url in stadium.get("photos") or [] if url],
                }
            )

        table = club.get("standings") or {}
        standings.append(
            {
                "club_id": club_id,
                "season": SEASON,
                "rank": to_int(table.get("position")),
                "played": to_int(table.get("played")),
                "won": to_int(table.get("won")),
                "drawn": to_int(table.get("drawn")),
                "lost": to_int(table.get("lost")),
                "goals_for": to_int(table.get("goals_for")),
                "goals_against": to_int(table.get("goals_against")),
                "goal_diff": to_int(table.get("goal_diff")),
                "points": to_int(table.get("points")),
            }
        )

        for player in club.get("players") or []:
            kisi_id = str(player.get("kisi_id"))
            extra = csv_by_id.get(kisi_id, {})
            merged = {**player, **{k: v for k, v in extra.items() if v not in (None, "")}}
            birth_iso = parse_date(merged.get("birth_date"))
            position, group = normalize_position(merged.get("position"))
            display_name = empty_to_none(merged.get("transfermarkt_name")) or pretty_name(merged.get("name"))
            photo_file = normalize_photo_file(merged.get("photo_file"))
            players.append(
                {
                    "id": kisi_id,
                    "club_id": club_id,
                    "name": empty_to_none(merged.get("name")),
                    "display_name": display_name,
                    "slug": slugify(display_name or merged.get("name")),
                    "birth_place": pretty_place(merged.get("birth_place")),
                    "birth_date": birth_iso,
                    "age": age_on(birth_iso, today),
                    "nationality": empty_to_none(merged.get("nationality")),
                    "license_no": empty_to_none(merged.get("license_no")),
                    "contract_start": parse_date(merged.get("contract_start")),
                    "contract_end": parse_date(merged.get("contract_end")),
                    "position": position,
                    "position_group": group,
                    "market_value": empty_to_none(merged.get("market_value")),
                    "market_value_eur": to_int(merged.get("market_value_eur")),
                    "photo_url": empty_to_none(merged.get("photo_url")),
                    "photo_file": photo_file,
                    "tff_url": empty_to_none(merged.get("url")),
                    "transfermarkt_id": empty_to_none(merged.get("transfermarkt_id")),
                    "transfermarkt_url": empty_to_none(merged.get("transfermarkt_url")),
                }
            )
            for index, move in enumerate(merged.get("career") or []):
                career.append(
                    {
                        "id": f"{kisi_id}-{index}",
                        "player_id": kisi_id,
                        "team": empty_to_none(move.get("team")),
                        "team_id": empty_to_none(move.get("kulup_id")),
                        "contract_start": parse_date(move.get("contract_start")),
                        "contract_end": parse_date(move.get("contract_end")),
                        "license_type": empty_to_none(move.get("license_type")),
                        "license_date": parse_date(move.get("license_date")),
                        "abroad_exit_date": parse_date(move.get("abroad_exit_date")),
                    }
                )

    payload = {
        "meta": {
            "league": raw.get("league") or "Trendyol Süper Lig",
            "season": SEASON,
            "sources": ["https://www.tff.org/", "https://www.transfermarkt.com.tr/"],
            "scraped_at": raw.get("scraped_at"),
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "club_count": len(clubs),
            "player_count": len(players),
            "stadium_count": len(stadiums),
            "career_count": len(career),
        },
        "clubs": clubs,
        "stadiums": stadiums,
        "standings": sorted(standings, key=lambda row: (row["rank"] is None, row["rank"] or 99)),
        "players": players,
        "career": career,
    }
    dest = output / "app.json"
    dest.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    print(
        f"Wrote {dest} ({len(clubs)} clubs, {len(players)} players, "
        f"{len(stadiums)} stadiums, {len(career)} career rows)",
        flush=True,
    )
    return payload


def parse_date(value: Any) -> str | None:
    text = empty_to_none(value)
    if text is None:
        return None
    if ISO_DATE.match(text):
        return text
    match = DOT_DATE.match(text)
    if match:
        day, month, year = (int(match.group(1)), int(match.group(2)), int(match.group(3)))
        return f"{year:04d}-{month:02d}-{day:02d}"
    match = TR_DATE.match(text)
    if match:
        day = int(match.group(1))
        month = MONTHS.get(fold(match.group(2).rstrip(".")))
        year = int(match.group(3))
        if month:
            return f"{year:04d}-{month:02d}-{day:02d}"
    return None


def normalize_position(value: Any) -> tuple[str | None, str | None]:
    text = empty_to_none(value)
    if text is None or text.casefold().startswith("temsilci"):
        return None, None
    primary = text.split(" - ")[-1].strip()
    group = POSITION_GROUP.get(fold(primary))
    if group is None:
        group = POSITION_GROUP.get(fold(text.split(" - ")[0]))
    return primary, group


def pretty_name(value: Any) -> str | None:
    text = empty_to_none(value)
    if text is None:
        return None
    if any(ch.islower() for ch in text):
        return text
    return turkish_title(text)


def pretty_place(value: Any) -> str | None:
    text = empty_to_none(value)
    if text is None:
        return None
    if any(ch.islower() for ch in text) and not text.isupper():
        return text
    return turkish_title(text)


def turkish_title(text: str) -> str:
    parts = []
    for word in re.split(r"(\s+|-|/)", text):
        if not word or re.fullmatch(r"[\s\-/]+", word):
            parts.append(word)
            continue
        first, rest = word[0], word[1:]
        first = first.replace("i", "İ").replace("ı", "I").upper()
        rest = rest.replace("I", "ı").replace("İ", "i").lower()
        parts.append(first + rest)
    return "".join(parts)


def slugify(value: Any) -> str | None:
    text = fold(value)
    return text.replace(" ", "-") if text else None


def normalize_phone(value: Any) -> str | None:
    text = empty_to_none(value)
    if text is None:
        return None
    return re.sub(r"\s+", "", text)


def normalize_pitch(value: Any) -> str | None:
    text = empty_to_none(value)
    if text is None:
        return None
    match = PITCH_RE.search(text)
    if not match:
        return text
    return f"{match.group(1)}x{match.group(2)}"


def normalize_photo_file(value: Any) -> str | None:
    text = empty_to_none(value)
    if text is None:
        return None
    path = Path(text)
    if path.parts and path.parts[0] == "data":
        path = Path(*path.parts[1:])
    return str(path)


def yes_no(value: Any) -> bool | None:
    text = empty_to_none(value)
    if text is None:
        return None
    folded = fold(text)
    if folded in {"var", "yes", "true", "1"}:
        return True
    if folded in {"yok", "no", "false", "0"}:
        return False
    return None


def age_on(iso: str | None, today: date) -> int | None:
    if not iso:
        return None
    try:
        born = date.fromisoformat(iso)
    except ValueError:
        return None
    years = today.year - born.year
    if (today.month, today.day) < (born.month, born.day):
        years -= 1
    return years


def empty_to_none(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value).strip()
    if text in {"", "-", "—", "None", "null"}:
        return None
    return text


def to_int(value: Any) -> int | None:
    text = empty_to_none(value)
    if text is None:
        return None
    try:
        return int(float(text))
    except ValueError:
        return None


def _load_player_csv(path: Path) -> dict[str, dict[str, Any]]:
    if not path.exists():
        return {}
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return {row["kisi_id"]: row for row in csv.DictReader(handle)}
