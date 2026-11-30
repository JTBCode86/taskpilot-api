#!/usr/bin/env bash
set -euo pipefail

domain=taskpilot.local
ca=/test-ca/root.crt
url="https://$domain"

if [[ "${1:-}" == "blocked" ]]; then
  for path in / /api/v1/tasks/summary/1; do
    status=$(curl --noproxy '*' --silent --show-error --cacert "$ca" \
      -H "X-Forwarded-For: $ALLOWED_IP" -o /dev/null -w '%{http_code}' "$url$path")
    if [[ "$status" != 403 ]]; then
      echo "Expected HTTP 403 for blocked client at $path, got $status" >&2
      exit 1
    fi
  done
  echo "Blocked client and spoofed X-Forwarded-For rejected."
  exit 0
fi

if [[ "${1:-}" != "allowed" ]]; then
  echo "Expected allowed or blocked client mode." >&2
  exit 1
fi

for attempt in {1..90}; do
  if curl --noproxy '*' --silent --fail --cacert "$ca" "$url/" > /dev/null; then
    break
  fi
  if [[ "$attempt" == 90 ]]; then
    echo "HTTPS frontend did not become ready." >&2
    curl --noproxy '*' --show-error --fail --cacert "$ca" "$url/" > /dev/null
    exit 1
  fi
  sleep 2
done

if curl --noproxy '*' --silent --cacert /etc/ssl/certs/ca-certificates.crt "$url/" > /dev/null; then
  echo "Certificate unexpectedly trusted without the test CA." >&2
  exit 1
else
  result=$?
  if [[ "$result" != 60 ]]; then
    echo "Expected an untrusted certificate error, got curl exit $result." >&2
    exit 1
  fi
fi
verification=$(mktemp)
headers=$(mktemp)
trap 'rm -f "$headers" "$verification"' EXIT
if openssl s_client -connect "$domain:443" -servername "$domain" \
  -verify_hostname wrong.taskpilot.local -verify_return_error -CAfile "$ca" \
  < /dev/null > "$verification" 2>&1; then
  echo "Certificate unexpectedly accepted for the wrong hostname." >&2
  exit 1
fi
if ! grep -q 'verify error:num=62:hostname mismatch' "$verification"; then
  cat "$verification" >&2
  echo "Expected a hostname verification error." >&2
  exit 1
fi

status=$(curl --noproxy '*' --silent --show-error -D "$headers" -o /dev/null -w '%{http_code}' "http://$domain/")
if [[ "$status" != 308 ]] || ! grep -qi "^location: $url/" "$headers"; then
  echo "Expected HTTP-to-HTTPS redirect, got $status" >&2
  exit 1
fi

for attempt in {1..60}; do
  status=$(curl --noproxy '*' --silent --show-error --cacert "$ca" -D "$headers" \
    -o /dev/null -w '%{http_code}' "$url/api/v1/tasks/summary/1")
  if [[ "$status" == 401 ]] && grep -qi '^strict-transport-security: max-age=31536000' "$headers"; then
    break
  fi
  if [[ "$attempt" == 60 ]]; then
    echo "Expected proxied API HTTP 401 with HSTS, got $status" >&2
    exit 1
  fi
  sleep 2
done

mkdir -p "$HOME/.pki/nssdb"
certutil -N --empty-password -d "sql:$HOME/.pki/nssdb"
certutil -A -d "sql:$HOME/.pki/nssdb" -n TaskPilotTestCA -t 'C,,' -i "$ca"
export NODE_EXTRA_CA_CERTS="$ca"
export TASKPILOT_E2E_URL="$url"
export TASKPILOT_MAILPIT_URL=http://mailpit:8025
npm run test:e2e
echo "HTTPS certificate, proxy, headers and browser E2E passed."
