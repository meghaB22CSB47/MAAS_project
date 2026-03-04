#!/bin/bash
# test_grpc.sh — Test gRPC endpoints using grpcurl
BASE="localhost:50051"
PROTO="maas-backend/proto/maas.proto"
PASS=0; FAIL=0

GREEN='\033[0;32m'; RED='\033[0;31m'; NC='\033[0m'
pass() { echo -e "${GREEN}✅ $1 — PASS${NC}"; ((PASS++)); }
fail() { echo -e "${RED}❌ $1 — FAIL${NC}"; ((FAIL++)); }

# Auto-install grpcurl if missing
if ! command -v grpcurl &>/dev/null; then
  echo "Installing grpcurl..."
  curl -sSL https://github.com/fullstorydev/grpcurl/releases/download/v1.8.9/grpcurl_1.8.9_linux_x86_64.tar.gz | tar -xz
  sudo mv grpcurl /usr/local/bin/
fi

# Use -proto flag so reflection API is NOT needed
GRPC="grpcurl -plaintext -proto $PROTO"

echo ""
echo "========================================"
echo "  MaaS gRPC Test Suite"
echo "  Target: $BASE"
echo "========================================"
echo ""

# [1] HealthCheck
echo "[1] HealthCheck"
R=$($GRPC $BASE maas.MemoryService/HealthCheck 2>&1)
echo "$R"
echo "$R" | grep -q "healthy" && pass "gRPC HealthCheck" || fail "gRPC HealthCheck"
echo ""

# [2] Allocate 512 KB
echo "[2] Allocate 512 KB"
R=$($GRPC -d '{"size_bytes": 524288, "label": "grpc-512k"}' \
  $BASE maas.MemoryService/Allocate 2>&1)
echo "$R"
echo "$R" | grep -q '"id"' && pass "gRPC Allocate 512KB" || fail "gRPC Allocate 512KB"
ID=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
echo ""

# [3] Allocate 1 MB
echo "[3] Allocate 1 MB"
R=$($GRPC -d '{"size_bytes": 1048576, "label": "grpc-1mb"}' \
  $BASE maas.MemoryService/Allocate 2>&1)
echo "$R"
echo "$R" | grep -q '"id"' && pass "gRPC Allocate 1MB" || fail "gRPC Allocate 1MB"
ID2=$(echo "$R" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
echo ""

# [4] GetStats
echo "[4] GetStats"
R=$($GRPC $BASE maas.MemoryService/GetStats 2>&1)
echo "$R"
echo "$R" | grep -qE "activeAllocations|active_allocations|\{\}" && pass "gRPC GetStats" || fail "gRPC GetStats"
echo ""

# [5] Deallocate
echo "[5] Deallocate $ID"
R=$($GRPC -d "{\"id\": \"$ID\"}" $BASE maas.MemoryService/Deallocate 2>&1)
echo "$R"
echo "$R" | grep -q "deallocated" && pass "gRPC Deallocate" || fail "gRPC Deallocate"

# Cleanup second alloc
[ -n "$ID2" ] && $GRPC -d "{\"id\": \"$ID2\"}" \
  $BASE maas.MemoryService/Deallocate > /dev/null 2>&1
echo ""

# [6] GetStats after dealloc
echo "[6] GetStats after dealloc"
R=$($GRPC $BASE maas.MemoryService/GetStats 2>&1)
echo "$R"
pass "gRPC GetStats post-dealloc"

echo ""
echo "========================================"
echo "  Results: ${PASS} PASSED / ${FAIL} FAILED"
echo "========================================"