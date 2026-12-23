"""Sentences are kept only as long as the learner chose in Settings (default 90 days), then deleted."""
from __future__ import annotations

import asyncio
import logging
from datetime import timedelta

from sqlalchemy import delete, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import LexemeEvent, UserSettings, Utterance, utcnow

DEFAULT_DAYS = 90
log = logging.getLogger("intuye.retention")


async def purge_user(db: AsyncSession, user_id: str, days: int | None = None) -> int:
    """Deletes this learner's sentences older than their retention period. Returns how many went."""
    if days is None:
        s = await db.get(UserSettings, user_id)
        days = s.moment_retention_days if s else DEFAULT_DAYS
    cutoff = utcnow() - timedelta(days=days)
    old = select(Utterance.id).where(Utterance.user_id == user_id, Utterance.spoken_at < cutoff)
    await db.execute(update(LexemeEvent).where(LexemeEvent.utterance_id.in_(old)).values(utterance_id=None))
    res = await db.execute(delete(Utterance).where(Utterance.user_id == user_id, Utterance.spoken_at < cutoff))
    return res.rowcount or 0


async def purge_all(db: AsyncSession) -> int:
    """Daily sweep for everyone, so sentences of learners who stopped opening the app go too."""
    total = 0
    for s in (await db.execute(select(UserSettings))).scalars():
        total += await purge_user(db, s.user_id, s.moment_retention_days)
    await db.commit()
    return total


async def run_daily(sessionmaker, every: timedelta = timedelta(hours=24)) -> None:
    while True:
        try:
            async with sessionmaker() as db:
                n = await purge_all(db)
                if n:
                    log.info("deleted %d sentences past their retention period", n)
        except Exception:  # never take the server down over a sweep; try again tomorrow
            log.exception("retention sweep failed")
        await asyncio.sleep(every.total_seconds())
