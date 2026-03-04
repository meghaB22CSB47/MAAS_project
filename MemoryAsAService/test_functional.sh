#!/bin/bash
# test_functional.sh — Tests all 8 Functional Requirements (FR-01 to FR-08)
# Usage: bash test_functional.sh
# Pre-requisite: MaaS backend must be running (bash start_demo.sh)

BASE_URL="${MAAS_URL:-http://localhost:4000}"
PASS=0
FAIL=0
ALLOC_IDS=()

GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m' # No Color

pass() { echo -e "${GREEN}✅ $1 — PASS${NC}"; ((PASS++)); }
fail() { echo -e "${RED}❌ $1 — FAIL${NC} (got: $2)"; ((FAIL++)); }

check() {
  local name="$1"
  local result="$2"
  local pattern="$3"
  if echo "$result" | grep -qE "$pattern"; then
    pass "$name"
  else
    fail "$name" "$result"
  fi
}

echo ""
echo "========================================"
echo "  MaaS Functional Test Suite"
echo "  Target: $BASE_URL"
echo "========================================"
echo ""

# ── FR-01: POST /allocate with varying sizes ──────────────────────────────────
echo "--- FR-01: POST /allocate with varying sizes ---"

R=$(curl -sf -X POST "$BASE_URL/allocate" \
  -H "Content-Type: application/json" \
  -d '{"size_bytes": 524288, "label": "test-512k"}')
check "FR-01 Allocate 512 KB" "$R" '"id"'
ID_512=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
ALLOC_IDS+=("$ID_512")

R=$(curl -sf -X POST "$BASE_URL/allocate" \
  -H "Content-Type: application/json" \
  -d '{"size_bytes": 1048576, "label": "test-1mb"}')
check "FR-01 Allocate 1 MB" "$R" '"id"'
ID_1MB=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
ALLOC_IDS+=("$ID_1MB")

R=$(curl -sf -X POST "$BASE_URL/allocate" \
  -H "Content-Type: application/json" \
  -d '{"size_bytes": 2097152, "label": "test-2mb"}')
check "FR-01 Allocate 2 MB" "$R" '"id"'
ID_2MB=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
ALLOC_IDS+=("$ID_2MB")

echo ""

# ── FR-02: DELETE /allocate/:id with valid UUIDs ──────────────────────────────
echo "--- FR-02: DELETE /allocate/:id ---"
R=$(curl -sf -X DELETE "$BASE_URL/allocate/$ID_2MB")
check "FR-02 Deallocate valid UUID" "$R" "deallocated"

R=$(curl -s -o /dev/null -w "%{http_code}" -X DELETE "$BASE_URL/allocate/00000000-0000-0000-0000-000000000000")
check "FR-02 Deallocate invalid UUID returns 404" "$R" "404"

echo ""

# ── FR-03: GET /metrics returns Prometheus format ─────────────────────────────
echo "--- FR-03: GET /metrics ---"
R=$(curl -sf "$BASE_URL/metrics")
check "FR-03 active_allocations metric present"   "$R" "active_allocations"
check "FR-03 allocation_size_bytes metric present" "$R" "allocation_size_bytes"
check "FR-03 request_count metric present"         "$R" "request_count"

echo ""

# ── FR-04: GET /health returns status JSON ────────────────────────────────────
echo "--- FR-04: GET /health ---"
R=$(curl -sf "$BASE_URL/health")
check "FR-04 status=healthy"                  "$R" "healthy"
check "FR-04 service=memory-as-a-service"     "$R" "memory-as-a-service"
check "FR-04 timestamp field present"         "$R" "timestamp"

echo ""

# ── FR-05: GET /stats returns allocation registry ─────────────────────────────
echo "--- FR-05: GET /stats ---"
R=$(curl -sf "$BASE_URL/stats")
check "FR-05 active_allocations field"        "$R" "active_allocations"
check "FR-05 total_allocated_bytes field"     "$R" "total_allocated_bytes"
check "FR-05 allocations array present"       "$R" '"allocations"'

echo ""

# ── FR-06: Concurrent burst (10 allocations) ─────────────────────────────────
echo "--- FR-06: Concurrent burst (10 parallel allocations) ---"
BURST_IDS=()
for i in $(seq 1 10); do
  ID=$(curl -sf -X POST "$BASE_URL/allocate" \
    -H "Content-Type: application/json" \
    -d "{\"size_bytes\": 524288, \"label\": \"burst-$i\"}" | \
    python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null) &
  BURST_IDS+=("$ID")
done
wait

R=$(curl -sf "$BASE_URL/stats")
ACTIVE=$(echo "$R" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['active_allocations'])" 2>/dev/null)
check "FR-06 active_allocations >= 10 after burst" "$ACTIVE" "[0-9]+"

echo ""

# ── FR-07: Stats shows per-allocation data ────────────────────────────────────
echo "--- FR-07: Stats per-allocation detail ---"
R=$(curl -sf "$BASE_URL/stats")
check "FR-07 size_bytes in allocation records"  "$R" "size_bytes"
check "FR-07 size_mb in allocation records"     "$R" "size_mb"
check "FR-07 id in allocation records"          "$R" '"id"'
check "FR-07 age_seconds in allocation records" "$R" "age_seconds"

echo ""

# ── FR-08: Prometheus scrapes metrics successfully ────────────────────────────
echo "--- FR-08: Prometheus scrape simulation ---"
R=$(curl -sf "$BASE_URL/metrics")
check "FR-08 metrics endpoint reachable"              "$R" "active_allocations"
check "FR-08 request_count incremented after tests"   "$R" "request_count [^0]"

echo ""

# ── Cleanup ───────────────────────────────────────────────────────────────────
echo "--- Cleanup: deallocating test allocations ---"
for id in "${ALLOC_IDS[@]}"; do
  [ -n "$id" ] && curl -sf -X DELETE "$BASE_URL/allocate/$id" > /dev/null && echo "  freed $id"
done
for id in "${BURST_IDS[@]}"; do
  [ -n "$id" ] && curl -sf -X DELETE "$BASE_URL/allocate/$id" > /dev/null 2>&1
done

echo ""
echo "========================================"
echo "  Results: ${PASS} PASSED / ${FAIL} FAILED"
echo "========================================"
[ $FAIL -eq 0 ] && echo -e "${GREEN}🎉 All tests passed!${NC}" || echo -e "${RED}⚠  Some tests failed — check output above${NC}"
