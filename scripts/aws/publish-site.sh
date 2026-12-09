#!/usr/bin/env bash
# Publica la landing estática (apps/landing/dist) en su bucket y renueva la
# caché de CloudFront. Los assets con hash (_astro/) se cachean un año; el HTML
# y los demás archivos, cinco minutos. Se sube primero lo nuevo y al final se
# borran los assets viejos, para no servir páginas a medias.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${SITE_BUCKET:?Falta SITE_BUCKET (output bucket del stack site)}"
: "${SITE_DISTRIBUTION_ID:?Falta SITE_DISTRIBUTION_ID (output distribution_id)}"
[[ "$SITE_BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]] || { echo "SITE_BUCKET inválido" >&2; exit 1; }
[[ "$SITE_DISTRIBUTION_ID" =~ ^[A-Z0-9]{8,20}$ ]] || { echo "SITE_DISTRIBUTION_ID inválido" >&2; exit 1; }
dist=apps/landing/dist
[[ -f "$dist/index.html" ]] || { echo "Falta $dist/index.html: corre pnpm --filter @yacayo/landing build" >&2; exit 1; }

target="s3://$SITE_BUCKET"
aws s3 sync "$dist/_astro" "$target/_astro" --only-show-errors \
  --cache-control "public,max-age=31536000,immutable"
aws s3 sync "$dist" "$target" --only-show-errors --delete --exclude "_astro/*" \
  --cache-control "public,max-age=300"
aws s3 sync "$dist/_astro" "$target/_astro" --only-show-errors --delete \
  --cache-control "public,max-age=31536000,immutable"
aws cloudfront create-invalidation --distribution-id "$SITE_DISTRIBUTION_ID" \
  --paths "/*" --query 'Invalidation.Id' --output text
