from __future__ import annotations

import csv
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable

from .client import TffClient
from .parse import (
    parse_club_page,
    parse_player,
    parse_roster,
    parse_standings,
    roster_button_name,
)

PAGE = "Default.aspx"


def scrape_superlig(
    client: TffClient | None = None,
    *,
    club_ids: Iterable[str] | None = None,
    include_players: bool = True,
    output_dir: Path | str = "data",
) -> dict[str, Any]:
    client = client or TffClient()
    output = Path(output_dir)
    output.mkdir(parents=True, exist_ok=True)

    standings = parse_standings(client.get(PAGE, pageId=198))
    wanted = {str(item) for item in club_ids} if club_ids else None
    selected = [club for club in standings if wanted is None or club["kulup_id"] in wanted]
    if wanted and not selected:
        raise RuntimeError(f"None of the requested club IDs were in the current table: {sorted(wanted)}")

    clubs: list[dict[str, Any]] = []
    for index, row in enumerate(selected, start=1):
        print(f"[{index}/{len(selected)}] {row['name']} ({row['kulup_id']})", flush=True)
        clubs.append(_scrape_club(client, row, include_players=include_players))

    payload = {
        "source": "https://www.tff.org/",
        "league": "Trendyol Süper Lig",
        "scraped_at": datetime.now(timezone.utc).isoformat(),
        "club_count": len(clubs),
        "player_count": sum(len(club.get("players") or []) for club in clubs),
        "clubs": clubs,
    }
    _write_outputs(output, payload)
    try:
        from .normalize import normalize_app_data

        normalize_app_data(output)
    except Exception as exc:
        print(f"Skipped app.json: {exc}", flush=True)
    return payload


def _scrape_club(client: TffClient, standing: dict[str, Any], *, include_players: bool) -> dict[str, Any]:
    soup = client.get(PAGE, pageId=28, kulupID=standing["kulup_id"])
    club = parse_club_page(soup, standing["kulup_id"])
    club["standings"] = {
        key: standing[key]
        for key in (
            "position",
            "played",
            "won",
            "drawn",
            "lost",
            "goals_for",
            "goals_against",
            "goal_diff",
            "points",
        )
    }

    if not include_players:
        club["players"] = []
        return club

    roster_soup = client.post_form(soup, {roster_button_name(soup): "Ara"})
    roster = parse_roster(roster_soup)
    print(f"    roster: {len(roster)} players", flush=True)
    players = []
    for offset, item in enumerate(roster, start=1):
        print(f"    [{offset}/{len(roster)}] {item['name']}", flush=True)
        player_soup = client.get(PAGE, pageId=30, kisiId=item["kisi_id"])
        detail = parse_player(player_soup, item["kisi_id"])
        if not detail.get("name"):
            detail["name"] = item["name"]
        players.append(detail)
    club["players"] = players
    return club


def _write_outputs(output: Path, payload: dict[str, Any]) -> None:
    json_path = output / "superlig.json"
    json_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")

    clubs_rows = []
    players_rows = []
    career_rows = []
    for club in payload["clubs"]:
        stadium = club.get("stadium") or {}
        standings = club.get("standings") or {}
        clubs_rows.append(
            {
                "kulup_id": club.get("kulup_id"),
                "name": club.get("name"),
                "club_code": club.get("club_code"),
                "city": club.get("city"),
                "region": club.get("region"),
                "address": club.get("address"),
                "phone": club.get("phone"),
                "fax": club.get("fax"),
                "president": club.get("president"),
                "website": club.get("website"),
                "logo_url": club.get("logo_url"),
                "url": club.get("url"),
                "position": standings.get("position"),
                "played": standings.get("played"),
                "won": standings.get("won"),
                "drawn": standings.get("drawn"),
                "lost": standings.get("lost"),
                "goals_for": standings.get("goals_for"),
                "goals_against": standings.get("goals_against"),
                "goal_diff": standings.get("goal_diff"),
                "points": standings.get("points"),
                "stadium_name": stadium.get("name"),
                "stadium_capacity": stadium.get("capacity"),
                "stadium_city": stadium.get("city"),
                "pitch_size": stadium.get("pitch_size"),
                "surface": stadium.get("surface"),
                "player_count": len(club.get("players") or []),
            }
        )
        for player in club.get("players") or []:
            players_rows.append(
                {
                    "kulup_id": club.get("kulup_id"),
                    "club_name": club.get("name"),
                    "kisi_id": player.get("kisi_id"),
                    "name": player.get("name"),
                    "birth_place": player.get("birth_place"),
                    "birth_date": player.get("birth_date"),
                    "nationality": player.get("nationality"),
                    "agent": player.get("agent"),
                    "license_no": player.get("license_no"),
                    "licensed_club": player.get("licensed_club"),
                    "contract_start": player.get("contract_start"),
                    "contract_end": player.get("contract_end"),
                    "abroad_exit_date": player.get("abroad_exit_date"),
                    "url": player.get("url"),
                }
            )
            for move in player.get("career") or []:
                career_rows.append(
                    {
                        "kisi_id": player.get("kisi_id"),
                        "player_name": player.get("name"),
                        "current_club": club.get("name"),
                        **move,
                    }
                )

    _write_csv(output / "clubs.csv", clubs_rows)
    _write_csv(output / "players.csv", players_rows)
    _write_csv(output / "career.csv", career_rows)
    print(f"Wrote {json_path}", flush=True)
    print(f"Wrote {output / 'clubs.csv'}", flush=True)
    print(f"Wrote {output / 'players.csv'}", flush=True)
    print(f"Wrote {output / 'career.csv'}", flush=True)


def _write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    if not rows:
        path.write_text("", encoding="utf-8")
        return
    fieldnames = list(rows[0].keys())
    with path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)
