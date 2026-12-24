"""Scrapers for public Süper Lig pages on tff.org and Mackolik."""

from .mackolik import scrape_superlig_matches
from .normalize import normalize_app_data
from .scrape import scrape_superlig

__all__ = ["scrape_superlig", "scrape_superlig_matches", "normalize_app_data"]
