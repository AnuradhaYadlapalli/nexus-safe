"""HTTP API. Request coordinates are never written to logs."""

from __future__ import annotations

import logging

from fastapi import APIRouter, Depends, HTTPException, Query, Request

from app.config import Settings
from app.schemas import (
    ContextRequest,
    ContextResponse,
    CrowdStatus,
    GeocodeResponse,
    HealthResponse,
    JourneyChange,
    JourneyRequest,
    JourneyResponse,
    RouteRequest,
    RoutesResponse,
)
from app.services.geocode import GeocodeError, GeocodeService
from app.services.geo import route_length_m
from app.services.overpass import EstablishmentsResult, OverpassError, OverpassService
from app.services.routing import RoutingError, RoutingService, utc_now
from app.services.scoring import compute_score, score_changes

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/api/v1")

MONITORING_NOTE = (
    "Foreground monitoring only. Nexus Safe checks OpenStreetMap route context "
    "while the app is open and active. It is not continuous emergency "
    "surveillance and it does not send alerts to anyone."
)


def _services(request: Request) -> dict:
    return request.app.state.services


def build_context(
    establishments: EstablishmentsResult, geometry, radius_m: int
) -> ContextResponse:
    score = compute_score(
        establishments.establishments, route_length_m(geometry), radius_m
    )
    return ContextResponse(
        establishments=establishments.establishments,
        truncated=establishments.truncated,
        radius_m=radius_m,
        score=score,
        data_sources=establishments.sources,
        missing=score.missing,
        generated_at=utc_now(),
    )


@router.get("/health", response_model=HealthResponse, summary="Health check")
async def health(services: dict = Depends(_services)) -> HealthResponse:
    settings: Settings = services["settings"]
    return HealthResponse(
        status="ok",
        version=settings.app_version,
        services={
            "routing": "configured",
            "overpass": "configured",
            "geocoding": "configured",
            "crowd": services["crowd"].provider_name,
        },
    )


@router.get("/geocode", response_model=GeocodeResponse, summary="Search a destination")
async def geocode(
    q: str = Query(..., min_length=2, max_length=200),
    services: dict = Depends(_services),
) -> GeocodeResponse:
    service: GeocodeService = services["geocode"]
    try:
        return GeocodeResponse(results=await service.search(q))
    except GeocodeError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


@router.post("/routes", response_model=RoutesResponse, summary="Walking route alternatives")
async def routes(
    payload: RouteRequest, services: dict = Depends(_services)
) -> RoutesResponse:
    routing: RoutingService = services["routing"]
    overpass: OverpassService = services["overpass"]

    try:
        options = await routing.get_routes(payload)
    except RoutingError as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc

    context_error: str | None = None
    if payload.include_context:
        try:
            # One Overpass request for all alternatives keeps the shared
            # public service inside fair use.
            contexts = await overpass.get_contexts(
                [route.geometry for route in options], radius_m=120
            )
        except OverpassError as exc:
            context_error = str(exc)
        else:
            for option, result in zip(options, contexts):
                option.score = build_context(result, option.geometry, 120).score

    return RoutesResponse(
        routes=options,
        provider=routing.provider_name,
        disclaimer=(
            "Routes, distances and times come from OpenStreetMap data. Scores are "
            "indicative context only, not safety probabilities."
        ),
        context_error=context_error,
        generated_at=utc_now(),
    )


@router.post("/context", response_model=ContextResponse, summary="Nearby places and score")
async def context(
    payload: ContextRequest, services: dict = Depends(_services)
) -> ContextResponse:
    overpass: OverpassService = services["overpass"]
    try:
        result = await overpass.get_establishments(
            payload.geometry, radius_m=payload.radius_m
        )
    except OverpassError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    return build_context(result, payload.geometry, payload.radius_m)


@router.post(
    "/journey/reassess", response_model=JourneyResponse, summary="Journey reassessment"
)
async def journey_reassess(
    payload: JourneyRequest, services: dict = Depends(_services)
) -> JourneyResponse:
    overpass: OverpassService = services["overpass"]
    try:
        result = await overpass.get_establishments(payload.geometry, radius_m=120)
    except OverpassError as exc:
        raise HTTPException(
            status_code=503, detail=f"Reassessment unavailable: {exc}"
        ) from exc

    response = build_context(result, payload.geometry, 120)
    current_ids = {e.id for e in result.establishments}
    crowd_unknown = sum(
        1 for e in result.establishments if e.crowd.status is CrowdStatus.unknown
    )

    changes: list[JourneyChange] = []
    if payload.previous_establishment_ids:
        raws = score_changes(
            previous_score=payload.previous_score,
            current_score=response.score.score,
            previous_ids=set(payload.previous_establishment_ids),
            current_ids=current_ids,
            crowd_unknown=crowd_unknown,
        )
        changes = [JourneyChange(key=key, message=message) for key, message in raws]

    return JourneyResponse(
        score=response.score,
        establishments_nearby=len(result.establishments),
        establishment_ids=[e.id for e in result.establishments][:200],
        changes=changes,
        monitoring_note=MONITORING_NOTE,
        generated_at=utc_now(),
    )


__all__ = ["router", "build_context"]
