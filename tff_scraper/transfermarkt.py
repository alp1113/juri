from __future__ import annotations

import csv
import json
import re
import time
import unicodedata
from pathlib import Path
from typing import Any
from urllib.parse import urljoin

import requests
from bs4 import BeautifulSoup, Tag

from .client import TffClient

TM_BASE = "https://www.transfermarkt.com.tr/"
LEAGUE_PATH = "super-lig/startseite/wettbewerb/TR1"
PLAYER_LINK_RE = re.compile(r"/profil/spieler/(\d+)")
VEREIN_RE = re.compile(r"/verein/(\d+)")
YEAR_RE = re.compile(r"(19|20)\d{2}")
VALUE_RE = re.compile(r"([\d.]+)\s*(mil\.?|bin)?", re.I)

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

TR_FOLD = str.maketrans({
    "ç": "c", "Ç": "c",
    "ğ": "g", "Ğ": "g",
    "ı": "i", "I": "i", "İ": "i",
    "ö": "o", "Ö": "o",
    "ş": "s", "Ş": "s",
    "ü": "u", "Ü": "u",
    "â": "a", "î": "i", "û": "u",
})

CLUB_STOP = {
    "as", "sk", "jk", "fk", "a", "s", "futbol", "kulubu", "kulup",
    "sportif", "faaliyetler", "corendon", "tumosan", "arca", "hesap",
    "com", "tr", "ikas", "rams", "trendyol", "natura", "dunyasi",
}

POSITION_ABBR = {
    "kl": "Kaleci",
    "st": "Stoper",
    "s": "Santrafor",
    "sf": "Santrafor",
    "msb": "Sol Bek",
    "sgb": "Sağ Bek",
    "sğb": "Sağ Bek",
    "sk": "Sol Kanat",
    "sgk": "Sağ Kanat",
    "sğk": "Sağ Kanat",
    "dos": "Defansif Orta Saha",
    "mos": "Merkez Orta Saha",
    "oos": "Ofansif Orta Saha",
    "os": "Orta Saha",
}


class TransfermarktClient(TffClient):
    def __init__(self, delay: float = 0.8, timeout: int = 45, retries: int = 3) -> None:
        super().__init__(delay=delay, timeout=timeout, retries=retries)
        self.session.headers.update(
            {
                "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.8",
                "Referer": TM_BASE,
            }
        )

    def get(self, path: str, **params: Any) -> BeautifulSoup:
        url = urljoin(TM_BASE, path)
        return self._request("GET", url, params=params or None)

    def _request(self, method: str, url: str, **kwargs: Any) -> BeautifulSoup:
        last_error: Exception | None = None
        for attempt in range(1, self.retries + 1):
            self._throttle()
            try:
                response = self.session.request(method, url, timeout=self.timeout, **kwargs)
                response.raise_for_status()
                html = response.content.decode("utf-8", errors="replace")
                return BeautifulSoup(html, "lxml")
            except (requests.RequestException, OSError) as exc:
                last_error = exc
                time.sleep(min(2.0 * attempt, 8.0))
        raise RuntimeError(f"{method} {url} failed after {self.retries} tries") from last_error

    def get_bytes(self, url: str) -> bytes:
        last_error: Exception | None = None
        for attempt in range(1, self.retries + 1):
            self._throttle()
            try:
                response = self.session.get(url, timeout=self.timeout)
                response.raise_for_status()
                return response.content
            except (requests.RequestException, OSError) as exc:
                last_error = exc
        raise RuntimeError(f"GET {url} failed") from last_error


