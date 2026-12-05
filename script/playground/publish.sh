#!/usr/bin/env bash
# Uploads one playground build (app.wasm gzipped + the Rails assets it references) to Garage under <commit>/,
# then points pwa/.env.production at it. The docs workflow builds the site against that URL.
set -euo pipefail

: "${GARAGE_KEY_ID:?Put GARAGE_KEY_ID in .env (a Garage key with write on the bucket)}"
: "${GARAGE_SECRET:?Put GARAGE_SECRET in .env}"
endpoint="${GARAGE_ENDPOINT:-https://s3.evil-penguin.com}"
bucket="${GARAGE_BUCKET:-shrink-my-evil-penguin}"
public="${PLAYGROUND_PUBLIC_URL:-https://shrink-my-evil-penguin.evil-penguin.com}"
origin="${PLAYGROUND_SITE_ORIGIN:-https://pulgamecanica.github.io}"

[ -f pwa/public/app.wasm ] && [ -d pwa/public/assets ] || { echo "Run make playground-wasm first."; exit 1; }
git diff --quiet HEAD -- . ':!pwa/.env.production' || { echo "Commit first: the build is named after the commit."; exit 1; }
build="$(git rev-parse --short HEAD)"

export RCLONE_CONFIG_GARAGE_TYPE=s3 RCLONE_CONFIG_GARAGE_PROVIDER=Other RCLONE_CONFIG_GARAGE_REGION=garage \
  RCLONE_CONFIG_GARAGE_ENDPOINT="$endpoint" RCLONE_CONFIG_GARAGE_FORCE_PATH_STYLE=true \
  RCLONE_CONFIG_GARAGE_ACCESS_KEY_ID="$GARAGE_KEY_ID" RCLONE_CONFIG_GARAGE_SECRET_ACCESS_KEY="$GARAGE_SECRET"
immutable="Cache-Control: public, max-age=31536000, immutable"

# Browsers on GitHub Pages fetch these cross-origin
cors="<CORSConfiguration><CORSRule><AllowedOrigin>$origin</AllowedOrigin><AllowedOrigin>http://localhost:5173</AllowedOrigin><AllowedMethod>GET</AllowedMethod><AllowedMethod>HEAD</AllowedMethod><AllowedHeader>*</AllowedHeader><MaxAgeSeconds>86400</MaxAgeSeconds></CORSRule></CORSConfiguration>"
curl -fsS --aws-sigv4 "aws:amz:garage:s3" --user "$GARAGE_KEY_ID:$GARAGE_SECRET" -X PUT "$endpoint/$bucket?cors" \
  -H "Content-MD5: $(printf %s "$cors" | openssl md5 -binary | base64)" -H "Content-Type: application/xml" --data-binary "$cors"
echo "CORS: $origin may read the bucket"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
gzip -9 -c pwa/public/app.wasm > "$tmp/app.wasm"
echo "Uploading $build/app.wasm ($(du -h "$tmp/app.wasm" | cut -f1) gzipped)…"
rclone copyto "$tmp/app.wasm" "garage:$bucket/$build/app.wasm" --s3-no-check-bucket \
  --header-upload "Content-Type: application/wasm" --header-upload "Content-Encoding: gzip" --header-upload "$immutable"
rclone copy pwa/public/assets "garage:$bucket/$build/assets" --s3-no-check-bucket --header-upload "$immutable"

url="$public/$build/"
headers="$(curl -fsS -D - -o /dev/null -H "Origin: $origin" -H "Accept-Encoding: gzip" "${url}app.wasm")" || {
  echo "Uploaded, but $url isn't reachable yet (Coolify route, certificate, or website access on the bucket)."; exit 1; }
for want in "content-type: application/wasm" "content-encoding: gzip" "access-control-allow-origin"; do
  grep -qi "^$want" <<<"$headers" || { echo "Uploaded, but ${url}app.wasm is missing the header: $want"; exit 1; }
done

echo "VITE_APP_URL=$url" > pwa/.env.production
echo "Published $url. Commit pwa/.env.production; the docs workflow serves the playground with it."
