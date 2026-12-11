import pytest
from fastapi.testclient import TestClient

from app.main import app
from app.schemas import (
    Coordinate,
    CrowdInfo,
    CrowdStatus,
    Establishment,
    RouteOption,
)
from app.services.geocode import GeocodeError
from app.services.overpass import EstablishmentsResult, OverpassError

client = TestClient(app)


def place(i: int) -> Establishment:
    return Establishment(
        id=f"node/{i}",
        name=f"Place {i}",
        category="Cafe",
        subcategory="cafe",
        lat=51.501 + i * 0.0001,
        lon=-0.12,
        distance_from_route_m=12.0,
        opening_hours=None,
        opening_status="untagged",
        verified=False,
        crowd=CrowdInfo(status=CrowdStatus.unknown, note="No verified crowd data available."),
    )


GEOMETRY = [
    {"lat": 51.5, "lon": -0.12},
    {"lat": 51.501, "lon": -0.1205},
    {"lat": 51.502, "lon": -0.121},
]


class FakeRouting:
    provider_name = "fake"

    async def get_routes(self, req):
        return [
            RouteOption(
                id="route-1",
                distance_m=520.0,
                duration_s=400.0,
                geometry=[Coordinate(**p) for p in GEOMETRY],
            )
        ]


class FakeOverpass:
    fail = False

    async def get_contexts(self, geometries, radius_m=120):
        if self.fail:
            raise OverpassError("service down")
        return [
            EstablishmentsResult(establishments=[place(i) for i in range(4)], sources=["test"])
            for _ in geometries
        ]

    async def get_establishments(self, geometry, radius_m=120):
        return (await self.get_contexts([geometry], radius_m))[0]


class FakeGeocode:
    async def search(self, q, limit=5):
        return []


@pytest.fixture(autouse=True)
def patch_services():
    FakeOverpass.fail = False
    app.state.services["routing"] = FakeRouting()
    app.state.services["overpass"] = FakeOverpass()
    app.state.services["geocode"] = FakeGeocode()
    yield


def test_health():
    response = client.get("/api/v1/health")
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert "version" in body


def test_routes_returns_alternatives_with_score():
    response = client.post(
        "/api/v1/routes",
        json={
            "origin": {"lat": 51.5, "lon": -0.12},
            "destination": {"lat": 51.502, "lon": -0.121},
        },
    )
    assert response.status_code == 200
    body = response.json()
    assert len(body["routes"]) == 1
    route = body["routes"][0]
    assert route["distance_m"] == 520.0
    assert route["score"]["score"] is not None
    assert len(route["score"]["factors"]) == 5
    assert "not a safety" in route["score"]["disclaimer"].lower()
    assert body["context_error"] is None


def test_routes_survives_context_failure():
    FakeOverpass.fail = True
    response = client.post(
        "/api/v1/routes",
        json={
            "origin": {"lat": 51.5, "lon": -0.12},
            "destination": {"lat": 51.502, "lon": -0.121},
        },
    )
    assert response.status_code == 200
    body = response.json()
    assert body["routes"][0]["score"] is None
    assert body["context_error"]


def test_coordinate_validation():
    response = client.post(
        "/api/v1/routes",
        json={
            "origin": {"lat": 500, "lon": -0.12},
            "destination": {"lat": 51.502, "lon": -0.121},
        },
    )
    assert response.status_code == 422

    response = client.post(
        "/api/v1/context",
        json={"geometry": [{"lat": 51.5, "lon": -0.12}]},
    )
    assert response.status_code == 422


def test_context_returns_establishments_and_unknown_crowd():
    response = client.post("/api/v1/context", json={"geometry": GEOMETRY})
    assert response.status_code == 200
    body = response.json()
    assert len(body["establishments"]) == 4
    assert body["establishments"][0]["crowd"]["status"] == "unknown"
    assert body["score"]["score"] is not None
    assert "Crowd activity data" in body["missing"]


def test_context_handles_overpass_failure():
    FakeOverpass.fail = True
    response = client.post("/api/v1/context", json={"geometry": GEOMETRY})
    assert response.status_code == 503
    assert "service down" in response.json()["detail"]


def test_journey_first_call_has_no_changes():
    response = client.post(
        "/api/v1/journey/reassess",
        json={"current_location": {"lat": 51.5, "lon": -0.12}, "geometry": GEOMETRY},
    )
    assert response.status_code == 200
    body = response.json()
    assert body["changes"] == []
    assert body["establishment_ids"] == [f"node/{i}" for i in range(4)]
    assert "Foreground monitoring" in body["monitoring_note"]


def test_journey_detects_new_places_and_score_change():
    response = client.post(
        "/api/v1/journey/reassess",
        json={
            "current_location": {"lat": 51.5, "lon": -0.12},
            "geometry": GEOMETRY,
            "previous_establishment_ids": ["node/99"],
            "previous_score": 5.0,
        },
    )
    assert response.status_code == 200
    body = response.json()
    keys = {c["key"] for c in body["changes"]}
    assert "new_places" in keys
    assert "score_changed" in keys
    assert body["establishment_ids"] == [f"node/{i}" for i in range(4)]


def test_geocode_reports_unavailable_service():
    class BrokenGeocode:
        async def search(self, q, limit=5):
            raise GeocodeError("The destination search service did not respond.")

    app.state.services["geocode"] = BrokenGeocode()
    response = client.get("/api/v1/geocode", params={"q": "London"})
    assert response.status_code == 503
    assert "did not respond" in response.json()["detail"]
