import pytest

from tests.conftest import sign_in

pytestmark = pytest.mark.anyio


async def test_sign_in_refresh_rotation_and_reuse_detection(client, apple):
    s = await sign_in(client, apple)
    me = await client.get("/v1/me", headers={"authorization": f"Bearer {s['access_token']}"})
    assert me.status_code == 200 and me.json()["user"]["display_name"] == "Ahsan"
    assert me.json()["settings"]["dialect"] == "es-419"

    r1 = await client.post("/v1/auth/refresh", json={"refresh_token": s["refresh_token"]})
    assert r1.status_code == 200
    new = r1.json()
    assert new["refresh_token"] != s["refresh_token"]

    # Reusing the rotated token revokes the whole family, including the new token.
    reuse = await client.post("/v1/auth/refresh", json={"refresh_token": s["refresh_token"]})
    assert reuse.status_code == 401 and reuse.json()["error"]["code"] == "refresh_reuse"
    after = await client.post("/v1/auth/refresh", json={"refresh_token": new["refresh_token"]})
    assert after.status_code == 401


async def test_settings_export_and_delete(client, apple, auth):
    r = await client.patch("/v1/me/settings", json={"dialect": "es-MX", "level": 1}, headers=auth)
    assert r.status_code == 200 and r.json()["dialect"] == "es-MX"

    export = await client.get("/v1/account/export", headers=auth)
    assert export.status_code == 200 and export.json()["settings"][0]["dialect"] == "es-MX"

    assert (await client.delete("/v1/account", headers=auth)).status_code == 204
    assert (await client.get("/v1/me", headers=auth)).status_code == 401


async def test_dev_sign_in_only_when_enabled(app, client):
    assert (await client.post("/v1/auth/dev", json={"name": "Ahsan"})).status_code == 404  # off by default
    assert (await client.get("/about")).json()["test_sign_in"] is False  # so the iPhone app doesn't offer it


async def test_dev_sign_in_and_web_client_served(settings, apple):
    from httpx import ASGITransport, AsyncClient

    from app.main import create_app

    dev_app = create_app(settings.model_copy(update={"dev_login_enabled": True}))
    await dev_app.state.db.create_all()
    async with AsyncClient(transport=ASGITransport(app=dev_app), base_url="http://test") as c:
        assert (await c.get("/about")).json()["test_sign_in"] is True  # a sideloaded build shows the name sign-in
        r = await c.post("/v1/auth/dev", json={"name": "Ahsan Iqbal"})
        assert r.status_code == 200 and r.json()["user"]["display_name"] == "Ahsan Iqbal"
        me = await c.get("/v1/me", headers={"authorization": f"Bearer {r.json()['access_token']}"})
        assert me.status_code == 200
        page = await c.get("/web/")
        assert page.status_code == 200 and "Intuye" in page.text
    await dev_app.state.db.dispose()


def test_production_refuses_dev_login():
    import pytest as _pytest

    from app.config import Settings

    with _pytest.raises(ValueError):
        Settings(env="production", jwt_private_key_pem="x", llm_provider="anthropic", dev_login_enabled=True)
