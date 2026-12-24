from __future__ import annotations

import re
from typing import Any
from urllib.parse import parse_qs, urljoin, urlparse

from bs4 import BeautifulSoup, Tag

from .client import BASE_URL, absolute_url

KISI_RE = re.compile(r"kisiI[dD]=(\d+)", re.I)
KULUP_RE = re.compile(r"kulupI[dD]=(\d+)", re.I)
RANK_RE = re.compile(r"^\s*(\d+)\.(.+)$")
EMPTY_KIT = re.compile(r"bosforma", re.I)


def parse_standings(soup: BeautifulSoup) -> list[dict[str, Any]]:
    links = soup.find_all("a", id=lambda value: value and value.endswith("lnkTakim"))
    if not links:
        table = soup.select_one("table.s-table")
        links = table.find_all("a", href=KULUP_RE) if table else []
    if not links:
        raise RuntimeError("Süper Lig standings table not found")

    clubs: list[dict[str, Any]] = []
    seen: set[str] = set()
    for link in links:
        row = link.find_parent("tr")
        if row is None:
            continue
        kulup_id = _query_id(link.get("href"), "kulupID", "kulupId")
        if not kulup_id or kulup_id in seen:
            continue
        seen.add(kulup_id)
        raw_name = clean_text(link.get_text())
        rank, name = _split_rank(raw_name)
        cells = [clean_text(td.get_text()) for td in row.find_all("td")]
        stats = cells[1:9] if len(cells) >= 9 else []
        clubs.append(
            {
                "kulup_id": kulup_id,
                "name": name or raw_name,
                "position": _to_int(rank),
                "played": _nth_int(stats, 0),
                "won": _nth_int(stats, 1),
                "drawn": _nth_int(stats, 2),
                "lost": _nth_int(stats, 3),
                "goals_for": _nth_int(stats, 4),
                "goals_against": _nth_int(stats, 5),
                "goal_diff": _nth_int(stats, 6),
                "points": _nth_int(stats, 7),
                "url": absolute_url(link.get("href")),
            }
        )
    if not clubs:
        raise RuntimeError("No Süper Lig clubs found on standings page")
    return clubs


def parse_club_page(soup: BeautifulSoup, kulup_id: str) -> dict[str, Any]:
    info = _labeled_map(_club_info_table(soup))
    name = clean_text(_id_text(soup, "lnkKulup") or soup.title.get_text() if soup.title else "")
    name = re.sub(r"\s*-\s*Kulüp Bilgileri.*$", "", name, flags=re.I).strip()

    logo = soup.find("img", id=lambda value: value and value.endswith("_dtKulupBilgisi_ad"))
    website = soup.find("a", id=lambda value: value and value.endswith("lnkWeb"))

    return {
        "kulup_id": kulup_id,
        "name": name or info.get("kulüp"),
        "club_code": info.get("kulüp kodu"),
        "address": info.get("adres"),
        "city": info.get("şehir"),
        "region": info.get("bölge"),
        "phone": info.get("telefon"),
        "fax": info.get("faks"),
        "president": info.get("başkan"),
        "website": website.get("href") if website else None,
        "logo_url": _abs_src(logo),
        "stadium": parse_stadium(soup),
        "kits": parse_kits(soup),
        "url": f"{BASE_URL}Default.aspx?pageId=28&kulupID={kulup_id}",
    }


def parse_stadium(soup: BeautifulSoup) -> dict[str, Any] | None:
    table = soup.find(id=lambda value: value and "dtStadBilgisi" in value)
    if table is None:
        return None
    values = _labeled_map(table)
    name = clean_text(_id_text(table, "Label2"))
    photos = []
    for img in table.find_all("img"):
        src = _abs_src(img)
        if src and "StadResimleri" in src:
            photos.append(src.replace("_t.JPG", ".JPG").replace("_t.jpg", ".jpg"))
    if not name and not values:
        return None
    return {
        "name": name,
        "capacity": _to_int(values.get("seyirci kapasitesi")),
        "city": values.get("şehir"),
        "description": values.get("açıklama"),
        "pitch_size": values.get("oyun alanı ölçüsü"),
        "surface": values.get("zemin türü"),
        "lighting": values.get("ışıklandırma"),
        "seating": values.get("koltuklandırma"),
        "disabled_tribune": values.get("engelli tribünü"),
        "cctv": values.get("kapalı devre kamera sistemi"),
        "photos": photos,
    }


