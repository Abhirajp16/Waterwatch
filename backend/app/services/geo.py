"""
Geographical helpers: distance, nearby search, address formatting.

Works identically on SQLite (demo mode) and SAP HANA Cloud.
For HANA Cloud deployments the same maths can be pushed down to native
ST_ spatial functions - see README "Spatial analysis in SAP HANA".
"""
from __future__ import annotations

import math
from typing import Iterable, Sequence

EARTH_RADIUS_M = 6_371_000.0


def haversine_m(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Great-circle distance in metres."""
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlmb = math.radians(lng2 - lng1)
    a = math.sin(dphi / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dlmb / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(a))


def to_wkt(lat: float, lng: float) -> str:
    """WKT POINT for SAP HANA ST_GeomFromText / ST_Point."""
    return f"POINT({lng} {lat})"


def bounding_box(lat: float, lng: float, radius_m: float) -> tuple[float, float, float, float]:
    """(min_lat, max_lat, min_lng, max_lng) that fully contains the circle."""
    dlat = math.degrees(radius_m / EARTH_RADIUS_M)
    cos_lat = max(math.cos(math.radians(lat)), 1e-6)
    dlng = math.degrees(radius_m / (EARTH_RADIUS_M * cos_lat))
    return lat - dlat, lat + dlat, lng - dlng, lng + dlng


def area_label(address: str | None, fallback: str = "Unknown area") -> str:
    """Derive a short area name from a free-text address."""
    if not address:
        return fallback
    parts = [p.strip() for p in address.split(",") if p.strip()]
    # Use the second-to-last segment (usually the neighbourhood/city)
    if len(parts) >= 2:
        return parts[-2][:60]
    return parts[0][:60]


def nearest(
    lat: float, lng: float, items: Sequence, lat_attr: str = "latitude", lng_attr: str = "longitude"
) -> Iterable[tuple[float, object]]:
    """Yield (distance_m, item) sorted ascending."""
    scored = []
    for it in items:
        d = haversine_m(lat, lng, getattr(it, lat_attr), getattr(it, lng_attr))
        scored.append((d, it))
    scored.sort(key=lambda t: t[0])
    return scored
