#!/usr/bin/env python3
"""Cache Transfermarkt coach portraits and Wikidata president portraits into data/photos/.

Missing photos stay missing. The app already refuses to invent a face.
"""

from __future__ import annotations

import json
import re
import sys
import time
from pathlib import Path
from typing import Any
from urllib.parse import urljoin

import requests

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from tff_scraper.transfermarkt import (  # noqa: E402
    TM_BASE,
    TransfermarktClient,
    _clean,
    _img_url,
    _name_score,
    _photo_suffix,
    _search_query,
    club_tokens,
    tokens,
)

STAFF_PATH = ROOT / "data" / "staff.json"
APP_PATH = ROOT / "data" / "app.json"
PHOTO_DIR = ROOT / "data" / "photos"
WIKI_UA = "JuriFootballApp/0.1 (offline staff portraits; local dataset)"
PLACEHOLDER = re.compile(r"default|keines|placeholder|silhouet", re.I)


def main() -> int:
    staff = json.loads(STAFF_PATH.read_text(encoding="utf-8"))
    clubs = {
        str(c["id"]): c.get("display_name") or c.get("name") or ""
        for c in json.loads(APP_PATH.read_text(encoding="utf-8")).get("clubs", [])
    }
    coach_club = _latest_club(staff.get("coach_spells") or [], "coach_id")
    president_club = _latest_club(staff.get("president_terms") or [], "president_id")
    PHOTO_DIR.mkdir(parents=True, exist_ok=True)

    tm = TransfermarktClient(delay=0.7)
    wiki = requests.Session()
    wiki.headers.update({"User-Agent": WIKI_UA, "Accept": "application/json"})

    coaches_ok = 0
    for coach in staff.get("coaches") or []:
        if _already_saved(coach):
            coaches_ok += 1
            continue
        club_name = clubs.get(coach_club.get(coach["id"], ""), "")
        hit = _search_trainer(tm, coach["display_name"], club_name)
        if not hit:
            print(f"  miss coach {coach['display_name']}", flush=True)
            continue
        if _save_photo(
            tm,
            wiki,
            coach,
            hit.get("photo_url") or "",
            fallback=hit.get("fallback_url") or "",
        ):
            coaches_ok += 1
            print(f"  coach {coach['display_name']} ← {hit['name']}", flush=True)
        else:
            print(f"  photo fail coach {coach['display_name']}", flush=True)

    presidents_ok = 0
    for president in staff.get("presidents") or []:
        if _already_saved(president):
            presidents_ok += 1
            continue
        club_name = clubs.get(president_club.get(president["id"], ""), "")
        url = _wikidata_photo(wiki, president["display_name"], club_name)
        if not url:
            print(f"  miss president {president['display_name']}", flush=True)
            continue
        if _save_photo(tm, wiki, president, url):
            presidents_ok += 1
            print(f"  president {president['display_name']}", flush=True)
        else:
            print(f"  photo fail president {president['display_name']}", flush=True)

    notes = list(staff.get("meta", {}).get("notes") or [])
    note = (
        "Staff portraits: coaches from Transfermarkt trainer search, presidents "
        "from Wikidata P18 only. A Wikipedia lead image is not a portrait. "
        "Missing stays missing."
    )
    notes = [
      n
      for n in notes
      if not str(n).startswith("Staff portraits:")
    ]
    notes.append(note)
    staff.setdefault("meta", {})["notes"] = notes
    STAFF_PATH.write_text(
        json.dumps(staff, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Done. {coaches_ok} coaches, {presidents_ok} presidents.", flush=True)
    return 0


def _already_saved(person: dict[str, Any]) -> bool:
    path = person.get("photo_file") or ""
    if not path:
        return False
    dest = ROOT / "data" / path if not str(path).startswith("data/") else ROOT / path
    return dest.exists()


def _latest_club(rows: list[dict[str, Any]], person_key: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for row in rows:
        out[str(row[person_key])] = str(row["club_id"])
    return out


def _search_trainer(
    client: TransfermarktClient, name: str, club_name: str
) -> dict[str, str] | None:
    query = _search_query(name)
    if not query:
        return None
    soup = client.get("schnellsuche/ergebnis/schnellsuche", query=query)
    results: list[tuple[float, dict[str, str]]] = []
    club = club_tokens(club_name)
    for row in soup.select("table.items tbody > tr"):
        link = row.select_one("a[href*='/profil/trainer/']")
        if link is None:
            continue
        href = link.get("href") or ""
        tm_name = _clean(link.get_text())
        club_link = row.select_one("a[href*='/startseite/verein/']")
        result_club = _clean(club_link.get_text()) if club_link else ""
        img = row.select_one("img.bilderrahmen-fixed")
        photo = _img_url(img)
        if PLACEHOLDER.search(photo):
            photo = ""
        score = _name_score(name, None, tm_name, None)
        result_tokens = club_tokens(result_club)
        if club and result_tokens and club & result_tokens:
            score += 6
        results.append(
            (
                score,
                {
                    "name": tm_name,
                    "photo_url": photo.replace("/portrait/medium/", "/portrait/big/")
                    if photo
                    else "",
                    "fallback_url": photo,
                    "url": urljoin(TM_BASE, href),
                    "club": result_club,
                },
            )
        )
    results.sort(key=lambda item: item[0], reverse=True)
    if not results or results[0][0] < 7:
        return None
    best = results[0][1]
    if not best.get("photo_url") and best.get("url"):
        try:
            from tff_scraper.transfermarkt import parse_profile

            profile = parse_profile(client.get(best["url"].replace(TM_BASE, "")))
            best["photo_url"] = profile.get("photo_url") or ""
        except Exception:
            pass
    return best if best.get("photo_url") or best.get("fallback_url") else None


def _wikidata_photo(session: requests.Session, name: str, club_name: str) -> str:
    time.sleep(1.5)
    queries = [name]
    short = " ".join(tokens(name)[:1] + tokens(name)[-1:])
    if short and short.lower() != name.lower():
        queries.append(short)
    last = tokens(name)[-1] if tokens(name) else ""
    seen: set[str] = set()
    candidates: list[tuple[float, str, str]] = []
    for lang in ("tr", "en"):
        for query in queries:
            payload = _wiki_get(
                session,
                "https://www.wikidata.org/w/api.php",
                {
                    "action": "wbsearchentities",
                    "search": query,
                    "language": lang,
                    "uselang": lang,
                    "format": "json",
                    "limit": 5,
                },
            )
            time.sleep(1.0)
            for hit in payload.get("search") or []:
                qid = hit.get("id")
                if not qid or qid in seen:
                    continue
                seen.add(qid)
                label = hit.get("label") or ""
                if last and last not in tokens(label):
                    continue
                desc = f"{hit.get('description') or ''} {club_name}"
                score = _name_score(name, None, label, None)
                folded = " ".join(tokens(desc) + tokens(label))
                if any(
                    word in folded
                    for word in (
                        "baskan",
                        "president",
                        "spor",
                        "futbol",
                        "football",
                        "businessperson",
                        "is insani",
                        "yonetici",
                        *club_tokens(club_name),
                    )
                ):
                    score += 3
                candidates.append((score, qid, label))
    candidates.sort(key=lambda item: item[0], reverse=True)
    for score, qid, _label in candidates[:4]:
        if score < 7:
            continue
        entity = _wiki_get(
            session,
            "https://www.wikidata.org/w/api.php",
            {
                "action": "wbgetentities",
                "ids": qid,
                "props": "claims",
                "format": "json",
            },
        ).get("entities", {}).get(qid, {})
        claims = entity.get("claims") or {}
        if not _is_human(claims):
            continue
        p18 = claims.get("P18") or []
        if not p18:
            continue
        filename = p18[0].get("mainsnak", {}).get("datavalue", {}).get("value")
        if not filename:
            continue
        folded_file = " ".join(tokens(filename.replace("_", " ").replace("-", " ")))
        if last and last not in folded_file:
            continue
        if re.search(r"pdf|logo|holding|coin|flag|crest|heykeli|firkateyn", filename, re.I):
            continue
        url = _commons_thumb(session, filename)
        if url:
            return url
    return ""


def _is_human(claims: dict[str, Any]) -> bool:
    for claim in claims.get("P31") or []:
        value = (
            claim.get("mainsnak", {})
            .get("datavalue", {})
            .get("value", {})
            .get("id")
        )
        if value == "Q5":
            return True
    return False


def _commons_thumb(session: requests.Session, filename: str) -> str:
    for endpoint in (
        "https://commons.wikimedia.org/w/api.php",
        "https://tr.wikipedia.org/w/api.php",
        "https://en.wikipedia.org/w/api.php",
    ):
        data = _wiki_get(
            session,
            endpoint,
            {
                "action": "query",
                "titles": f"File:{filename}",
                "prop": "imageinfo",
                "iiprop": "url|mime",
                "iiurlwidth": 400,
                "format": "json",
            },
        )
        pages = (data.get("query") or {}).get("pages") or {}
        for page in pages.values():
            infos = page.get("imageinfo") or []
            if not infos:
                continue
            info = infos[0]
            mime = (info.get("mime") or "").lower()
            if mime and mime not in {"image/jpeg", "image/png", "image/webp"}:
                continue
            url = info.get("thumburl") or info.get("url") or ""
            if url and not PLACEHOLDER.search(url):
                return url
    return ""


def _wiki_get(session: requests.Session, url: str, params: dict[str, Any]) -> dict[str, Any]:
    last: Exception | None = None
    for attempt in range(1, 4):
        try:
            response = session.get(url, params=params, timeout=30)
            if response.status_code == 429:
                last = requests.HTTPError(f"429 {url}")
                time.sleep(4.0 * attempt)
                continue
            response.raise_for_status()
            return response.json()
        except (requests.RequestException, ValueError) as exc:
            last = exc
            time.sleep(2.0 * attempt)
    print(f"    wiki fail {url}: {last}", flush=True)
    return {}


def _save_photo(
    tm: TransfermarktClient,
    wiki: requests.Session,
    person: dict[str, Any],
    url: str,
    fallback: str = "",
) -> bool:
    urls = [url]
    if "/portrait/big/" in url:
        urls.append(url.replace("/portrait/big/", "/portrait/medium/"))
    if fallback:
        urls.append(fallback)
    raw = b""
    used = ""
    for candidate in urls:
        if not candidate:
            continue
        try:
            if "transfermarkt" in candidate:
                raw = tm.get_bytes(candidate)
            else:
                response = wiki.get(candidate, timeout=30)
                response.raise_for_status()
                raw = response.content
            if len(raw) < 800:
                continue
            used = candidate
            break
        except Exception:
            continue
    if not used:
        return False
    suffix = _photo_suffix(used)
    dest = PHOTO_DIR / f"{person['id']}{suffix}"
    dest.write_bytes(raw)
    person["photo_url"] = used
    person["photo_file"] = f"photos/{dest.name}"
    return True


if __name__ == "__main__":
    raise SystemExit(main())
