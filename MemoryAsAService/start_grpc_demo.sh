#!/bin/bash
# start_grpc_demo.sh — Builds and starts MaaS (REST :4000 + gRPC :50051)
set -e

echo "Building MaaS backend..."
cd maas-backend && cargo build --release && cd ..

pkill maas-backend 2>/dev/null || true
sleep 1

echo "Starting MaaS (REST + gRPC)..."
nohup ./maas-backend/target/release/maas-backend > maas.log 2>&1 &
sleep 2

echo ""
echo "✅ REST API  → http://localhost:4000"
echo "✅ gRPC      → localhost:50051 (plaintext)"
echo "✅ Metrics   → http://localhost:4000/metrics"
echo ""
echo "Quick tests:"
echo "  curl http://localhost:4000/health"
echo "  bash test_functional.sh"
echo "  bash test_grpc.sh"