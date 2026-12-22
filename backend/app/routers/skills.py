"""Skill trees: levels earned by use, perk points from character levels, perks that add practice modes."""
from __future__ import annotations

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy.ext.asyncio import AsyncSession

from app import skills
from app.db import get_session
from app.errors import APIError
from app.models import User
from app.security.deps import current_user

router = APIRouter(prefix="/v1/skills", tags=["skills"])


class EnabledIn(BaseModel):
    enabled: bool


@router.get("")
async def get_state(user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    return await skills.state(db, user.id)


@router.post("/perks/{perk_id}")
async def unlock(perk_id: str, user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    try:
        await skills.unlock(db, user.id, perk_id)
    except skills.PerkError as e:
        raise APIError(404 if e.code == "not_found" else 409, e.code, str(e)) from None
    await db.commit()
    return await skills.state(db, user.id)


@router.patch("/perks/{perk_id}")
async def toggle(perk_id: str, body: EnabledIn, user: User = Depends(current_user), db: AsyncSession = Depends(get_session)) -> dict:
    try:
        await skills.set_enabled(db, user.id, perk_id, body.enabled)
    except skills.PerkError as e:
        raise APIError(409, e.code, str(e)) from None
    await db.commit()
    return await skills.state(db, user.id)
