#!/bin/bash
# verify_integration.sh
set -e

echo "=== Killing old processes ==="
pkill maas-backend || true
pkill prometheus   || true
sleep 2

echo ""
echo "=== Starting MaaS Backend ==="
cd maas-backend
nohup ./target/release/maas-backend > ../maas.log 2>&1 &
MAAS_PID=$!
cd ..

echo "Waiting for MaaS on port 4000..."
for i in $(seq 1 30); do
  if curl -sf http://localhost:4000/health > /dev/null 2>&1; then
    echo "✅ MaaS is UP after ${i}s"
    break
  fi
  sleep 1
  echo -n "."
done
echo ""

# Confirm health
curl -s http://localhost:4000/health | python3 -m json.tool

echo ""
echo "=== Starting Prometheus ==="
nohup ./prometheus-2.51.2.linux-amd64/prometheus \
  --config.file=prometheus.yml \
  --web.listen-address=:9092 \
  --log.level=warn > prometheus.log 2>&1 &
PROM_PID=$!

echo "Waiting 15s for first scrape..."
sleep 45

echo ""
echo "=== 1. Prometheus Target Health ==="
python3 - <<'EOF'
import urllib.request, json

try:
    with urllib.request.urlopen("http://localhost:9092/api/v1/targets") as r:
        d = json.load(r)
    targets = d["data"]["activeTargets"]
    if not targets:
        print("❌ No targets found — check prometheus.yml")
    for t in targets:
        job    = t["labels"].get("job", "unknown")
        health = t["health"]
        err    = t.get("lastError", "")
        icon   = "✅" if health == "up" else "❌"
        print(f"{icon} job={job}  health={health}  lastScrape={t.get('lastScrape','')[:19]}")
        if err:
            print(f"   Error: {err}")
except Exception as e:
    print(f"❌ Cannot reach Prometheus: {e}")
    print("   Is Prometheus running on port 9092?")
EOF

echo ""
echo "=== 2. Generate Load ==="
RESP=$(curl -s -X POST http://localhost:4000/allocate \
  -H "Content-Type: application/json" \
  -d '{"size_bytes": 10485760, "label": "integration-test"}')
echo "$RESP" | python3 -m json.tool
ALLOC_ID=$(echo "$RESP" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])")
echo "Allocated ID: $ALLOC_ID"

echo ""
echo "Waiting 6s for Prometheus to scrape..."
sleep 6

echo ""
echo "=== 3. Verify Metrics in Prometheus ==="
python3 - <<'EOF'
import urllib.request, json

def query(metric):
    url = f"http://localhost:9092/api/v1/query?query={metric}"
    try:
        with urllib.request.urlopen(url) as r:
            d = json.load(r)
        results = d["data"]["result"]
        if results:
            val = results[0]["value"][1]
            print(f"  ✅ {metric:35s} = {val}")
            return float(val)
        else:
            print(f"  ❌ {metric:35s} — no data (scrape may not have happened yet)")
            return None
    except Exception as e:
        print(f"  ❌ {metric:35s} — error: {e}")
        return None

print("Querying Prometheus metrics:")
query("active_allocations")
query("allocation_size_bytes")
query("request_count")
EOF

echo ""
echo "=== 4. Deallocate ==="
curl -s -X DELETE "http://localhost:4000/allocate/$ALLOC_ID" | python3 -m json.tool

echo ""
echo "=== 5. Verify Raw Metrics from MaaS ==="
echo "--- active_allocations ---"
curl -s http://localhost:4000/metrics | grep -E "^active_allocations|^allocation_size|^request_count"

echo ""
echo "=== 6. gRPC Health ==="
if command -v grpcurl &>/dev/null; then
  grpcurl -plaintext -proto maas-backend/proto/maas.proto \
    localhost:50051 maas.MemoryService/HealthCheck
  echo "✅ gRPC HealthCheck passed"
else
  echo "⚠  grpcurl not installed — skipping"
fi

echo ""
echo "=== Cleanup ==="
kill $MAAS_PID 2>/dev/null && echo "Stopped MaaS (PID $MAAS_PID)"
kill $PROM_PID 2>/dev/null && echo "Stopped Prometheus (PID $PROM_PID)"

echo ""
echo "✅ Integration Verification Complete"