def parse_kits(soup: BeautifulSoup) -> list[dict[str, str]]:
    kits: list[dict[str, str]] = []
    seen: set[str] = set()
    for img in soup.find_all("img"):
        src = img.get("src") or ""
        if "KulupForma" not in src or EMPTY_KIT.search(src):
            continue
        url = _abs_src(img)
        if not url or url in seen:
            continue
        seen.add(url)
        kits.append(
            {
                "url": url,
                "kind": _kit_kind(src),
            }
        )
    return kits


def parse_roster(soup: BeautifulSoup) -> list[dict[str, str]]:
    grid = soup.find(id=lambda value: value and value.endswith("grdKadro"))
    root = grid or soup
    players: list[dict[str, str]] = []
    seen: set[str] = set()
    for link in root.find_all("a", href=KISI_RE):
        kisi_id = _query_id(link.get("href"), "kisiId", "kisiID")
        name = clean_text(link.get_text())
        if not kisi_id or kisi_id in seen or not name:
            continue
        seen.add(kisi_id)
        players.append(
            {
                "kisi_id": kisi_id,
                "name": name,
                "url": absolute_url(link.get("href")) or "",
            }
        )
    return players


def parse_player(soup: BeautifulSoup, kisi_id: str) -> dict[str, Any]:
    personal = soup.find(id=lambda value: value and value.endswith("oyuncuBilgileri"))
    values = _labeled_map(personal) if personal else {}
    name = clean_text(_id_text(soup, "lblAdi")) or values.get("adı")
    photo = None
    if personal:
        img = personal.find("img")
        src = _abs_src(img)
        if src and "simgeFutbolcu" not in src:
            photo = src

    license_table = soup.find(id=lambda value: value and "oyuncuLisansBilgileri" in value)
    license_values = _labeled_map(license_table) if license_table else {}

    return {
        "kisi_id": kisi_id,
        "name": name,
        "birth_place": values.get("doğum yeri"),
        "birth_date": values.get("doğum tarihi"),
        "nationality": values.get("uyruk"),
        "agent": values.get("futbolcu menajeri"),
        "license_no": license_values.get("lisans no"),
        "licensed_club": license_values.get("kulüp"),
        "contract_start": license_values.get("sözleşme başlangıç t."),
        "contract_end": license_values.get("sözleşme bitiş t."),
        "abroad_exit_date": license_values.get("yurt dışına çıkış t."),
        "photo_url": photo,
        "career": parse_career(soup),
        "url": f"{BASE_URL}Default.aspx?pageId=30&kisiId={kisi_id}",
    }


def parse_career(soup: BeautifulSoup) -> list[dict[str, Any]]:
    table = soup.find("table", id=lambda value: value and "grdTakimlar" in value)
    if table is None:
        return []
    rows = []
    for row in table.select("tbody tr"):
        cells = row.find_all("td")
        if len(cells) < 6:
            continue
        link = cells[0].find("a")
        team = clean_text(link.get_text() if link else cells[0].get_text())
        rows.append(
            {
                "team": team or None,
                "kulup_id": _query_id(link.get("href") if link else None, "kulupId", "kulupID"),
                "contract_start": _empty_to_none(clean_text(cells[1].get_text())),
                "contract_end": _empty_to_none(clean_text(cells[2].get_text())),
                "license_type": _empty_to_none(clean_text(cells[3].get_text())),
                "license_date": _empty_to_none(clean_text(cells[4].get_text())),
                "abroad_exit_date": _empty_to_none(clean_text(cells[5].get_text())),
            }
        )
    return rows


