"""Request and response models. Coordinates are validated at the edge."""

from enum import Enum
from typing import Optional

from pydantic import BaseModel, Field, field_validator


class Coordinate(BaseModel):
    lat: float = Field(..., ge=-90, le=90, description="Latitude in degrees")
    lon: float = Field(..., ge=-180, le=180, description="Longitude in degrees")


class CoordinateList(BaseModel):
    points: list[Coordinate] = Field(..., min_length=1, max_length=2000)


class RouteRequest(BaseModel):
    origin: Coordinate
    destination: Coordinate
    alternatives: int = Field(3, ge=1, le=3)
    include_context: bool = True

    @field_validator("destination")
    @classmethod
    def not_same_as_origin(cls, value: Coordinate, info) -> Coordinate:
        origin = info.data.get("origin")
        if origin and abs(origin.lat - value.lat) < 1e-6 and abs(origin.lon - value.lon) < 1e-6:
            raise ValueError("destination must differ from origin")
        return value


class CrowdStatus(str, Enum):
    live = "live"
    usual = "usual"
    unknown = "unknown"
    demo = "demo"


class EhStatus(str, Enum):
    ok = "ok"
    unavailable = "unavailable"


class CrowdInfo(BaseModel):
    status: CrowdStatus
    level: Optional[str] = Field(None, description="low, moderate, high — only when known")
    provider: Optional[str] = None
    note: str


class Establishment(BaseModel):
    id: str
    name: Optional[str]
    category: str
    subcategory: Optional[str]
    lat: float
    lon: float
    distance_from_route_m: float
    opening_hours: Optional[str]
    opening_status: str = Field(
        ..., description="tagged, untagged or unknown — never an open/closed claim"
    )
    verified: bool
    crowd: CrowdInfo


class Factor(BaseModel):
    key: str
    label: str
    weight: float
    value: Optional[float] = Field(None, ge=0, le=1)
    status: str = Field(..., description="available or unavailable")
    explanation: str


class ScoreBreakdown(BaseModel):
    score: Optional[float] = Field(
        None, ge=0, le=100, description="Indicative contextual score, not a safety probability"
    )
    confidence: float = Field(..., ge=0, le=100)
    label: str
    factors: list[Factor]
    missing: list[str]
    summary: str
    disclaimer: str


class RouteOption(BaseModel):
    id: str
    distance_m: float
    duration_s: float
    geometry: list[Coordinate]
    score: Optional[ScoreBreakdown] = None


class RoutesResponse(BaseModel):
    routes: list[RouteOption]
    provider: str
    disclaimer: str
    context_error: Optional[str] = None
    generated_at: str


class ContextRequest(BaseModel):
    geometry: list[Coordinate] = Field(..., min_length=2, max_length=2000)
    radius_m: int = Field(120, ge=30, le=300)


class ContextResponse(BaseModel):
    establishments: list[Establishment]
    truncated: bool
    radius_m: int
    score: ScoreBreakdown
    data_sources: list[str]
    missing: list[str]
    generated_at: str


class JourneyRequest(BaseModel):
    current_location: Coordinate
    geometry: list[Coordinate] = Field(..., min_length=2, max_length=2000)
    remaining_distance_m: Optional[float] = Field(None, ge=0)
    previous_establishment_ids: list[str] = Field(default_factory=list, max_length=200)
    previous_score: Optional[float] = Field(None, ge=0, le=100)


class JourneyChange(BaseModel):
    key: str
    message: str


class JourneyResponse(BaseModel):
    score: ScoreBreakdown
    establishments_nearby: int
    establishment_ids: list[str] = Field(default_factory=list, max_length=200)
    changes: list[JourneyChange]
    monitoring_note: str
    generated_at: str


class GeocodeResult(BaseModel):
    display_name: str
    lat: float
    lon: float


class GeocodeResponse(BaseModel):
    results: list[GeocodeResult]


class HealthResponse(BaseModel):
    status: str
    version: str
    services: dict[str, str]
