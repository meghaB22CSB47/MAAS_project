#!/bin/bash
# test_tls.sh — Tests all endpoints over TLS (HTTPS)
# Pre-requisite: bash gen_certs.sh && MAAS_TLS_ENABLED=true bash start_tls_demo.sh

BASE_URL="${MAAS_TLS_URL:-https://localhost:4000}"
CURL="curl -sk"   # -k = skip cert verify for self-signed

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

pass() { echo -e "${GREEN}✅ $1 — PASS${NC}"; }
fail() { echo -e "${RED}❌ $1 — FAIL${NC} (got: $2)"; }

check() {
  echo "$2" | grep -qE "$3" && pass "$1" || fail "$1" "$2"
}

echo ""
echo "========================================"
echo "  MaaS TLS Test Suite"
echo "  Target: $BASE_URL"
echo "========================================"
echo ""

# Health
echo "--- Health Check (TLS) ---"
R=$($CURL "$BASE_URL/health")
check "TLS Health check" "$R" "healthy"
echo "Response: $R"
echo ""

# Allocate 512 KB
echo "--- Allocate 512 KB (TLS) ---"
RESP=$($CURL -X POST "$BASE_URL/allocate" \
  -H "Content-Type: application/json" \
  -d '{"size_bytes": 524288, "label": "tls-512k"}')
check "TLS Allocate 512 KB" "$RESP" '"id"'
echo "Response: $RESP"
ID=$(echo "$RESP" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
echo ""

# Allocate 1 MB
echo "--- Allocate 1 MB (TLS) ---"
R=$($CURL -X POST "$BASE_URL/allocate" \
  -H "Content-Type: application/json" \
  -d '{"size_bytes": 1048576, "label": "tls-1mb"}')
check "TLS Allocate 1 MB" "$R" '"id"'
ID2=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
echo ""

# Stats
echo "--- Stats (TLS) ---"
R=$($CURL "$BASE_URL/stats")
check "TLS Stats active_allocations" "$R" "active_allocations"
echo ""

# Metrics
echo "--- Prometheus Metrics (TLS) ---"
R=$($CURL "$BASE_URL/metrics")
check "TLS Metrics active_allocations" "$R" "active_allocations"
check "TLS Metrics request_count"      "$R" "request_count"
echo ""

# Deallocate
echo "--- Deallocate (TLS) ---"
R=$($CURL -X DELETE "$BASE_URL/allocate/$ID")
check "TLS Deallocate" "$R" "deallocated"
$CURL -X DELETE "$BASE_URL/allocate/$ID2" > /dev/null
echo ""

echo "========================================"
echo "  TLS Test Suite Complete"
echo "========================================"
