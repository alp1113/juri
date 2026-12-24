#!/usr/bin/env python3
"""Build app-ready data/app.json from the scraped dump."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from tff_scraper.normalize import normalize_app_data


def main() -> int:
    parser = argparse.ArgumentParser(description="Normalize scraped TFF/TM data into app.json")
    parser.add_argument("--out", default="data", help="Data directory (default: data)")
    args = parser.parse_args()
    normalize_app_data(Path(args.out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