def enrich_players(
    output_dir: Path | str = "data",
    *,
    client: TransfermarktClient | None = None,
    download_photos: bool = True,
    search_unmatched: bool = True,
) -> dict[str, Any]:
    output = Path(output_dir)
    players_path = output / "players.csv"
    json_path = output / "superlig.json"
    if not players_path.exists():
        raise RuntimeError(f"Missing {players_path}. Run scrape.py first.")

    players = _read_csv(players_path)
    client = client or TransfermarktClient()

    print("Loading Süper Lig clubs from Transfermarkt...", flush=True)
    tm_clubs = parse_league_clubs(client.get(LEAGUE_PATH))
    club_map = _match_clubs(players, tm_clubs)
    print(f"Matched {len(club_map)} TFF clubs to Transfermarkt", flush=True)

    tm_by_club: dict[str, list[dict[str, Any]]] = {}
    for kulup_id, tm_club in club_map.items():
        print(f"  squad {tm_club['name']} ({tm_club['verein_id']})", flush=True)
        soup = client.get(tm_club["kader_path"])
        tm_by_club[kulup_id] = parse_squad(soup)

    matched = 0
    unmatched: list[dict[str, str]] = []
    for kulup_id, tm_players in tm_by_club.items():
        club_players = [player for player in players if player["kulup_id"] == kulup_id]
        assigned = _assign_squad(club_players, tm_players)
        matched += assigned
    unmatched = [player for player in players if not player.get("transfermarkt_id")]

    print(f"Squad matches: {matched}/{len(players)}. Unmatched: {len(unmatched)}", flush=True)

    if search_unmatched:
        for index, player in enumerate(unmatched, start=1):
            print(f"  search [{index}/{len(unmatched)}] {player['name']}", flush=True)
            hit = _search_player(client, player)
            if hit:
                _apply_tm(player, hit)
                matched += 1

    if download_photos:
        photo_dir = output / "photos"
        photo_dir.mkdir(parents=True, exist_ok=True)
        downloaded = 0
        for player in players:
            url = player.get("photo_url") or ""
            if not url:
                continue
            dest = photo_dir / f"{player['kisi_id']}{_photo_suffix(url)}"
            if not dest.exists():
                try:
                    dest.write_bytes(client.get_bytes(url))
                except Exception as exc:
                    print(f"    photo failed {player['name']}: {exc}", flush=True)
                    continue
            player["photo_file"] = str(dest)
            downloaded += 1
        print(f"Photos saved: {downloaded}", flush=True)

    _write_csv(players_path, players)
    _update_json(json_path, players)
    print(f"Wrote {players_path}", flush=True)
    return {
        "player_count": len(players),
        "matched": sum(1 for player in players if player.get("transfermarkt_id")),
        "photos": sum(1 for player in players if player.get("photo_url")),
    }


def parse_league_clubs(soup: BeautifulSoup) -> list[dict[str, str]]:
    clubs: list[dict[str, str]] = []
    seen: set[str] = set()
    table = None
    for candidate in soup.select("table.items"):
        if candidate.select_one("a[href*='/startseite/verein/']"):
            table = candidate
            break
    if table is None:
        raise RuntimeError("Transfermarkt league table not found")
    for link in table.select("td.hauptlink a[href*='/startseite/verein/']"):
        href = link.get("href") or ""
        verein = _first_group(VEREIN_RE, href)
        if not verein or verein in seen:
            continue
        seen.add(verein)
        kader = href.replace("/startseite/verein/", "/kader/verein/")
        if not kader.endswith("/plus/1"):
            kader = kader.rstrip("/") + "/plus/1"
        clubs.append(
            {
                "name": _clean(link.get_text()),
                "verein_id": verein,
                "url": urljoin(TM_BASE, href),
                "kader_path": kader.lstrip("/"),
            }
        )
    if len(clubs) < 16:
        raise RuntimeError(f"Expected ~18 Süper Lig clubs, got {len(clubs)}")
    return clubs


