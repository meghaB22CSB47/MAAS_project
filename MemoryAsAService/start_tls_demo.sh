#!/bin/bash
# start_tls_demo.sh — Starts MaaS with TLS enabled on port 4000
# Run gen_certs.sh first if certs/ doesn't exist
set -e

if [ ! -f "certs/server.crt" ] || [ ! -f "certs/server.key" ]; then
  echo "⚠  TLS certs not found. Generating now..."
  bash gen_certs.sh
fi

echo "Building MaaS backend..."
cd maas-backend && cargo build --release && cd ..

echo ""
echo "Starting MaaS with TLS..."
export MAAS_TLS_ENABLED=true
export MAAS_TLS_CERT=certs/server.crt
export MAAS_TLS_KEY=certs/server.key

pkill maas-backend 2>/dev/null || true
nohup ./maas-backend/target/release/maas-backend > maas.log 2>&1 &
sleep 2

echo ""
echo "✅ MaaS REST (HTTPS) → https://localhost:4000"
echo "✅ MaaS gRPC         → localhost:50051"
echo ""
echo "Test with:"
echo "  bash test_tls.sh"
echo "  bash test_grpc.sh"
echo "  bash test_functional.sh  (set MAAS_TLS_URL=https://localhost:4000)"
