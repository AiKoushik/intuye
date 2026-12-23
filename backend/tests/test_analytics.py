"""First-party analytics: only listed events are stored, never with a user id, and the summary is token-protected."""
import uuid
from datetime import timedelta

import pytest
from sqlalchemy import inspect, select

from app.models import AnalyticsEvent, utcnow

pytestmark = pytest.mark.anyio
INSTALL = str(uuid.uuid4())


async def test_only_listed_events_are_kept_and_no_user_id(client, auth, app):
    now = utcnow().isoformat()
    body = {"install_id": INSTALL, "platform": "ios", "app_version": "0.1.0", "events": [
        {"name": "app_open", "at": now},
        {"name": "say_used", "detail": "to_target", "at": now},
        {"name": "say_used", "detail": "my secret sentence", "at": now},   # detail not on the list
        {"name": "typed_text", "detail": "anything", "at": now},           # event not on the list
    ]}
    r = await client.post("/v1/events", json=body, headers=auth)
    assert r.status_code == 200 and r.json() == {"accepted": 2, "dropped": 2}
    async with app.state.db.sessionmaker() as db:
        rows = list((await db.execute(select(AnalyticsEvent))).scalars())
    assert {(e.name, e.detail) for e in rows} == {("app_open", None), ("say_used", "to_target")}
    assert all(e.at.minute == 0 and e.lang == "es" for e in rows)
    columns = {c.name for c in inspect(AnalyticsEvent).columns}
    assert not any("user" in c for c in columns)


async def test_summary_needs_the_token_and_reports_retention(client, app):
    assert (await client.get("/v1/analytics/summary")).status_code == 404  # off when no token is configured
    app.state.settings.analytics_token = "s3cret"
    assert (await client.get("/v1/analytics/summary", headers={"x-analytics-token": "wrong"})).status_code == 404

    now = utcnow().replace(minute=0, second=0, microsecond=0)
    back, gone = str(uuid.uuid4()), str(uuid.uuid4())
    async with app.state.db.sessionmaker() as db:
        for install, offsets in ((back, (3, 2)), (gone, (3,))):  # one came back the next day, one didn't
            for days_ago in offsets:
                db.add(AnalyticsEvent(install_id=install, name="app_open", platform="ios", at=now - timedelta(days=days_ago)))
        db.add(AnalyticsEvent(install_id=back, name="onboarding_done", platform="ios", at=now - timedelta(days=3)))
        await db.commit()
    s = (await client.get("/v1/analytics/summary?days=7", headers={"x-analytics-token": "s3cret"})).json()
    assert s["retention"]["d1"] == {"cohort": 2, "returned": 1, "rate": 0.5}
    assert s["funnel"]["onboarding_done"] == 1
    assert sum(d["new_installs"] for d in s["days"]) == 2


async def test_privacy_link_is_stable(client):
    about = (await client.get("/about")).json()
    assert about["privacy"].endswith("PRIVACY.md")
    r = await client.get("/privacy", follow_redirects=False)
    assert r.status_code in (302, 307) and r.headers["location"] == about["privacy"]


async def test_sentences_past_retention_are_deleted(client, auth, app):
    from app.models import Utterance
    from app.services.retention import purge_all

    await client.post("/v1/coach", json={"text": "my mind is tired"}, headers=auth)
    await client.patch("/v1/me/settings", json={"moment_retention_days": 7}, headers=auth)
    async with app.state.db.sessionmaker() as db:
        u = (await db.execute(select(Utterance))).scalars().first()
        u.spoken_at = utcnow() - timedelta(days=8)
        await db.commit()
    assert (await client.get("/v1/today", headers=auth)).status_code == 200  # opening Today purges
    async with app.state.db.sessionmaker() as db:
        assert (await db.execute(select(Utterance))).scalars().first() is None
        assert await purge_all(db) == 0  # and the daily sweep has nothing left to do
