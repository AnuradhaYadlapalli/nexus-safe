# Nexus Safe API

Base path: `/api/v1`. Interactive docs: `/docs` (Swagger UI), `/redoc`.

All coordinates are WGS84 degrees. Every coordinate is validated
(lat −90..90, lon −180..180) and a bad value returns HTTP 422.

Error responses use `{"detail": "message"}`. Upstream service failures return
502 (routing) or 503 (places, geocoding) with a readable message. The app shows
these messages and never replaces them with invented data.

## GET /health

```json
{
  "status": "ok",
  "version": "1.0.0",
  "services": {
    "routing": "configured",
    "overpass": "configured",
    "geocoding": "configured",
    "crowd": "none"
  }
}
```

`crowd` is `none`, `demo` or `configured-provider`. `none` means every place
reports `unknown` crowd status.

## GET /geocode?q=<text>

Destination search through Nominatim, proxied so a proper User-Agent is sent.

```json
{
  "results": [
    {"display_name": "Trafalgar Square, London, England", "lat": 51.508, "lon": -0.1281}
  ]
}
```

## POST /routes

```json
{
  "origin": {"lat": 51.5074, "lon": -0.1278},
  "destination": {"lat": 51.5171, "lon": -0.1357},
  "alternatives": 3,
  "include_context": true
}
```

Response (abridged):

```json
{
  "routes": [
    {
      "id": "route-1",
      "distance_m": 1450.2,
      "duration_s": 1080.5,
      "geometry": [{"lat": 51.5074, "lon": -0.1278}],
      "score": {
        "score": 58.4,
        "confidence": 85.0,
        "label": "Moderate contextual activity",
        "factors": [],
        "missing": ["Crowd activity data"],
        "summary": "Indicative contextual score 58/100 ...",
        "disclaimer": "Indicative contextual score based on OpenStreetMap data. Not a safety probability..."
      }
    }
  ],
  "provider": "OSRM foot profile (OpenStreetMap / FOSSGIS)",
  "disclaimer": "Routes, distances and times come from OpenStreetMap data...",
  "context_error": null,
  "generated_at": "2026-12-11T14:00:00+00:00"
}
```

- `alternatives` is 1..3. OSRM can return fewer routes; the response contains
  only real routes.
- `include_context: true` adds the score. If Overpass fails, `score` is `null`
  and `context_error` carries the reason. Routes are still returned.
- Up to three Overpass requests run with a limit of two in parallel (fair use).

## POST /context

```json
{"geometry": [{"lat": 51.5074, "lon": -0.1278}, {"lat": 51.5171, "lon": -0.1357}], "radius_m": 120}
```

Response:

```json
{
  "establishments": [
    {
      "id": "node/123456",
      "name": "Corner Pharmacy",
      "category": "Pharmacy",
      "subcategory": "pharmacy",
      "lat": 51.5101,
      "lon": -0.1301,
      "distance_from_route_m": 34.2,
      "opening_hours": "Mo-Sa 09:00-18:00",
      "opening_status": "tagged",
      "verified": true,
      "crowd": {
        "status": "unknown",
        "level": null,
        "provider": null,
        "note": "No verified crowd data available for this place."
      }
    }
  ],
  "truncated": false,
  "radius_m": 120,
  "score": {},
  "data_sources": ["OpenStreetMap via Overpass API", "Crowd provider: not configured"],
  "missing": ["Crowd activity data"],
  "generated_at": "..."
}
```

`radius_m` is 30..300 (default 120). Distances are straight-line distances to
the route polyline, not walking distances.

`opening_status` is `tagged` or `untagged`. The API never claims a place is
open now, because opening_hours needs time zone and holiday handling that OSM
does not guarantee.

Crowd `status` is one of:

| status | Meaning |
|---|---|
| `live` | A configured provider returned a live value |
| `usual` | A configured provider returned a typical pattern |
| `demo` | Deterministic demo value, only with `DEMO_CROWD_DATA=true` |
| `unknown` | No verified data, no provider, or no match |

## POST /journey/reassess

```json
{
  "current_location": {"lat": 51.5090, "lon": -0.1290},
  "geometry": [{"lat": 51.5074, "lon": -0.1278}, {"lat": 51.5171, "lon": -0.1357}],
  "previous_establishment_ids": ["node/123456"],
  "previous_score": 58.4
}
```

Response: `score`, `establishments_nearby`, `changes` (list of
`{key, message}`), `monitoring_note`.

`changes` keys: `score_changed` (±10 points or more), `new_places`,
`places_left`, `crowd_unknown`. Send `previous_establishment_ids` empty on the
first call to get no change list.

Monitoring is foreground only. The API stores nothing about the journey.

## Contextual score formula

Weights (sum 100):

| Key | Weight | Value |
|---|---|---|
| `establishment_density` | 30 | `min(1, places_per_km / 25)` |
| `public_facilities` | 25 | `min(1, facility_count / 5)` |
| `opening_hours_coverage` | 15 | share of places with `opening_hours` |
| `crowd_data` | 15 | share of places with verified crowd data (availability only) |
| `data_reliability` | 15 | share of places with a name |

Rules:

1. A factor counts only when its data exists. Missing factors are excluded,
   listed in `missing`, and never scored as 0 or 1.
2. `confidence` = sum of the weights of the available factors.
   Below 40 → `score: null`, label `Not enough data`.
3. `score = 100 × Σ(weight_i × value_i) / Σ(weight_i)` over available factors.
4. `establishment_density`, `public_facilities`, and `data_reliability` need at
   least 3 establishments. With fewer, they are unavailable.
5. Crowd data is scored by availability, not by how busy a place is. A busy
   place is not treated as safe.
6. Facilities are the OSM tags: pharmacy, toilets, drinking water, police,
   hospital, library, community centre, bus station, bus stop, station,
   platform.
7. The score describes mapped activity and data coverage. It is not a safety
   probability and not a prediction of incidents.

Example: 12 places over 1.2 km, 4 facilities, 6 with hours, no crowd provider,
12 with names.

- density: 10 places/km → 10/25 = 0.40 → 30 × 0.40 = 12.0
- facilities: 4/5 = 0.80 → 25 × 0.80 = 20.0
- hours: 6/12 = 0.50 → 15 × 0.50 = 7.5
- crowd: unavailable
- reliability: 12/12 = 1.0 → 15 × 1.0 = 15.0

Available weight = 85. Score = 54.5 × 100 / 85 = **64.1**,
confidence **85%**.

## Logging and privacy

- Route, context and journey requests log counts and error types only. No
  coordinates are written to logs.
- No request body is persisted. Caches are in memory with a 120 s TTL.
- Provider keys are read from environment variables and stay on the server.
