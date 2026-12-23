import sqlite3

from cryptography.hazmat.primitives import serialization

from app import manage
from app.config import get_settings


def test_make_jwt_key_prints_a_usable_ed25519_key(capsys):
    assert manage.main(["make-jwt-key"]) == 0
    pem = capsys.readouterr().out.strip()
    key = serialization.load_pem_private_key(pem.encode(), password=None)
    assert key.public_key() is not None and pem.startswith("-----BEGIN PRIVATE KEY-----")


def test_init_db_creates_the_tables_and_is_safe_to_repeat(tmp_path, monkeypatch, capsys):
    path = tmp_path / "selfhost.db"
    monkeypatch.setenv("DATABASE_URL", f"sqlite+aiosqlite:///{path}")
    get_settings.cache_clear()
    try:
        assert manage.main(["init-db"]) == 0
        assert manage.main(["init-db"]) == 0
    finally:
        get_settings.cache_clear()
    tables = {r[0] for r in sqlite3.connect(path).execute("select name from sqlite_master where type='table'")}
    assert {"users", "utterances"} <= tables
    assert "Database is ready." in capsys.readouterr().out


def test_check_explains_the_settings(monkeypatch, capsys):
    monkeypatch.setenv("PUBLIC_URL", "https://api.example.org")
    get_settings.cache_clear()
    try:
        assert manage.main(["check"]) == 0
    finally:
        get_settings.cache_clear()
    out = capsys.readouterr().out
    assert "Environment: development" in out and "https://api.example.org" in out


def test_unknown_command_prints_help(capsys):
    assert manage.main(["nope"]) == 2
    assert "init-db" in capsys.readouterr().out
