"""Transparent rule-based contextual scoring. Documented in API.md.

The score is an *indicative heuristic*. It is not a probability of safety,
not a risk model and not a substitute for the user's own judgement.

Rules:

1. Every factor has a fixed weight (30 / 25 / 15 / 15 / 15 = 100).
2. A factor is only used when its data exists. Missing data is excluded and
   listed in ``missing`` — it never counts as safe or unsafe.
3. ``confidence`` is the sum of the weights of the factors that were
   available. When it is below 40 the route gets no score at all.
4. The score is the weighted mean of the available factors, so it stays
   comparable when some data is missing.
5. Crowd availability is scored as *data availability only*. A busy place is
   not treated as safe.
"""

from __future__ import annotations

from app.schemas import CrowdStatus, Establishment, Factor, ScoreBreakdown

DISCLAIMER = (
    "Indicative contextual score based on OpenStreetMap data. Not a safety "
    "probability, not a guarantee and not a prediction of incidents. Missing "
    "data is excluded, not interpreted."
)

MAX_WEIGHT_TOTAL = 100.0
MIN_CONFIDENCE = 40.0

WEIGHTS = {
    "establishment_density": 30.0,
    "public_facilities": 25.0,
    "opening_hours_coverage": 15.0,
    "crowd_data": 15.0,
    "data_reliability": 15.0,
}

FACILITY_TAGS = {
    "pharmacy",
    "toilets",
    "drinking_water",
    "police",
    "hospital",
    "library",
    "community_centre",
    "bus_station",
    "bus_stop",
    "station",
    "platform",
}


def _clamp(value: float, low: float = 0.0, high: float = 1.0) -> float:
    return max(low, min(high, value))


def _label(score: float) -> str:
    if score >= 70:
        return "More contextual activity"
    if score >= 45:
        return "Moderate contextual activity"
    return "Limited contextual activity"


