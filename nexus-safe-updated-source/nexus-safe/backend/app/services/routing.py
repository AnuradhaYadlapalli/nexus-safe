"""Walking route alternatives from an OSRM-compatible foot routing service.

The default endpoint is the public FOSSGIS OSRM instance with the foot
profile. It is free and keyless, but it is a shared community service: it may
rate limit or be unavailable. When that happens the endpoint returns a clear
502 error instead of invented routes.
"""

from __future__ import annotations

import hashlib
import logging
from datetime import datetime, timezone

import httpx

from app.config import Settings
from app.schemas import Coordinate, RouteOption, RouteRequest
from app.services.cache import TTLCache

logger = logging.getLogger(__name__)


class RoutingError(RuntimeError):
    pass


class RoutingService:
    provider_name = "OSRM foot profile (OpenStreetMap / FOSSGIS)"

    def __init__(self, settings: Settings, cache: TTLCache) -> None:
        self._settings = settings
        self._cache = cache

    def _key(self, req: RouteRequest) -> str:
        raw = f"{req.origin.lat:.5f},{req.origin.lon:.5f}->{req.destination.lat:.5f},{req.destination.lon:.5f}:{req.alternatives}"
        return "routes:" + hashlib.sha256(raw.encode()).hexdigest()[:24]

    async def get_routes(self, req: RouteRequest) -> list[RouteOption]:
        cached = self._cache.get(self._key(req))
        if cached is not None:
            return cached

        coords = (
            f"{req.origin.lon:.6f},{req.origin.lat:.6f};"
            f"{req.destination.lon:.6f},{req.destination.lat:.6f}"
        )
        url = f"{self._settings.routing_base_url}/{coords}"
        params = {
            "alternatives": req.alternatives if req.alternatives > 1 else "false",
            "geometries": "geojson",
            "overview": "full",
            "steps": "false",
            "annotations": "false",
        }
        headers = {"User-Agent": self._settings.contact_user_agent}
        try:
            async with httpx.AsyncClient(timeout=self._settings.http_timeout_seconds) as client:
                response = await client.get(url, params=params, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning("Routing request failed: %s", type(exc).__name__)
            raise RoutingError("The walking routing service did not respond.") from exc

        if response.status_code != 200:
            logger.warning("Routing service returned status %s", response.status_code)
            raise RoutingError(
                f"The walking routing service returned HTTP {response.status_code}."
            )

        try:
            payload = response.json()
        except ValueError as exc:
            raise RoutingError("The walking routing service returned invalid JSON.") from exc

        if payload.get("code") != "Ok" or not payload.get("routes"):
            raise RoutingError("No walking route was found for these points.")

        routes: list[RouteOption] = []
        for index, route in enumerate(payload["routes"][:3]):
            geometry = [
                Coordinate(lat=point[1], lon=point[0])
                for point in route.get("geometry", {}).get("coordinates", [])
            ]
            if len(geometry) < 2:
                continue
            routes.append(
                RouteOption(
                    id=f"route-{index + 1}",
                    distance_m=round(float(route.get("distance", 0.0)), 1),
                    duration_s=round(float(route.get("duration", 0.0)), 1),
                    geometry=geometry,
                )
            )

        if not routes:
            raise RoutingError("The routing service returned routes without geometry.")

        self._cache.set(self._key(req), routes)
        logger.info("Routes computed: %s alternatives", len(routes))
        return routes


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")
