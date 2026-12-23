# Self-hosting

Everything Intuye needs runs in two containers, the server and Postgres, with Caddy or a Cloudflare tunnel in front for HTTPS. The same setup works on a rented server and on a machine at home next to a local model server. The files are in `deploy/`.

| File | What it is |
|---|---|
| `deploy/Dockerfile` | The server image: the API, the connector at `/mcp`, and the web test build (only served outside production) |
| `deploy/docker-compose.yml` | The server, Postgres, and two optional front doors (profiles `caddy` and `tunnel`) |
| `deploy/Caddyfile` | HTTPS with automatic certificates for `DOMAIN` |
| `deploy/.env.example` | Every setting a real server needs, with comments |
| `deploy/backup.sh` | A nightly database dump with 14 days kept |

## What you need

* A machine with Docker and Docker Compose. Two cores and 2 GB of memory are plenty for the server and Postgres. The model is separate.
* A model: an OpenAI-compatible server (vLLM, llama.cpp, Ollama) on the same machine or your network, or an Anthropic API key.
* A domain name for the server, e.g. `api.example.org`. The iPhone app, Sign in with Apple and the connector all need a public HTTPS address.
* For the iPhone app: your Apple Team ID and the app's bundle id.

## Set it up

```bash
git clone https://github.com/AiKoushik/intuye.git && cd intuye/deploy
cp .env.example .env
docker compose run --rm --no-deps api python -m app.manage make-jwt-key
```

Put the printed key in `JWT_PRIVATE_KEY_PEM` (one line, `\n` between lines, in double quotes), then fill in `POSTGRES_PASSWORD`, `PUBLIC_URL`, `DOMAIN`, the Apple values and the model. If the model server runs on the same machine, `LLM_BASE_URL=http://host.docker.internal:8000/v1` reaches it from the container.

Check the settings before going live.

```bash
docker compose run --rm api python -m app.manage check
```

### A server with a public address

Point `DOMAIN`'s DNS at the server, open ports 80 and 443, then

```bash
docker compose --profile caddy up -d
```

Caddy gets and renews the certificate by itself.

### A machine at home, no open ports

Create a tunnel in Cloudflare Zero Trust, route your hostname to `http://api:8080`, put its token in `CLOUDFLARE_TUNNEL_TOKEN`, then

```bash
docker compose --profile tunnel up -d
```

Nothing on your router changes, and your home address stays private.

## Every start

The server runs `python -m app.manage init-db` before its workers start. It creates missing tables and adds new columns, so an update needs only

```bash
git pull && docker compose --profile caddy up -d --build
```

It never renames, drops or changes columns. A release that needs that will say so and include the steps.

## Backups

```bash
crontab -e
15 3 * * *  cd /path/to/intuye/deploy && ./backup.sh
```

Dumps go to `deploy/backups/` and the last 14 days are kept. Copy them off the machine too. To restore,

```bash
gunzip -c backups/intuye-YYYY-MM-DD.sql.gz | docker compose exec -T db psql -U intuye -d intuye
```

## Point the apps at it

* **iPhone, TestFlight or App Store builds:** set `API_BASE_URL` in the TestFlight workflow (docs/15-testflight.md) to your `PUBLIC_URL`.
* **iPhone, sideloaded builds:** Settings, About, Server (docs/18-sideloading.md).
* **Claude and ChatGPT:** add `PUBLIC_URL/mcp` as a custom connector, and set `MCP_ALLOWED_HOSTS` to your domain (docs/16-connector.md).

## How it's checked

CI builds the image, starts it with Postgres in development mode, and runs the whole web end to end test against it, so the container, the startup and Postgres are tested on every pull request (the Container image job).

## Your obligations

Intuye is AGPL. If you run a changed copy for other people, offer them its source, which `SOURCE_URL` points to, and publish your own privacy policy through `PRIVACY_URL`.