def roster_button_name(soup: BeautifulSoup) -> str:
    button = soup.find("input", id=lambda value: value and value.endswith("btnAra"))
    if button is None or not button.get("name"):
        raise RuntimeError("Roster search button not found")
    return button["name"]


def clean_text(value: str | None) -> str:
    if not value:
        return ""
    text = value.replace("\xa0", " ").replace("\r", " ")
    text = re.sub(r"\s+", " ", text).strip()
    text = re.sub(r"^:\s*", "", text)
    text = re.sub(r"\s*:\s*$", "", text)
    return text


def _club_info_table(soup: BeautifulSoup) -> Tag | None:
    return soup.find(id=lambda value: value and "dtKulupBilgisi" in value)


def _labeled_map(root: Tag | None) -> dict[str, str]:
    if root is None:
        return {}
    values: dict[str, str] = {}
    for row in root.find_all("tr"):
        cells = [clean_text(td.get_text()) for td in row.find_all("td", recursive=False)]
        cells = [cell for cell in cells if cell and cell != ":"]
        if len(cells) < 2:
            continue
        label, value = cells[0], cells[1]
        if _looks_like_label(label):
            values[_normalize_label(label)] = value
    return values


def _looks_like_label(text: str) -> bool:
    return len(text) <= 40 and not text.isdigit()


def _normalize_label(text: str) -> str:
    return clean_text(text).casefold()


def _id_text(root: Tag | BeautifulSoup, suffix: str) -> str:
    node = root.find(id=lambda value: value and value.endswith(suffix))
    return clean_text(node.get_text()) if node else ""


def _query_id(href: str | None, *keys: str) -> str | None:
    if not href:
        return None
    query = parse_qs(urlparse(href).query)
    lowered = {key.lower(): values for key, values in query.items()}
    for key in keys:
        values = lowered.get(key.lower())
        if values and values[0]:
            return values[0]
    return None


def _split_rank(name: str) -> tuple[str | None, str]:
    match = RANK_RE.match(name)
    if not match:
        return None, name
    return match.group(1), match.group(2).strip()


def _to_int(value: str | None) -> int | None:
    if value is None:
        return None
    text = str(value).replace(".", "").replace(",", "").strip()
    if re.fullmatch(r"-?\d+", text):
        return int(text)
    return None


def _nth_int(values: list[str], index: int) -> int | None:
    if index >= len(values):
        return None
    return _to_int(values[index])


def _empty_to_none(value: str) -> str | None:
    return value or None


def _abs_src(img: Tag | None) -> str | None:
    if img is None:
        return None
    src = img.get("src")
    if not src:
        return None
    return urljoin(BASE_URL, src.replace("\\", "/"))


def _kit_kind(src: str) -> str:
    filename = src.rsplit("/", 1)[-1].split("?", 1)[0]
    codes = {
        "_I_1_": "home_1",
        "_I_2_": "home_2",
        "_D_1_": "away_1",
        "_D_2_": "away_2",
        "_Y_1_": "third",
        "_IA_1_": "home_1_back",
        "_IA_2_": "home_2_back",
        "_DA_1_": "away_1_back",
        "_DA_2_": "away_2_back",
        "_YA_1_": "third_back",
        "_K_1_": "gk_1",
        "_K_2_": "gk_2",
        "_K_3_": "gk_3",
        "_KA_1_": "gk_1_back",
        "_KA_2_": "gk_2_back",
        "_KA_3_": "gk_3_back",
    }
    for code, kind in codes.items():
        if code in filename:
            piece = "shirt" if filename.endswith("_F_150.png") or "_F_" in filename else (
                "shorts" if "_S_" in filename else "socks" if "_K_" in filename else "kit"
            )
            return f"{kind}_{piece}"
    return "kit"
