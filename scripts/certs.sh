#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p .local/certs
cd .local/certs

if [[ ! -f ca.key || ! -f ca.crt ]]; then
  openssl req -x509 -newkey rsa:3072 -nodes -days 365 \
    -keyout ca.key -out ca.crt -subj '/CN=Local DevOps Lab local development CA'
fi

issue() {
  local name=$1 subject=$2 alt_names=$3
  if [[ -f "$name.key" && -f "$name.crt" ]]; then return; fi
  openssl req -new -newkey rsa:2048 -nodes -keyout "$name.key" \
    -out "$name.csr" -subj "/CN=$subject"
  printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\n' "$alt_names" > "$name.ext"
  openssl x509 -req -in "$name.csr" -CA ca.crt -CAkey ca.key -CAcreateserial \
    -days 365 -out "$name.crt" -extfile "$name.ext"
}

issue server server.local-devops-lab.svc 'DNS:server,DNS:server.local-devops-lab.svc,DNS:server.local-devops-lab.svc.cluster.local'
issue cloud localhost 'DNS:localhost,IP:127.0.0.1'
