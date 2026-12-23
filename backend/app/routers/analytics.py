"""Summary of the anonymous events for the maintainer, behind ANALYTICS_TOKEN. Off when no token is set."""
from __future__ import annotations

import secrets
from collections import defaultdict
from datetime import timedelta

from fastapi import APIRouter, Depends, Header, Query, Request
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.analytics import FUNNEL, MCP_PLATFORM
from app.db import get_session
from app.errors import APIError
from app.models import AnalyticsEvent, utcnow

router = APIRouter(prefix="/v1/analytics", tags=["analytics"], include_in_schema=False)


@router.get("/summary")
async def summary(request: Request, days: int = Query(default=14, ge=1, le=90),
                  x_analytics_token: str = Header(default=""), db: AsyncSession = Depends(get_session)) -> dict:
    token = request.app.state.settings.analytics_token
    if not token or not secrets.compare_digest(x_analytics_token, token):
        raise APIError(404, "not_found", "Not found.")
    now = utcnow()
    since = (now - timedelta(days=days)).replace(hour=0, minute=0, second=0, microsecond=0)
    everything = list((await db.execute(select(AnalyticsEvent).where(AnalyticsEvent.at >= since - timedelta(days=7)))).scalars())
    rows = [r for r in everything if r.platform != MCP_PLATFORM]  # connector events have no install, so they're counted apart
    connector: dict[str, dict] = {}
    for r in everything:
        if r.platform == MCP_PLATFORM and r.at >= since:
            day = connector.setdefault(r.at.date().isoformat(), defaultdict(int))
            day["link_clicks" if r.name == "connector_link" else (r.detail or r.name)] += 1

    first_seen: dict[str, object] = {}
    active: dict[str, set] = defaultdict(set)  # install -> days active
    for r in rows:
        d = r.at.date()
        active[r.install_id].add(d)
        first_seen[r.install_id] = min(first_seen.get(r.install_id, d), d)

    per_day: dict[object, dict] = {}
    for r in rows:
        d = r.at.date()
        if r.at < since:
            continue
        day = per_day.setdefault(d, {"installs": set(), "events": defaultdict(int)})
        day["installs"].add(r.install_id)
        day["events"][r.name] += 1
    days_out = [{"day": d.isoformat(), "active_installs": len(v["installs"]),
                 "new_installs": sum(1 for i in v["installs"] if first_seen[i] == d), "events": dict(v["events"])}
                for d, v in sorted(per_day.items())]

    def retention(offset: int) -> dict:
        cohort = [i for i, d in first_seen.items() if since.date() <= d <= now.date() - timedelta(days=offset)]
        back = [i for i in cohort if first_seen[i] + timedelta(days=offset) in active[i]]
        return {"cohort": len(cohort), "returned": len(back), "rate": round(len(back) / len(cohort), 3) if cohort else None}

    in_window = [r for r in rows if r.at >= since]
    funnel = {step: len({r.install_id for r in in_window if r.name == step}) for step in FUNNEL}
    return {"since": since.date().isoformat(), "days": days_out, "retention": {"d1": retention(1), "d7": retention(7)},
            "funnel": funnel, "connector": [{"day": d, **dict(v)} for d, v in sorted(connector.items())]}
