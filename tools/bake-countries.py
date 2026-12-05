#!/usr/bin/env python3
"""Bake Natural Earth country polygons into a QML JavaScript library."""

import argparse
import hashlib
import json
import math
from pathlib import Path
from urllib.request import urlopen


ROOT = Path(__file__).resolve().parents[1]
VERSION = "v5.1.2"
LAYER = "ne_110m_admin_0_countries"
SOURCE = (
    f"https://raw.githubusercontent.com/nvkelso/natural-earth-vector/"
    f"{VERSION}/geojson/{LAYER}.geojson"
)
SHA256 = "6866c877d39cba9c357620878839b336d569f8c662d3cfab4cb1dbe2d39c977f"
CACHE = ROOT / ".cache" / "natural-earth" / f"{LAYER}-{VERSION}.geojson"
TOLERANCE = 0.42
# Leave room for endpoint rounding so quantized segments still measure <= 3°.
SEGMENT_LENGTH = 2.85


def source_bytes(local_path):
    if local_path is not None:
        return local_path.read_bytes()

    if CACHE.exists():
        data = CACHE.read_bytes()
    else:
        with urlopen(SOURCE, timeout=30) as response:
            data = response.read()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise ValueError(f"Unexpected Natural Earth {VERSION} checksum for {CACHE}")
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_bytes(data)
    return data


def distance_to_segment(point, start, end):
    dx, dy = end[0] - start[0], end[1] - start[1]
    px, py = point[0] - start[0], point[1] - start[1]
    length_squared = dx * dx + dy * dy
    t = min(1, max(0, (px * dx + py * dy) / length_squared)) if length_squared else 0
    return math.hypot(px - t * dx, py - t * dy)


def simplify(points, tolerance):
    """Douglas–Peucker, preserving anchors on the source's antimeridian cut."""
    anchors = {0, len(points) - 1}
    anchors.update(i for i, (lon, _) in enumerate(points) if abs(lon) == 180)
    ordered = sorted(anchors)
    pending = list(zip(ordered, ordered[1:]))
    while pending:
        first, last = pending.pop()
        if last - first < 2:
            continue
        index, distance = max(
            ((i, distance_to_segment(points[i], points[first], points[last]))
             for i in range(first + 1, last)),
            key=lambda pair: pair[1],
        )
        if distance > tolerance:
            anchors.add(index)
            pending.extend(((first, index), (index, last)))
    return [points[i] for i in sorted(anchors)]


def quantized_ring(points):
    ring = []
    for start, end in zip(points, points[1:]):
        dx, dy = end[0] - start[0], end[1] - start[1]
        segments = max(1, math.ceil(math.hypot(dx, dy) / SEGMENT_LENGTH))
        for i in range(segments):
            point = (round(10 * (start[0] + dx * i / segments)),
                     round(10 * (start[1] + dy * i / segments)))
            if not ring or point != ring[-1]:
                ring.append(point)
    # +180 and -180 are the same spherical position at Antarctica's seam.
    if ring:
        same_lon = (ring[0][0] - ring[-1][0]) % 3600 == 0
        if same_lon and ring[0][1] == ring[-1][1]:
            ring.pop()
    return ring


def bake_ring(source):
    points = [tuple(point[:2]) for point in source]
    # Natural Earth's polar ring starts with a retraced dateline-to-pole cut.
    # Remove the cut, leaving the coast from -180 to +180.
    polar = (len(points) > 4 and points[0][0] == 180 and points[3][0] == -180
             and points[1][1] == points[2][1] == -90 and points[3][1] == points[0][1])
    if polar:
        points = points[3:]
    else:
        points = points[:-1]
        # Split the closed ring into two open paths with well-separated ends.
        first = min(range(len(points)), key=points.__getitem__)
        points = points[first:] + points[:first]
        opposite = max(range(1, len(points)), key=lambda i: math.dist(points[0], points[i]))

    # Retry small rings below the nominal tolerance if simplification collapses them.
    tolerances = (TOLERANCE, TOLERANCE / 2, 0)
    for tolerance in tolerances:
        if polar:
            simplified = simplify(points, tolerance)
        else:
            simplified = (simplify(points[:opposite + 1], tolerance)[:-1]
                          + simplify(points[opposite:] + points[:1], tolerance))
        ring = quantized_ring(simplified)
        if len(set(ring)) < 3:
            continue
        if not polar:
            area = sum(x * v - u * y for (x, y), (u, v) in zip(ring, ring[1:] + ring[:1]))
            if not area:
                continue
        return [coordinate for point in ring for coordinate in point]
    return []


def iso_code(properties):
    for key in ("ISO_A2_EH", "ISO_A2"):
        code = properties.get(key)
        if isinstance(code, str) and len(code) == 2 and code.isascii() and code.isalpha():
            return code
    return None


def bake(data):
    countries = {}
    for feature in data["features"]:
        properties, geometry = feature["properties"], feature["geometry"]
        iso = iso_code(properties)
        if iso is None:
            continue
        polygons = geometry["coordinates"]
        if geometry["type"] == "Polygon":
            polygons = [polygons]
        elif geometry["type"] != "MultiPolygon":
            raise ValueError(f"Unsupported geometry for {iso}: {geometry['type']}")

        country = countries.setdefault(iso, {
            "iso": iso, "name": properties["NAME"],
            "lat": properties["LABEL_Y"], "lon": properties["LABEL_X"], "rings": [],
        })
        for outer, *holes in polygons:
            ring = bake_ring(outer)
            if ring:
                country["rings"].append(ring)
                country["rings"].extend(hole for hole in map(bake_ring, holes) if hole)

    return [countries[iso] for iso in sorted(countries) if countries[iso]["rings"]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("geojson", type=Path, nargs="?", help="local Natural Earth GeoJSON")
    args = parser.parse_args()
    data = source_bytes(args.geojson)
    countries = bake(json.loads(data))
    vertices = sum(len(ring) // 2 for country in countries for ring in country["rings"])
    version = VERSION if hashlib.sha256(data).hexdigest() == SHA256 else "local input"
    rows = ",\n".join(json.dumps(country, ensure_ascii=True, separators=(",", ":"))
                     for country in countries)
    output = (
        f".pragma library\n\n"
        f"// Generated by tools/bake-countries.py. Natural Earth 1:110m ({version}), public domain.\n"
        f"// Source: {SOURCE}\n"
        f"// {len(countries)} countries, {vertices} vertices. Rings are open lists of lon/lat tenths.\n"
        f"var countries = [\n{rows}\n];\n"
    )
    (ROOT / "CountryData.js").write_bytes(output.encode("utf-8"))


if __name__ == "__main__":
    main()