def parse_squad(soup: BeautifulSoup) -> list[dict[str, Any]]:
    table = soup.select_one("table.items")
    if table is None:
        return []
    players: list[dict[str, Any]] = []
    for row in table.select("tbody > tr"):
        tds = row.find_all("td", recursive=False)
        if len(tds) < 3:
            continue
        cell = row.select_one("td.posrela")
        if cell is None:
            continue
        link = cell.select_one("a[href*='/profil/spieler/']")
        if link is None:
            continue
        href = link.get("href") or ""
        spieler_id = _first_group(PLAYER_LINK_RE, href)
        name = _clean(link.get_text())
        position = _clean(_position_from_cell(cell))
        birth = _clean(tds[2].get_text()) if len(tds) > 2 else ""
        value_text = _clean(tds[-1].get_text()) if tds else ""
        img = cell.select_one("img.bilderrahmen-fixed")
        photo = _img_url(img)
        players.append(
            {
                "transfermarkt_id": spieler_id,
                "transfermarkt_name": name,
                "position": position,
                "birth_date": birth,
                "birth_year": parse_year(birth),
                "market_value": value_text if value_text != "-" else "",
                "market_value_eur": parse_market_value(value_text),
                "photo_url": photo,
                "transfermarkt_url": urljoin(TM_BASE, href),
            }
        )
    return players


def parse_search_results(soup: BeautifulSoup) -> list[dict[str, Any]]:
    table = soup.select_one("table.items")
    if table is None:
        return []
    results = []
    for row in table.select("tbody > tr"):
        tds = row.find_all("td", recursive=False)
        if len(tds) < 6:
            continue
        link = row.select_one("a[href*='/profil/spieler/']")
        if link is None:
            continue
        href = link.get("href") or ""
        club_link = row.select_one("a[href*='/startseite/verein/']")
        img = row.select_one("img.bilderrahmen-fixed")
        abbr = _clean(tds[1].get_text())
        results.append(
            {
                "transfermarkt_id": _first_group(PLAYER_LINK_RE, href),
                "transfermarkt_name": _clean(link.get_text()),
                "position": POSITION_ABBR.get(fold(abbr), abbr),
                "club_name": _clean(club_link.get("title") or club_link.get_text()) if club_link else "",
                "age": _to_int(_clean(tds[3].get_text())),
                "market_value": _clean(tds[5].get_text()),
                "market_value_eur": parse_market_value(_clean(tds[5].get_text())),
                "photo_url": _upgrade_photo(_img_url(img)),
                "transfermarkt_url": urljoin(TM_BASE, href),
                "birth_year": None,
            }
        )
    return results


def parse_profile(soup: BeautifulSoup) -> dict[str, Any]:
    name = _clean(soup.select_one("h1").get_text()) if soup.select_one("h1") else ""
    img = soup.select_one("img.data-header__profile-image") or soup.select_one("img.bilderrahmen-fixed")
    position = ""
    for label in soup.select(".info-table__content--regular, .data-header__label"):
        text = fold(_clean(label.get_text()))
        if "mevki" in text or "position" in text:
            sibling = label.find_next_sibling()
            if sibling:
                position = _clean(sibling.get_text())
                break
    if not position:
        pos_el = soup.select_one("dd.detail-position__position") or soup.select_one(".detail-position__position")
        if pos_el:
            position = _clean(pos_el.get_text())
    value_el = soup.select_one("a.data-header__market-value-wrapper")
    value_text = _clean(value_el.get_text()) if value_el else ""
    return {
        "transfermarkt_name": name,
        "position": position,
        "market_value": value_text,
        "market_value_eur": parse_market_value(value_text),
        "photo_url": _img_url(img),
    }


def parse_market_value(text: str | None) -> int | None:
    if not text or text.strip() in {"-", "—"}:
        return None
    match = VALUE_RE.search(text.replace("\xa0", " "))
    if not match:
        return None
    amount = float(match.group(1))
    unit = (match.group(2) or "").lower()
    if unit.startswith("mil"):
        return int(amount * 1_000_000)
    if unit.startswith("bin"):
        return int(amount * 1_000)
    return int(amount)


def parse_year(text: str | None) -> int | None:
    if not text:
        return None
    match = YEAR_RE.search(text)
    return int(match.group(0)) if match else None


