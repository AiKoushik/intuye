"""Server housekeeping for self-hosting (docs/20-self-hosting.md).

    python -m app.manage init-db       create missing tables and add new columns (safe to run on every start)
    python -m app.manage make-jwt-key  print a new Ed25519 key for JWT_PRIVATE_KEY_PEM
    python -m app.manage check         load the settings and say what this server will do
"""
from __future__ import annotations

import asyncio
import sys

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


def init_db() -> int:
    from app.config import get_settings
    from app.db import Database

    async def run() -> None:
        db = Database(get_settings().database_url)
        try:
            await db.create_all()
        finally:
            await db.dispose()

    asyncio.run(run())
    print("Database is ready.")
    return 0


def make_jwt_key() -> int:
    pem = Ed25519PrivateKey.generate().private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    print(pem.decode().strip())
    return 0


def check() -> int:
    from app.config import get_settings

    try:
        s = get_settings()
    except Exception as e:  # pydantic explains which setting is wrong
        print(f"Settings problem: {e}")
        return 1
    database = s.database_url.split("://", 1)[0]
    lines = [
        f"Environment: {s.env}",
        f"Database: {database}",
        f"Languages: {s.languages}",
        f"Model: {s.llm_provider} ({s.llm_fast_model} and {s.llm_smart_model})" if s.llm_provider != "anthropic"
        else f"Model: anthropic ({s.llm_fast_model} and {s.llm_smart_model})",
        f"App Attest: {s.app_attest_mode}",
        f"Public address: {s.public_url or 'not set (needed for the connector link and the apps)'}",
        f"Connector at /mcp: {'on' if s.mcp_enabled else 'off'}",
        f"Test sign-in: {'on' if s.dev_login_enabled else 'off'}",
    ]
    print("\n".join(lines))
    if s.env == "production" and database.startswith("sqlite"):
        print("Warning: SQLite in production. Use Postgres (deploy/docker-compose.yml) so backups and several workers work.")
    return 0


COMMANDS = {"init-db": init_db, "make-jwt-key": make_jwt_key, "check": check}


def main(argv: list[str]) -> int:
    if len(argv) != 1 or argv[0] not in COMMANDS:
        print(__doc__.strip())
        return 2
    return COMMANDS[argv[0]]()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
