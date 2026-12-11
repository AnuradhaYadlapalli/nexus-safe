"""Crowd-activity integration point.

Honest status of this feature:

* There is no verified *free* pedestrian crowd-density API that allows this
  kind of use, so the default provider is ``unknown``. The app shows
  "Unknown" instead of a made-up number.
* A paid provider can be wired in through ``lookup_live`` when
  ``CROWD_PROVIDER_API_KEY`` and ``CROWD_PROVIDER_URL`` are set. The current
  implementation documents the expected contract and returns ``unknown``
  because no provider contract has been signed. It never invents live data.
* ``demo`` values exist only when ``DEMO_CROWD_DATA=true``. They are
  deterministic, derived from a hash of the OSM id, and always labelled
  "Demo" in the app. They must not be shipped as live information.
* Vehicle traffic is never used as a substitute for pedestrian density.
"""

from __future__ import annotations

import hashlib
import logging

import httpx

from app.config import Settings
from app.schemas import CrowdInfo, CrowdStatus

logger = logging.getLogger(__name__)

UNKNOWN_NOTE = "No verified crowd data available for this place."
DEMO_NOTE = "Demo data only. Not live. For interface preview."
LIVE_NOTE = "Live crowd estimate from a configured provider."


class CrowdService:
    def __init__(self, settings: Settings) -> None:
        self._settings = settings

    @property
    def sources(self) -> list[str]:
        if self._settings.demo_crowd_data:
            return ["Demo crowd generator (clearly labelled demo data)"]
        if self._settings.crowd_provider_api_key and self._settings.crowd_provider_url:
            return ["Configured crowd provider"]
        return ["Crowd provider: not configured"]

    @property
    def provider_name(self) -> str:
        if self._settings.demo_crowd_data:
            return "demo"
        if self._settings.crowd_provider_api_key and self._settings.crowd_provider_url:
            return "configured-provider"
        return "none"

    async def lookup_live(self, name: str | None, lat: float, lon: float) -> CrowdInfo | None:
        """Call the configured provider, if any.

        Contract expected from the provider (placeholder, not implemented
        because no API has been agreed):
            GET {CROWD_PROVIDER_URL}?lat=..&lon=..&name=..
            -> {"status": "live"|"usual", "level": "low"|"moderate"|"high"}
        """
        if not (self._settings.crowd_provider_api_key and self._settings.crowd_provider_url):
            return None
        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                response = await client.get(
                    self._settings.crowd_provider_url,
                    params={"lat": round(lat, 5), "lon": round(lon, 5), "name": name or ""},
                    headers={
                        "Authorization": f"Bearer {self._settings.crowd_provider_api_key}",
                        "User-Agent": self._settings.contact_user_agent,
                    },
                )
            if response.status_code != 200:
                logger.info("Crowd provider returned status %s", response.status_code)
                return None
            data = response.json()
            status = CrowdStatus(data.get("status", "unknown"))
            if status not in {CrowdStatus.live, CrowdStatus.usual}:
                return None
            level = data.get("level")
            if level not in {"low", "moderate", "high", None}:
                return None
            return CrowdInfo(
                status=status,
                level=level,
                provider="configured-provider",
                note=LIVE_NOTE if status is CrowdStatus.live else "Usual pattern from the provider.",
            )
        except (httpx.HTTPError, ValueError, KeyError):
            logger.info("Crowd provider unavailable; returning unknown")
            return None

    async def lookup(
        self, osm_key: str, name: str | None, lat: float, lon: float
    ) -> CrowdInfo:
        live = await self.lookup_live(name=name, lat=lat, lon=lon)
        if live is not None:
            return live

        if self._settings.demo_crowd_data:
            digest = hashlib.sha256(osm_key.encode()).digest()[0]
            level = ["low", "moderate", "high"][digest % 3]
            return CrowdInfo(
                status=CrowdStatus.demo, level=level, provider="demo", note=DEMO_NOTE
            )

        return CrowdInfo(
            status=CrowdStatus.unknown, level=None, provider=None, note=UNKNOWN_NOTE
        )
