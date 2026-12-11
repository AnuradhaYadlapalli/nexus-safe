"""Geometry helpers. Distances are straight-line (haversine), not walking distance."""

from __future__ import annotations

import math

from app.schemas import Coordinate

EARTH_RADIUS_M = 6371000.0


def haversine_m(a_lat: float, a_lon: float, b_lat: float, b_lon: float) -> float:
    p1, p2 = math.radians(a_lat), math.radians(b_lat)
    dp = p2 - p1
    dl = math.radians(b_lon - a_lon)
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(min(1.0, h)))


def point_to_route_distance_m(lat: float, lon: float, geometry: list[Coordinate]) -> float:
    """Approximate distance from a point to a route polyline.

    For every segment the perpendicular foot is computed in a local flat
    projection. Good to a few metres at city scale.
    """
    if not geometry:
        return float("inf")
    best = float("inf")
    cos_lat = math.cos(math.radians(lat))
    for start, end in zip(geometry, geometry[1:]):
        ax = (start.lon - lon) * 111320.0 * cos_lat
        ay = (start.lat - lat) * 110540.0
        bx = (end.lon - lon) * 111320.0 * cos_lat
        by = (end.lat - lat) * 110540.0
        dx, dy = bx - ax, by - ay
        seg_len_sq = dx * dx + dy * dy
        if seg_len_sq == 0:
            t = 0.0
        else:
            t = max(0.0, min(1.0, -(ax * dx + ay * dy) / seg_len_sq))
        px, py = ax + t * dx, ay + t * dy
        best = min(best, math.hypot(px, py))
    if len(geometry) == 1:
        best = haversine_m(lat, lon, geometry[0].lat, geometry[0].lon)
    return best


def sample_along(geometry: list[Coordinate], count: int) -> list[Coordinate]:
    """Return evenly spaced points along the polyline, endpoints included."""
    if len(geometry) <= count:
        return list(geometry)
    step = (len(geometry) - 1) / (count - 1)
    return [geometry[round(i * step)] for i in range(count)]


def route_length_m(geometry: list[Coordinate]) -> float:
    total = 0.0
    for a, b in zip(geometry, geometry[1:]):
        total += haversine_m(a.lat, a.lon, b.lat, b.lon)
    return total
