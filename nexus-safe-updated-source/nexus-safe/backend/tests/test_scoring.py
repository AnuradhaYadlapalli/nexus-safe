from app.schemas import CrowdInfo, CrowdStatus, Establishment
from app.services.scoring import compute_score


def make_place(
    index: int,
    subcategory: str = "cafe",
    hours: str | None = None,
    crowd: CrowdStatus = CrowdStatus.unknown,
    name: str | None = "Place",
) -> Establishment:
    return Establishment(
        id=f"node/{index}",
        name=name,
        category="Cafe",
        subcategory=subcategory,
        lat=51.5 + index * 0.0001,
        lon=-0.12,
        distance_from_route_m=10.0,
        opening_hours=hours,
        opening_status="tagged" if hours else "untagged",
        verified=bool(hours),
        crowd=CrowdInfo(
            status=crowd,
            level=None,
            provider=None,
            note="test",
        ),
    )


def test_no_data_gives_no_score():
    score = compute_score([], route_length_m=800, radius_m=120)
    assert score.score is None
    assert score.confidence == 0
    assert score.label == "Not enough data"
    assert len(score.missing) == 5
    assert "not a safety" in score.disclaimer.lower() or "Not a safety" in score.disclaimer


def test_missing_data_is_excluded_not_penalised():
    places = [make_place(i) for i in range(4)]
    score = compute_score(places, route_length_m=1000, radius_m=120)
    assert score.score is not None
    assert "Crowd activity data" in score.missing
    crowd_factor = next(f for f in score.factors if f.key == "crowd_data")
    assert crowd_factor.status == "unavailable"
    assert crowd_factor.value is None
    # density 30 + facilities 25 + opening 15 + reliability 15
    assert score.confidence == 85


def test_formula_is_weighted_mean_of_available_factors():
    places = [make_place(i, subcategory="pharmacy", hours="Mo-Fr 09:00-18:00") for i in range(25)]
    score = compute_score(places, route_length_m=1000, radius_m=120)
    # 25/km -> density 1.0, facilities clamp(25/5)=1.0, hours 1.0, reliability 1.0
    assert score.score == 100.0
    assert score.confidence == 85
    assert "Indicative contextual score" in score.summary


def test_density_scales_with_route_length():
    places = [make_place(i, subcategory="pharmacy") for i in range(10)]
    short = compute_score(places, route_length_m=500, radius_m=120)
    long = compute_score(places, route_length_m=2000, radius_m=120)
    assert short.score is not None and long.score is not None
    assert short.score > long.score


def test_demo_crowd_is_labelled_and_scored_as_availability_only():
    places = [make_place(i, crowd=CrowdStatus.demo) for i in range(5)]
    score = compute_score(places, route_length_m=1000, radius_m=120)
    crowd_factor = next(f for f in score.factors if f.key == "crowd_data")
    # Demo data is not verified live data: it must not be used as a factor.
    assert crowd_factor.status == "unavailable"
    assert "Crowd activity data" in score.missing
