from __future__ import annotations

from fastapi import Depends, FastAPI

from app.security.app_attest import attested


def register(app: FastAPI) -> None:
    from app.routers import (account, analytics, attest, auth, coach, events, languages, lessons, library, notifications, practice,
                             progress, rehearsals, scenarios, skills, utterances, words)

    app.include_router(attest.router)  # attestation endpoints can't require an assertion yet
    app.include_router(analytics.router)  # maintainer-only, token protected, called outside the apps
    guarded = [Depends(attested)]
    for module in (languages, auth, account, coach, utterances, words, scenarios, library, practice, lessons, rehearsals, progress, notifications, events, skills):
        app.include_router(module.router, dependencies=guarded)

    s = app.state.settings
    if s.dev_login_enabled and s.env != "production":
        from app.routers import dev

        app.include_router(dev.router, dependencies=guarded)
