"""Nearby public establishments from the OpenStreetMap Overpass API.

Only tags that exist in OSM are surfaced. Opening hours are shown as tagged
text; the app never turns them into an "open now" claim because time zone and
holiday exceptions are not verified.

The public Overpass service is a shared, keyless service. It can queue a
request for 30 seconds or more. To use it fairly:

* alternative routes are looked up in ONE request per calculation,
* results are cached for two minutes,
* failures are reported, never replaced with made-up places.
"""

from __future__ import annotations

import hashlib
import logging
from dataclasses import dataclass, field

import httpx

from app.config import Settings
from app.schemas import Coordinate, Establishment
from app.services.cache import TTLCache
from app.services.crowd import CrowdService
from app.services.geo import point_to_route_distance_m, sample_along

logger = logging.getLogger(__name__)

MAX_RESULTS = 50
TAG_KEYS = ["amenity", "shop", "public_transport"]

CATEGORY_LABELS = {
    "pharmacy": "Pharmacy",
    "cafe": "Cafe",
    "restaurant": "Restaurant",
    "fast_food": "Fast food",
    "bus_station": "Bus station",
    "bus_stop": "Bus stop",
    "toilets": "Public toilet",
    "drinking_water": "Drinking water",
    "bank": "Bank",
    "atm": "ATM",
    "police": "Police station",
    "hospital": "Hospital",
    "convenience": "Convenience shop",
    "supermarket": "Supermarket",
    "bakery": "Bakery",
    "clothes": "Clothing shop",
    "kiosk": "Kiosk",
    "marketplace": "Market",
    "fuel": "Fuel station",
    "library": "Library",
    "community_centre": "Community centre",
    "place_of_worship": "Place of worship",
    "bench": "Bench",
    "parking": "Parking",
    "bicycle_parking": "Bicycle parking",
    "post_box": "Post box",
    "school": "School",
    "university": "University",
    "theatre": "Theatre",
    "cinema": "Cinema",
}

# Values that are useful as "public establishment" for this app. Anything else
# is filtered out after download to keep the payload small.
RELEVANT_VALUES = {
    "amenity": {
        "pharmacy",
        "cafe",
        "restaurant",
        "fast_food",
        "bank",
        "atm",
        "toilets",
        "drinking_water",
        "bus_station",
        "police",
        "hospital",
        "library",
        "community_centre",
        "marketplace",
        "fuel",
        "place_of_worship",
        "school",
        "university",
        "theatre",
        "cinema",
        "post_office",
    },
    "shop": None,  # any shop is useful
    "public_transport": {"station", "platform", "stop_position"},
}


@dataclass
class EstablishmentsResult:
    establishments: list[Establishment]
    truncated: bool = False
    sources: list[str] = field(default_factory=list)


@dataclass
class OverpassElement:
    osm_type: str
    osm_id: int
    tags: dict
    lat: float
    lon: float


class OverpassError(RuntimeError):
    pass


def _is_relevant(tags: dict) -> bool:
    for key, allowed in RELEVANT_VALUES.items():
        value = tags.get(key)
        if value is None:
            continue
        if allowed is None or value in allowed:
            return True
    return tags.get("highway") == "bus_stop"


def _classify(tags: dict) -> tuple[str, str | None, str]:
    """Return (group, subcategory, human label) for an OSM element."""
    amenity = tags.get("amenity")
    shop = tags.get("shop")
    highway = tags.get("highway")
    public_transport = tags.get("public_transport")

    if amenity == "bus_station" or public_transport == "station":
        return "transport", amenity or public_transport, "Bus or transport station"
    if highway == "bus_stop" or public_transport in {"platform", "stop_position"}:
        return "transport", "bus_stop", "Bus stop"
    if amenity in {
        "pharmacy",
        "toilets",
        "drinking_water",
        "police",
        "hospital",
        "library",
        "community_centre",
    }:
        return (
            "facility",
            amenity,
            CATEGORY_LABELS.get(amenity, amenity.replace("_", " ").title()),
        )
    if amenity in {"cafe", "restaurant", "fast_food", "bank", "atm", "marketplace", "fuel"}:
        return (
            "public_place",
            amenity,
            CATEGORY_LABELS.get(amenity, amenity.replace("_", " ").title()),
        )
    if shop:
        return "shop", shop, CATEGORY_LABELS.get(shop, f"{shop.replace('_', ' ').title()} shop")
    return "other", amenity or shop, "Public place"


