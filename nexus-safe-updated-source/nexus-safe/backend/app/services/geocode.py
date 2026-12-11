"""Destination search through Nominatim. Proxied so the app sends no raw
coordinates to a third party and a proper User-Agent is always used."""

from __future__ import annotations

import logging

import httpx

from app.config import Settings
from app.schemas import GeocodeResult
from app.services.cache import TTLCache

logger = logging.getLogger(__name__)


class GeocodeError(RuntimeError):
    pass


class GeocodeService:
    def __init__(self, settings: Settings, cache: TTLCache) -> None:
        self._settings = settings
        self._cache = cache

    async def search(self, query: str, limit: int = 5) -> list[GeocodeResult]:
        cleaned = " ".join(query.split())[:200]
        if len(cleaned) < 2:
            raise GeocodeError("Enter at least two characters.")
        key = f"geocode:{cleaned.lower()}:{limit}"
        cached = self._cache.get(key)
        if cached is not None:
            return cached

        try:
            async with httpx.AsyncClient(timeout=self._settings.http_timeout_seconds) as client:
                response = await client.get(
                    f"{self._settings.nominatim_url}/search",
                    params={
                        "q": cleaned,
                        "format": "jsonv2",
                        "limit": limit,
                        "addressdetails": 0,
                    },
                    headers={"User-Agent": self._settings.contact_user_agent},
                )
        except httpx.HTTPError as exc:
            logger.warning("Nominatim request failed: %s", type(exc).__name__)
            raise GeocodeError("The destination search service did not respond.") from exc

        if response.status_code != 200:
            raise GeocodeError(
                f"The destination search service returned HTTP {response.status_code}."
            )
        try:
            payload = response.json()
        except ValueError as exc:
            raise GeocodeError("The destination search service returned invalid JSON.") from exc

        results = [
            GeocodeResult(
                display_name=item.get("display_name", ""),
                lat=float(item["lat"]),
                lon=float(item["lon"]),
            )
            for item in payload
            if item.get("lat") and item.get("lon")
        ]
        self._cache.set(key, results, ttl_seconds=600)
        return results
