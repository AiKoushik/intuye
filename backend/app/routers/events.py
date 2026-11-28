"""Anonymous usage events from the apps. The account making the request is never stored with them."""
from __future__ import annotations

import uuid
from datetime import datetime, timedelta, timezone
from typing import Literal

from fastapi import APIRouter, Depends, Request
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import delete
from sqlalchemy.ext.asyncio import AsyncSession

from app.analytics import allowed
from app.db import get_session
from app.models import AnalyticsEvent, User, utcnow
from app.security.deps import current_user, limit
from app.services.lexicon import learner_language

router = APIRouter(prefix="/v1/events", tags=["analytics"])


class EventIn(BaseModel):
    name: str = Field(max_length=40)
    detail: str | None = Field(default=None, max_length=40)
    at: datetime


class EventsIn(BaseModel):
    install_id: str = Field(min_length=36, max_length=36)
    platform: Literal["ios", "web"]
    app_version: str | None = Field(default=None, max_length=16)
    events: list[EventIn] = Field(min_length=1, max_length=50)

    @field_validator("install_id")
    @classmethod
    def _uuid(cls, v: str) -> str:
        return str(uuid.UUID(v))


@router.post("", dependencies=[limit("events", "events_rate_limit_per_minute")])
async def collect(body: EventsIn, request: Request, user: User = Depends(current_user),
                  db: AsyncSession = Depends(get_session)) -> dict:
    now = utcnow()
    pack, _ = await learner_language(db, user.id)  # the language only; the user id is not stored
    kept = 0
    for e in body.events:
        if not allowed(e.name, e.detail):
            continue
        at = e.at if e.at.tzinfo else e.at.replace(tzinfo=timezone.utc)
        at = min(max(at, now - timedelta(days=7)), now).replace(minute=0, second=0, microsecond=0)
        db.add(AnalyticsEvent(install_id=body.install_id, name=e.name, detail=e.detail, platform=body.platform,
                              app_version=body.app_version, lang=pack.code, at=at))
        kept += 1
    cutoff = now - timedelta(days=request.app.state.settings.analytics_retention_days)
    await db.execute(delete(AnalyticsEvent).where(AnalyticsEvent.at < cutoff))
    await db.commit()
    return {"accepted": kept, "dropped": len(body.events) - kept}
