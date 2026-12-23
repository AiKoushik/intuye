from __future__ import annotations

import asyncio

from contextlib import AsyncExitStack, asynccontextmanager
from pathlib import Path

from fastapi import FastAPI

from app import errors
from app.agents.registry import Agents
from app.library.embeddings import build_embedder
from app.library.index import LibraryIndex
from app.config import Settings, get_settings
from app.db import Database
from app.security.middleware import SecurityMiddleware
from app.security.apple import AppleIdentityVerifier
from app.security.app_attest import AppAttestService
from app.security.ratelimit import RateLimiter
from app.security.tokens import TokenService


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    db = Database(settings.database_url)

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        if settings.env != "production":
            await db.create_all()  # production runs `python -m app.manage init-db` once before the workers start
        sweep = None
        if settings.env != "test":
            from app.services.retention import run_daily

            sweep = asyncio.create_task(run_daily(db.sessionmaker))  # deletes sentences past each learner's retention
        async with AsyncExitStack() as stack:
            connector = getattr(app.state, "connector", None)
            if connector is not None:
                await stack.enter_async_context(connector.session_manager.run())
            yield
        if sweep:
            sweep.cancel()
        await db.dispose()

    app = FastAPI(title="Intuye API", version="0.1.0", lifespan=lifespan,
                  license_info={"name": "AGPL-3.0-or-later", "identifier": "AGPL-3.0-or-later"},
                  docs_url=None if settings.env == "production" else "/docs")
    app.state.settings = settings
    app.state.db = db
    app.state.ratelimiter = RateLimiter()
    app.state.tokens = TokenService(settings)
    app.state.apple = AppleIdentityVerifier(settings)
    app.state.attest = AppAttestService(settings)
    app.state.agents = Agents(settings)
    app.state.library = LibraryIndex(build_embedder(settings))
    errors.install(app)
    app.add_middleware(SecurityMiddleware, max_body=settings.max_body_bytes,
                       max_batch_body=settings.max_batch_body_bytes)

    @app.get("/health")
    async def health() -> dict:
        return {"ok": True}

    @app.get("/about")
    async def about() -> dict:
        """Name, licence and where to get the source (AGPL-3.0-or-later, section 13)."""
        return {"name": "Intuye", "slogan": "Sense it. Say it.", "version": app.version,
                "license": "AGPL-3.0-or-later", "source": settings.source_url, "privacy": settings.privacy_url,
                "connector": "/mcp" if settings.mcp_enabled else None,
                # A test build on your own server shows a name-only sign-in (never in production, see config.py)
                "test_sign_in": settings.dev_login_enabled and settings.env != "production"}

    @app.get("/privacy", include_in_schema=False)
    async def privacy():
        """A stable link for the apps; the configured policy URL can move to the website later."""
        from fastapi.responses import RedirectResponse

        return RedirectResponse(settings.privacy_url)

    from app.routers import register

    register(app)
    if settings.mcp_enabled:
        from app.connector import mount

        app.state.connector = mount(app, settings)  # read-only MCP server for Claude and ChatGPT, see docs/16-connector.md
    _mount_dev_extras(app, settings)
    return app


def _mount_dev_extras(app: FastAPI, settings: Settings) -> None:
    """Web test client at /web and optional CORS — development only."""
    if settings.env == "production":
        return
    if settings.cors_origins:
        from fastapi.middleware.cors import CORSMiddleware

        app.add_middleware(CORSMiddleware, allow_origins=[o.strip() for o in settings.cors_origins.split(",") if o.strip()],
                           allow_methods=["*"], allow_headers=["*"])
    web_dir = Path(settings.web_client_dir) if settings.web_client_dir else Path(__file__).resolve().parents[2] / "web"
    if web_dir.is_dir():
        from fastapi.responses import RedirectResponse
        from fastapi.staticfiles import StaticFiles

        app.mount("/web", StaticFiles(directory=web_dir, html=True), name="web")

        @app.get("/", include_in_schema=False)
        async def root() -> RedirectResponse:
            return RedirectResponse("/web/")


app = create_app()  # for `uvicorn app.main:app`; tests build their own with create_app(settings)