def fold(text: str | None) -> str:
    raw = (text or "").translate(TR_FOLD)
    raw = unicodedata.normalize("NFKD", raw)
    raw = "".join(ch for ch in raw if not unicodedata.combining(ch))
    raw = re.sub(r"[^a-z0-9]+", " ", raw.lower())
    return raw.strip()


def tokens(text: str | None) -> list[str]:
    return [part for part in fold(text).split() if part]


def club_tokens(text: str | None) -> set[str]:
    return {part for part in tokens(text) if part not in CLUB_STOP and len(part) > 2}


def _match_clubs(players: list[dict[str, str]], tm_clubs: list[dict[str, str]]) -> dict[str, dict[str, str]]:
    tff_clubs: dict[str, str] = {}
    for player in players:
        tff_clubs.setdefault(player["kulup_id"], player["club_name"])
    mapping: dict[str, dict[str, str]] = {}
    used: set[str] = set()
    for kulup_id, tff_name in tff_clubs.items():
        wanted = club_tokens(tff_name)
        best = None
        best_score = 0.0
        for tm in tm_clubs:
            if tm["verein_id"] in used:
                continue
            have = club_tokens(tm["name"])
            if not wanted or not have:
                continue
            overlap = wanted & have
            score = len(overlap) / max(len(wanted), len(have))
            if wanted <= have or have <= wanted:
                score += 1
            if score > best_score:
                best = tm
                best_score = score
        if best and best_score >= 0.5:
            mapping[kulup_id] = best
            used.add(best["verein_id"])
    return mapping


def _assign_squad(tff_players: list[dict[str, str]], tm_players: list[dict[str, Any]]) -> int:
    pairs: list[tuple[float, dict[str, str], dict[str, Any]]] = []
    for player in tff_players:
        year = parse_year(player.get("birth_date"))
        for tm in tm_players:
            score = _name_score(player.get("name"), year, tm.get("transfermarkt_name"), tm.get("birth_year"))
            if score >= 6:
                pairs.append((score, player, tm))
    pairs.sort(key=lambda item: item[0], reverse=True)
    used_tff: set[str] = set()
    used_tm: set[str] = set()
    assigned = 0
    for score, player, tm in pairs:
        kisi = player["kisi_id"]
        tm_id = tm.get("transfermarkt_id")
        if kisi in used_tff or tm_id in used_tm:
            continue
        _apply_tm(player, tm)
        used_tff.add(kisi)
        if tm_id:
            used_tm.add(tm_id)
        assigned += 1
    return assigned


def _name_score(tff_name: str | None, tff_year: int | None, tm_name: str | None, tm_year: int | None) -> float:
    left = tokens(tff_name)
    right = tokens(tm_name)
    if not left or not right:
        return 0
    overlap = set(left) & set(right)
    score = 0.0
    if left[-1] == right[-1]:
        score += 5
    elif right[-1] in left or left[-1] in right:
        score += 3
    score += 2 * len(overlap)
    if overlap:
        score += len(overlap) / max(len(left), len(right))
    if tff_year and tm_year:
        if tff_year == tm_year:
            score += 8
        else:
            score -= 8
    return score


def _search_player(client: TransfermarktClient, player: dict[str, str]) -> dict[str, Any] | None:
    query = _search_query(player.get("name") or "")
    if not query:
        return None
    soup = client.get("schnellsuche/ergebnis/schnellsuche", query=query)
    results = parse_search_results(soup)
    if not results:
        return None
    year = parse_year(player.get("birth_date"))
    club = club_tokens(player.get("club_name"))
    scored = []
    for result in results:
        score = _name_score(player.get("name"), year, result.get("transfermarkt_name"), result.get("birth_year"))
        result_club = club_tokens(result.get("club_name"))
        if club and result_club and club & result_club:
            score += 6
        if year and result.get("age"):
            estimated = 2026 - int(result["age"])
            if abs(estimated - year) <= 1:
                score += 4
            elif abs(estimated - year) > 2:
                score -= 6
        scored.append((score, result))
    scored.sort(key=lambda item: item[0], reverse=True)
    if not scored or scored[0][0] < 8:
        return None
    best = scored[0][1]
    try:
        profile = parse_profile(client.get(best["transfermarkt_url"].replace(TM_BASE, "")))
        if profile.get("position"):
            best["position"] = profile["position"]
        if profile.get("photo_url"):
            best["photo_url"] = profile["photo_url"]
        if profile.get("market_value"):
            best["market_value"] = profile["market_value"]
            best["market_value_eur"] = profile["market_value_eur"]
    except Exception:
        pass
    return best


