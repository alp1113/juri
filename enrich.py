#!/usr/bin/env python3
"""Add Transfermarkt position, market value, and headshot to players.csv."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from tff_scraper.normalize import normalize_app_data
from tff_scraper.transfermarkt import TransfermarktClient, enrich_players


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Enrich TFF player rows with Transfermarkt value, position, and photo."
    )
    parser.add_argument("--out", default="data", help="Data directory (default: data)")
    parser.add_argument("--delay", type=float, default=0.8, help="Seconds between requests")
    parser.add_argument("--skip-search", action="store_true", help="Only use club squad pages")
    parser.add_argument("--skip-photos", action="store_true", help="Store photo URLs only")
    args = parser.parse_args()

    stats = enrich_players(
        Path(args.out),
        client=TransfermarktClient(delay=args.delay),
        download_photos=not args.skip_photos,
        search_unmatched=not args.skip_search,
    )
    normalize_app_data(Path(args.out))
    print(
        f"Done. {stats['matched']}/{stats['player_count']} players matched, "
        f"{stats['photos']} photos.",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