class OverpassService:
    data_source = "OpenStreetMap via Overpass API"

    def __init__(self, settings: Settings, cache: TTLCache, crowd: CrowdService) -> None:
        self._settings = settings
        self._cache = cache
        self._crowd = crowd
        self._preferred_index = 0

    # ---------------------------------------------------------------- querying

    def _build_query(self, geometries: list[list[Coordinate]], radius_m: int) -> str:
        """One query for all geometries: Overpass queues per request, not per
        statement, so this saves a lot of waiting time."""
        parts: list[str] = []
        for geometry in geometries:
            line = ",".join(
                f"{p.lat:.5f},{p.lon:.5f}" for p in sample_along(geometry, 6)
            )
            for key in TAG_KEYS:
                parts.append(f'nwr(around:{radius_m},{line})["{key}"];')
            parts.append(f'nwr(around:{radius_m},{line})["highway"="bus_stop"];')
        body = "".join(parts)
        limit = min(1000, MAX_RESULTS * 4 * max(1, len(geometries)))
        return f"[out:json][timeout:55];({body});out center tags {limit};"

    async def _query(self, query: str) -> list[OverpassElement]:
        endpoints = self._settings.overpass_endpoints
        if self._preferred_index and self._preferred_index < len(endpoints):
            endpoints = endpoints[self._preferred_index:] + endpoints[: self._preferred_index]

        payload = None
        last_error = "The OpenStreetMap data service did not respond."
        for endpoint in endpoints:
            try:
                async with httpx.AsyncClient(
                    timeout=self._settings.http_timeout_seconds
                ) as client:
                    response = await client.post(
                        endpoint,
                        data={"data": query},
                        headers={"User-Agent": self._settings.contact_user_agent},
                    )
            except httpx.HTTPError as exc:
                logger.warning("Overpass endpoint %s failed: %s", endpoint, type(exc).__name__)
                last_error = "The OpenStreetMap data service did not respond."
                continue

            if response.status_code != 200:
                logger.warning("Overpass returned status %s", response.status_code)
                last_error = (
                    f"The OpenStreetMap data service returned HTTP {response.status_code}."
                )
                continue
            try:
                payload = response.json()
            except ValueError:
                logger.warning("Overpass returned a non-JSON body")
                last_error = "The OpenStreetMap data service returned invalid JSON."
                payload = None
                continue
            if isinstance(payload, dict) and "elements" in payload:
                self._preferred_index = self._settings.overpass_endpoints.index(endpoint)
                break
            payload = None
            last_error = "The OpenStreetMap data service returned incomplete JSON."

        if payload is None:
            raise OverpassError(last_error)

        elements: list[OverpassElement] = []
        for element in payload.get("elements", []):
            tags = element.get("tags") or {}
            lat = element.get("lat") or (element.get("center") or {}).get("lat")
            lon = element.get("lon") or (element.get("center") or {}).get("lon")
            if lat is None or lon is None or not _is_relevant(tags):
                continue
            elements.append(
                OverpassElement(
                    osm_type=element.get("type", "node"),
                    osm_id=int(element.get("id", 0)),
                    tags=tags,
                    lat=float(lat),
                    lon=float(lon),
                )
            )
        return elements

    def _cache_key(self, geometries: list[list[Coordinate]], radius_m: int) -> str:
        raw = f"r{radius_m}|" + "|".join(
            ",".join(f"{p.lat:.4f},{p.lon:.4f}" for p in sample_along(geometry, 6))
            for geometry in geometries
        )
        return "overpass:" + hashlib.sha256(raw.encode()).hexdigest()[:24]

    # ----------------------------------------------------------------- public

    async def get_contexts(
        self, geometries: list[list[Coordinate]], radius_m: int = 120
    ) -> list[EstablishmentsResult]:
        """Nearby establishments for each geometry, from one Overpass request."""
        key = self._cache_key(geometries, radius_m)
        cached = self._cache.get(key)
        if cached is not None:
            return cached

        elements = await self._query(self._build_query(geometries, radius_m))

        results: list[EstablishmentsResult] = []
        for geometry in geometries:
            candidates: list[tuple[float, OverpassElement]] = []
            for element in elements:
                distance = point_to_route_distance_m(element.lat, element.lon, geometry)
                if distance > radius_m * 1.5:
                    continue
                candidates.append((distance, element))
            candidates.sort(key=lambda item: item[0])
            truncated = len(candidates) > MAX_RESULTS

            establishments: list[Establishment] = []
            for distance, element in candidates[:MAX_RESULTS]:
                _group, subcategory, label = _classify(element.tags)
                name = element.tags.get("name") or element.tags.get("operator")
                hours = element.tags.get("opening_hours")
                crowd = await self._crowd.lookup(
                    osm_key=f"{element.osm_type}/{element.osm_id}",
                    name=name,
                    lat=element.lat,
                    lon=element.lon,
                )
                establishments.append(
                    Establishment(
                        id=f"{element.osm_type}/{element.osm_id}",
                        name=name,
                        category=label,
                        subcategory=subcategory,
                        lat=element.lat,
                        lon=element.lon,
                        distance_from_route_m=round(distance, 1),
                        opening_hours=hours,
                        opening_status="tagged" if hours else "untagged",
                        verified=bool(hours),
                        crowd=crowd,
                    )
                )
            results.append(
                EstablishmentsResult(
                    establishments=establishments,
                    truncated=truncated,
                    sources=[self.data_source, *self._crowd.sources],
                )
            )

        self._cache.set(key, results)
        logger.info(
            "Overpass returned %s elements for %s route(s)",
            len(elements),
            len(geometries),
        )
        return results

    async def get_establishments(
        self, geometry: list[Coordinate], radius_m: int = 120
    ) -> EstablishmentsResult:
        results = await self.get_contexts([geometry], radius_m)
        return results[0]