def compute_score(
    establishments: list[Establishment],
    route_length_m: float,
    radius_m: int,
) -> ScoreBreakdown:
    """Build a score breakdown from real OSM results only."""
    factors: list[Factor] = []
    missing: list[str] = []

    route_km = max(route_length_m / 1000.0, 0.001)
    # Establishments counted inside the sampled buffer. Keep it honest: the
    # buffer is a corridor, so density is "per km of route", not per area.
    count = len(establishments)
    per_km = count / route_km

    # 1. Establishment density — 25 relevant places per walking kilometre: 1.0.
    if count >= 3:
        density_value = _clamp(per_km / 25.0)
        factors.append(
            Factor(
                key="establishment_density",
                label="Nearby public establishments",
                weight=WEIGHTS["establishment_density"],
                value=round(density_value, 3),
                status="available",
                explanation=(
                    f"{count} OSM establishments within {radius_m} m of the route "
                    f"({per_km:.1f} per km). Maps to {density_value:.2f} of 1.0."
                ),
            )
        )
    else:
        missing.append("Nearby public establishments (fewer than 3 tagged in OSM)")
        factors.append(
            Factor(
                key="establishment_density",
                label="Nearby public establishments",
                weight=WEIGHTS["establishment_density"],
                value=None,
                status="unavailable",
                explanation="Too few tagged establishments to describe this route. Not used in the score.",
            )
        )

    # 2. Public facilities — pharmacy, transport, toilets, police, hospital...
    facilities = [
        e for e in establishments if (e.subcategory or "") in FACILITY_TAGS
    ]
    if count >= 3:
        facility_value = _clamp(len(facilities) / 5.0)
        factors.append(
            Factor(
                key="public_facilities",
                label="Public facilities and transit",
                weight=WEIGHTS["public_facilities"],
                value=round(facility_value, 3),
                status="available",
                explanation=(
                    f"{len(facilities)} public facilities or transit points tagged "
                    f"(pharmacy, bus stop, toilet, police, hospital, library). "
                    f"5 or more maps to 1.0."
                ),
            )
        )
    else:
        missing.append("Public facilities (not enough OSM data on this route)")
        factors.append(
            Factor(
                key="public_facilities",
                label="Public facilities and transit",
                weight=WEIGHTS["public_facilities"],
                value=None,
                status="unavailable",
                explanation="Not enough data to count facilities. Not used in the score.",
            )
        )

    # 3. Opening-hours coverage — verified information availability only.
    if count >= 3:
        tagged = sum(1 for e in establishments if e.opening_hours)
        hours_value = _clamp(tagged / count)
        factors.append(
            Factor(
                key="opening_hours_coverage",
                label="Verified opening information",
                weight=WEIGHTS["opening_hours_coverage"],
                value=round(hours_value, 3),
                status="available",
                explanation=(
                    f"{tagged} of {count} establishments have opening_hours in OSM "
                    f"({hours_value * 100:.0f}%). This measures information coverage, "
                    f"not whether places are open now."
                ),
            )
        )
    else:
        missing.append("Opening information (no establishments to check)")
        factors.append(
            Factor(
                key="opening_hours_coverage",
                label="Verified opening information",
                weight=WEIGHTS["opening_hours_coverage"],
                value=None,
                status="unavailable",
                explanation="No opening-hours data to assess. Not used in the score.",
            )
        )

    # 4. Crowd data availability. Availability only, never "busy = safe".
    known_crowd = [
        e
        for e in establishments
        if e.crowd.status in {CrowdStatus.live, CrowdStatus.usual}
    ]
    if establishments and known_crowd:
        crowd_value = _clamp(len(known_crowd) / len(establishments))
        factors.append(
            Factor(
                key="crowd_data",
                label="Crowd activity data availability",
                weight=WEIGHTS["crowd_data"],
                value=round(crowd_value, 3),
                status="available",
                explanation=(
                    f"Verified crowd data exists for {len(known_crowd)} of "
                    f"{len(establishments)} places. Only availability is scored; a busy "
                    f"place is not treated as safe."
                ),
            )
        )
    else:
        reason = (
            "No crowd provider is configured on the server."
            if not known_crowd
            else "No places matched."
        )
        missing.append("Crowd activity data")
        factors.append(
            Factor(
                key="crowd_data",
                label="Crowd activity data availability",
                weight=WEIGHTS["crowd_data"],
                value=None,
                status="unavailable",
                explanation=f"{reason} Crowd activity is shown as Unknown. Not used in the score.",
            )
        )

    # 5. Data reliability — share of places with a name tag.
    if count >= 3:
        named = sum(1 for e in establishments if e.name)
        reliability_value = _clamp(named / count)
        factors.append(
            Factor(
                key="data_reliability",
                label="OpenStreetMap data reliability",
                weight=WEIGHTS["data_reliability"],
                value=round(reliability_value, 3),
                status="available",
                explanation=(
                    f"{named} of {count} establishments have a name in OSM "
                    f"({reliability_value * 100:.0f}%). Measures map completeness."
                ),
            )
        )
    else:
        missing.append("OpenStreetMap data reliability")
        factors.append(
            Factor(
                key="data_reliability",
                label="OpenStreetMap data reliability",
                weight=WEIGHTS["data_reliability"],
                value=None,
                status="unavailable",
                explanation="No OSM data on the route to check. Not used in the score.",
            )
        )

    available = [f for f in factors if f.status == "available" and f.value is not None]
    confidence = round(sum(f.weight for f in available), 1)

    if confidence < MIN_CONFIDENCE or not available:
        return ScoreBreakdown(
            score=None,
            confidence=confidence,
            label="Not enough data",
            factors=factors,
            missing=missing,
            summary=(
                "The available OpenStreetMap information is not enough to give an "
                "indicative contextual score. No score is shown instead of a guess."
            ),
            disclaimer=DISCLAIMER,
        )

    weighted = sum(f.weight * (f.value or 0.0) for f in available) / confidence
    score = round(weighted * 100.0, 1)

    return ScoreBreakdown(
        score=score,
        confidence=confidence,
        label=_label(score),
        factors=factors,
        missing=missing,
        summary=(
            f"Indicative contextual score {score:.0f}/100 from {len(available)} of "
            f"{len(factors)} factors (weight coverage {confidence:.0f}%). "
            f"{len(missing)} factor(s) missing and excluded. This describes mapped "
            f"activity and data coverage along the route, not safety."
        ),
        disclaimer=DISCLAIMER,
    )


def score_changes(
    previous_score: float | None,
    current_score: float | None,
    previous_ids: set[str],
    current_ids: set[str],
    crowd_unknown: int,
) -> list[tuple[str, str]]:
    """Meaningful changes only, with plain messages."""
    changes: list[tuple[str, str]] = []
    if previous_score is not None and current_score is not None:
        delta = current_score - previous_score
        if abs(delta) >= 10:
            direction = "increased" if delta > 0 else "decreased"
            changes.append(
                (
                    "score_changed",
                    f"Route-context score {direction} by {abs(delta):.0f} points.",
                )
            )
    new_ids = current_ids - previous_ids
    if new_ids:
        changes.append(
            ("new_places", f"{len(new_ids)} new mapped establishment(s) near your route.")
        )
    dropped_ids = previous_ids - current_ids
    if dropped_ids:
        changes.append(
            (
                "places_left",
                f"{len(dropped_ids)} mapped establishment(s) are no longer near your route.",
            )
        )
    if crowd_unknown:
        changes.append(
            (
                "crowd_unknown",
                f"Crowd activity is Unknown for {crowd_unknown} place(s).",
            )
        )
    return changes
