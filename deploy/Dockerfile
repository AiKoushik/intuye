# The Intuye server: API, the connector at /mcp, and the web test build (served only outside production).
# Build from the repository root:  docker build -f deploy/Dockerfile -t intuye-api .
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PORT=8080 WORKERS=2 WEB_CLIENT_DIR=/app/web

WORKDIR /app
RUN useradd --create-home --uid 10001 intuye

COPY backend/pyproject.toml backend/
COPY backend/app backend/app
RUN pip install ./backend
COPY web web

USER intuye
WORKDIR /app/backend
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD python -c "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:' + os.environ.get('PORT', '8080') + '/health', timeout=4)"

# Tables first (safe on every start), then the workers. TLS is the proxy's job (Caddy or a Cloudflare tunnel).
CMD ["sh", "-c", "python -m app.manage init-db && exec uvicorn app.main:app --host 0.0.0.0 --port \"$PORT\" --workers \"$WORKERS\" --proxy-headers --forwarded-allow-ips '*'"]
