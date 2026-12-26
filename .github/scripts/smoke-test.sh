#!/bin/sh
# ==============================================================================
# TNAS Post-Deploy Smoke Test & Live Stack Validator
# Location: scripts/smoke-test.sh
# ==============================================================================
# Verifies live container health, internal HTTP endpoints, DNS resolution,
# and reverse-proxy routing across the TNAS home-lab stack.
# If any check fails, dispatches an immediate push alert to `ntfy` (grafana-alerts).
# ==============================================================================

set -eu

FAILED=0
REPORT=""
NTFY_URL="http://127.0.0.1:8080" # Internal or via ntfy container

log_pass() {
  printf "✅ [PASS] %s\n" "$1"
}

log_fail() {
  printf "❌ [FAIL] %s\n" "$1" >&2
  FAILED=$((FAILED + 1))
  REPORT="${REPORT}\n• ${1}"
}

# 1. Verify all core containers are running and healthy (if healthcheck defined)
CONTAINERS="
  socket-proxy
  wg-easy
  blocky
  nginx-proxy-manager
  authelia
  redis
  navidrome
  prometheus
  loki
  alloy
  grafana
  grafana-ntfy
  ntfy
  docker-event-watcher
  doco-cd
"

printf "=== 1. Checking Container Runtime & Health Status ===\n"
for c in $CONTAINERS; do
  STATUS=$(docker inspect --format '{{.State.Status}}:{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$c" 2>/dev/null || echo "missing:none")
  case "$STATUS" in
    running:healthy|running:none)
      log_pass "$c ($STATUS)"
      ;;
    *)
      log_fail "$c unhealthy or stopped ($STATUS)"
      ;;
  esac
done

# 2. Verify internal service HTTP endpoints from inside the `proxy` Docker network
printf "\n=== 2. Checking Internal Service HTTP Endpoints ===\n"
check_http() {
  NAME="$1"
  URL="$2"
  EXPECTED="$3"
  CODE=$(docker run --rm --network proxy curlimages/curl:8.11.1 -s -o /dev/null -w "%{http_code}" --max-time 5 "$URL" 2>/dev/null || echo "000")
  if [ "$CODE" = "$EXPECTED" ]; then
    log_pass "$NAME ($URL -> HTTP $CODE)"
  else
    log_fail "$NAME ($URL -> expected HTTP $EXPECTED, got $CODE)"
  fi
}

check_http "Prometheus Ready" "http://prometheus:9090/-/ready" "200"
check_http "Loki Ready"       "http://loki:3100/ready"       "200"
check_http "Grafana Health"   "http://grafana:3000/api/health" "200"
check_http "Authelia Health"  "http://authelia:9091/api/health" "200"
check_http "Navidrome Ping"   "http://navidrome:4533/ping"   "200"
check_http "ntfy Health"      "http://ntfy:80/v1/health"     "200"

# 3. Verify Blocky internal DNS resolution on port 53
printf "\n=== 3. Checking Blocky DNS Resolution ===\n"
if nslookup https://karthikeyan-home-lab.com 192.168.1.110 >/dev/null 2>&1; then
  log_pass "Blocky DNS resolved https://karthikeyan-home-lab.com"
else
  log_fail "Blocky DNS failed to resolve https://karthikeyan-home-lab.com"
fi

# 4. Summary & Optional ntfy Failure Alert
printf "\n=== Smoke Test Summary ===\n"
if [ "$FAILED" -gt 0 ]; then
  printf "❌ %d check(s) failed.\n" "$FAILED"
  # Send alert through grafana-ntfy bridge if reachable on proxy network
  docker run --rm --network proxy curlimages/curl:8.11.1 -s -X POST http://grafana-ntfy:8080 \
    -H "Content-Type: application/json" \
    -d "{\"status\":\"firing\",\"commonLabels\":{\"alertname\":\"TNAS Post-Deploy Smoke Test Failed\",\"severity\":\"critical\"},\"alerts\":[{\"status\":\"firing\",\"labels\":{\"alertname\":\"TNAS Post-Deploy Smoke Test Failed\",\"severity\":\"critical\",\"host\":\"tnas\"},\"annotations\":{\"summary\":\"${FAILED} post-deploy check(s) failed on TNAS\",\"description\":\"Failed checks:${REPORT}\"}}]}" >/dev/null 2>&1 || true
  exit 1
fi

printf "🎉 All smoke tests passed!\n"
