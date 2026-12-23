#!/usr/bin/env bash
# Backs up the Intuye database to deploy/backups, keeping the last 14 days. Run it from cron, e.g.
#   15 3 * * *  cd /path/to/intuye/deploy && ./backup.sh
# Restore:  gunzip -c backups/intuye-YYYY-MM-DD.sql.gz | docker compose exec -T db psql -U intuye -d intuye
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p backups
file="backups/intuye-$(date +%F).sql.gz"
docker compose exec -T db pg_dump -U intuye -d intuye --no-owner | gzip > "$file.tmp"
mv "$file.tmp" "$file"
find backups -name 'intuye-*.sql.gz' -mtime +14 -delete
echo "Saved $file"
