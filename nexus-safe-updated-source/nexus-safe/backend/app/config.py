"""Runtime configuration, read from environment variables and .env."""

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_name: str = "Nexus Safe API"
    app_version: str = "1.0.0"

    routing_base_url: str = (
        "https://routing.openstreetmap.de/routed-foot/route/v1/foot"
    )
    overpass_url: str = "https://overpass-api.de/api/interpreter"
    # Tried in order. The public Overpass service is often slow; the first
    # endpoint that answers wins and is remembered for the next request.
    overpass_urls: str = (
        "https://overpass-api.de/api/interpreter,"
        "https://z.overpass-api.de/api/interpreter"
    )
    nominatim_url: str = "https://nominatim.openstreetmap.org"
    contact_user_agent: str = "nexus-safe/1.0 (personal project)"

    http_timeout_seconds: float = 60.0
    allowed_origins: str = "*"
    cache_ttl_seconds: int = 120

    crowd_provider_api_key: str = ""
    crowd_provider_url: str = ""
    demo_crowd_data: bool = False

    @property
    def overpass_endpoints(self) -> list[str]:
        raw = f"{self.overpass_urls},{self.overpass_url}"
        endpoints = []
        for item in raw.split(","):
            url = item.strip()
            if url and url not in endpoints:
                endpoints.append(url)
        return endpoints

    @property
    def origins(self) -> list[str]:
        value = self.allowed_origins.strip()
        if value == "*" or not value:
            return ["*"]
        return [origin.strip() for origin in value.split(",") if origin.strip()]


@lru_cache
def get_settings() -> Settings:
    return Settings()
