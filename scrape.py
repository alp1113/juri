#!/usr/bin/env python3
"""Scrape current Süper Lig clubs and professional players from tff.org."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from tff_scraper.client import TffClient
from tff_scraper.scrape import scrape_superlig


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Download public Süper Lig club and player data from tff.org."
    )
    parser.add_argument(
        "--club",
        dest="clubs",
        action="append",
        help="Limit to one or more TFF kulupID values (repeatable).",
    )
    parser.add_argument(
        "--skip-players",
        action="store_true",
        help="Only scrape club, stadium, kit, and standings data.",
    )
    parser.add_argument(
        "--delay",
        type=float,
        default=0.6,
        help="Seconds to wait between HTTP requests (default: 0.6).",
    )
    parser.add_argument(
        "--out",
        default="data",
        help="Output directory for JSON and CSV files (default: data).",
    )
    args = parser.parse_args()

    client = TffClient(delay=args.delay)
    payload = scrape_superlig(
        client,
        club_ids=args.clubs,
        include_players=not args.skip_players,
        output_dir=Path(args.out),
    )
    print(
        f"Done. {payload['club_count']} clubs, {payload['player_count']} players.",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
