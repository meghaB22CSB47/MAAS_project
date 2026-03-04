#!/bin/bash
# gen_certs.sh — Generate self-signed TLS certs into certs/
set -e
mkdir -p certs
openssl genrsa -out certs/server.key 2048
openssl req -new -x509 -key certs/server.key -out certs/server.crt -days 365 \
  -subj "/C=US/ST=Dev/L=Dev/O=MaaS/CN=localhost"
echo "✅ Certs written to certs/server.crt and certs/server.key"