def _search_query(name: str) -> str:
    parts = tokens(name)
    if not parts:
        return ""
    if len(parts) <= 3:
        return " ".join(parts)
    # official long names: first + last usually works better on TM
    return f"{parts[0]} {parts[-1]}"


def _apply_tm(player: dict[str, Any], tm: dict[str, Any]) -> None:
    player["position"] = tm.get("position") or ""
    player["market_value"] = tm.get("market_value") or ""
    player["market_value_eur"] = tm.get("market_value_eur") if tm.get("market_value_eur") is not None else ""
    player["photo_url"] = tm.get("photo_url") or ""
    player["transfermarkt_id"] = tm.get("transfermarkt_id") or ""
    player["transfermarkt_name"] = tm.get("transfermarkt_name") or ""
    player["transfermarkt_url"] = tm.get("transfermarkt_url") or ""


def _position_from_cell(cell: Tag) -> str:
    table = cell.select_one("table.inline-table")
    if table is None:
        return ""
    rows = table.find_all("tr")
    if len(rows) >= 2:
        return rows[1].get_text(" ", strip=True)
    return ""


def _img_url(img: Tag | None) -> str:
    if img is None:
        return ""
    src = img.get("data-src") or img.get("src") or ""
    if src.startswith("data:"):
        src = img.get("data-src") or ""
    if not src:
        return ""
    return _upgrade_photo(urljoin(TM_BASE, src))


def _upgrade_photo(url: str | None) -> str:
    if not url or "default.jpg" in url:
        return ""
    return url.replace("/portrait/small/", "/portrait/medium/")


def _photo_suffix(url: str) -> str:
    path = url.split("?", 1)[0]
    suffix = Path(path).suffix.lower()
    return suffix if suffix in {".jpg", ".jpeg", ".png", ".webp"} else ".jpg"


def _clean(text: str | None) -> str:
    return re.sub(r"\s+", " ", (text or "").replace("\xa0", " ")).strip()


def _first_group(pattern: re.Pattern[str], text: str | None) -> str | None:
    if not text:
        return None
    match = pattern.search(text)
    return match.group(1) if match else None


def _to_int(text: str | None) -> int | None:
    if not text or not re.fullmatch(r"-?\d+", text):
        return None
    return int(text)


def _read_csv(path: Path) -> list[dict[str, str]]:
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def _write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    extra = [
        "position",
        "market_value",
        "market_value_eur",
        "photo_url",
        "photo_file",
        "transfermarkt_id",
        "transfermarkt_name",
        "transfermarkt_url",
    ]
    base = [key for key in rows[0].keys() if key not in extra] if rows else []
    fieldnames = base + extra
    with path.open("w", encoding="utf-8-sig", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def _update_json(path: Path, players: list[dict[str, Any]]) -> None:
    if not path.exists():
        return
    payload = json.loads(path.read_text(encoding="utf-8"))
    by_id = {row["kisi_id"]: row for row in players}
    fields = (
        "position",
        "market_value",
        "market_value_eur",
        "photo_url",
        "photo_file",
        "transfermarkt_id",
        "transfermarkt_name",
        "transfermarkt_url",
    )
    for club in payload.get("clubs") or []:
        for player in club.get("players") or []:
            extra = by_id.get(str(player.get("kisi_id")))
            if not extra:
                continue
            for field in fields:
                if extra.get(field) not in (None, ""):
                    player[field] = extra[field]
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
