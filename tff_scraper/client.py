from __future__ import annotations

import time
from typing import Any
from urllib.parse import urljoin

import requests
from bs4 import BeautifulSoup

BASE_URL = "https://www.tff.org/"
ENCODING = "windows-1254"
DEFAULT_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36"
    ),
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
    "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.8",
}


class TffClient:
    """HTTP helper for TFF's ASP.NET pages (Windows-1254 + ViewState postbacks)."""

    def __init__(self, delay: float = 0.6, timeout: int = 45, retries: int = 3) -> None:
        self.delay = delay
        self.timeout = timeout
        self.retries = retries
        self.session = requests.Session()
        self.session.headers.update(DEFAULT_HEADERS)
        self._last_request_at = 0.0

    def get(self, path: str, **params: Any) -> BeautifulSoup:
        url = urljoin(BASE_URL, path)
        return self._request("GET", url, params=params or None)

    def post_form(
        self,
        soup: BeautifulSoup,
        extra: dict[str, str] | None = None,
        action: str | None = None,
    ) -> BeautifulSoup:
        form = soup.find("form", id="aspnetForm")
        if form is None:
            raise RuntimeError("ASP.NET form not found")
        payload = _form_payload(form)
        if extra:
            payload.update(extra)
        href = action or form.get("action") or "./Default.aspx"
        url = urljoin(BASE_URL, href)
        return self._request("POST", url, data=payload)

    def _request(self, method: str, url: str, **kwargs: Any) -> BeautifulSoup:
        last_error: Exception | None = None
        for attempt in range(1, self.retries + 1):
            self._throttle()
            try:
                response = self.session.request(method, url, timeout=self.timeout, **kwargs)
                response.raise_for_status()
                html = response.content.decode(ENCODING, errors="replace")
                return BeautifulSoup(html, "lxml")
            except (requests.RequestException, OSError) as exc:
                last_error = exc
                time.sleep(min(2.0 * attempt, 8.0))
        raise RuntimeError(f"{method} {url} failed after {self.retries} tries") from last_error

    def _throttle(self) -> None:
        if self.delay <= 0:
            return
        wait = self._last_request_at + self.delay - time.monotonic()
        if wait > 0:
            time.sleep(wait)
        self._last_request_at = time.monotonic()


def _form_payload(form: BeautifulSoup) -> dict[str, str]:
    payload: dict[str, str] = {}
    for inp in form.find_all("input"):
        name = inp.get("name")
        if not name:
            continue
        kind = (inp.get("type") or "text").lower()
        if kind in {"submit", "button", "image"}:
            continue
        payload[name] = inp.get("value") or ""
    return payload


def absolute_url(href: str | None) -> str | None:
    if not href:
        return None
    return urljoin(BASE_URL, href)
