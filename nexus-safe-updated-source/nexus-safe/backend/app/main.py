"""Nexus Safe FastAPI application."""

from __future__ import annotations

import logging

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.config import get_settings
from app.routers.api import router
from app.services.cache import TTLCache
from app.services.crowd import CrowdService
from app.services.geocode import GeocodeService
from app.services.overpass import OverpassService
from app.services.routing import RoutingService

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s: %(message)s",
)
logger = logging.getLogger("nexus_safe")

settings = get_settings()
cache = TTLCache(settings.cache_ttl_seconds)
crowd = CrowdService(settings)

app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    description=(
        "Backend for the Nexus Safe walking-assistance app. Provides walking "
        "route alternatives, nearby OpenStreetMap establishments and an "
        "indicative rule-based contextual score. All scores are heuristics, "
        "not safety probabilities."
    ),
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["*"],
)

app.state.services = {
    "settings": settings,
    "cache": cache,
    "crowd": crowd,
    "routing": RoutingService(settings, cache),
    "overpass": OverpassService(settings, cache, crowd),
    "geocode": GeocodeService(settings, cache),
}

app.include_router(router)


@app.exception_handler(Exception)
async def unhandled_error(request: Request, exc: Exception) -> JSONResponse:
    # Log the error type only: no coordinates, no journey data.
    logger.error("Unhandled error on %s: %s", request.url.path, type(exc).__name__)
    return JSONResponse(
        status_code=500,
        content={"detail": "Unexpected server error. Emergency features stay available in the app."},
    )


@app.get("/", include_in_schema=False)
async def root() -> dict:
    return {
        "name": settings.app_name,
        "version": settings.app_version,
        "docs": "/docs",
        "health": "/api/v1/health",
    }
