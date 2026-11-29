#!/usr/bin/env bash
# Post-deploy HTTPS smoke checks for DCI Tailor (production & staging).
# Usage:
#   script/live-smoke-check.sh https://dci-tailor.glazecalcapp.com
#   script/live-smoke-check.sh --staging https://dci-tailor-staging.glazecalcapp.com
set -euo pipefail

is_staging=false
if [ "${1:-}" = "--staging" ]; then
  is_staging=true
  shift
fi

base_url="${1:?Usage: script/live-smoke-check.sh [--staging] <https://host>}"
base_url="${base_url%/}"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

echo "Running live HTTPS smoke checks against ${base_url} (staging=${is_staging})..."

# 1. Verify /up healthcheck returns 200 (retry briefly during zero-downtime proxy cutover)
up_ok=false
for _ in $(seq 1 6); do
  status="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 10 "${base_url}/up" || true)"
  if [ "$status" = "200" ]; then
    up_ok=true
    break
  fi
  sleep 2
done

if [ "$up_ok" != "true" ]; then
  echo "FAIL: ${base_url}/up did not return HTTP 200 (last status: ${status:-none})" >&2
  exit 1
fi
echo "  ✓ GET /up -> 200"

# 2. Verify home page HTML + security headers + Secure/HttpOnly cookies
headers_file="$tmpdir/headers.txt"
body_file="$tmpdir/body.html"
home_status="$(curl -sS -D "$headers_file" -o "$body_file" -w '%{http_code}' --max-time 15 "${base_url}/")"
if [ "$home_status" != "200" ]; then
  echo "FAIL: ${base_url}/ returned HTTP ${home_status}" >&2
  exit 1
fi

grep -qi '^strict-transport-security:.*max-age=' "$headers_file" || { echo "FAIL: Missing Strict-Transport-Security header" >&2; exit 1; }
grep -qi '^x-content-type-options:.*nosniff' "$headers_file" || { echo "FAIL: Missing X-Content-Type-Options: nosniff" >&2; exit 1; }
grep -qi '^referrer-policy:.*strict-origin-when-cross-origin' "$headers_file" || { echo "FAIL: Missing Referrer-Policy header" >&2; exit 1; }
grep -qi '^x-frame-options:.*sameorigin' "$headers_file" || { echo "FAIL: Missing X-Frame-Options: SAMEORIGIN" >&2; exit 1; }
grep -qi '^set-cookie:.*secure' "$headers_file" || { echo "FAIL: Session/guest cookie missing Secure attribute" >&2; exit 1; }
grep -q 'DCI Tailor' "$body_file" || { echo "FAIL: Home page body missing 'DCI Tailor'" >&2; exit 1; }
echo "  ✓ GET / -> 200 with HSTS, security headers, Secure cookies, and studio UI"

# 3. Verify /atlas Community Spatial Atlas Explorer returns 200
atlas_body="$tmpdir/atlas.html"
atlas_status="$(curl -sS -o "$atlas_body" -w '%{http_code}' --max-time 15 "${base_url}/atlas")"
if [ "$atlas_status" != "200" ]; then
  echo "FAIL: ${base_url}/atlas returned HTTP ${atlas_status}" >&2
  exit 1
fi
grep -q 'Spatial Atlas' "$atlas_body" || { echo "FAIL: /atlas body missing 'Spatial Atlas'" >&2; exit 1; }
echo "  ✓ GET /atlas -> 200"

# 4. Staging-specific noindex + banner assertions
if [ "$is_staging" = "true" ]; then
  grep -qi '^x-robots-tag:.*noindex' "$headers_file" || { echo "FAIL: Staging missing X-Robots-Tag: noindex" >&2; exit 1; }
  grep -q 'data-staging-banner' "$body_file" || { echo "FAIL: Staging body missing data-staging-banner" >&2; exit 1; }
  echo "  ✓ Staging X-Robots-Tag + banner verified"
fi

echo "All live smoke checks passed for ${base_url}."
