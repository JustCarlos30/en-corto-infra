#!/usr/bin/env bash
# Comprueba el contrato HTTP público tras desplegar runtime.
set -euo pipefail
cd "$(dirname "$0")/../.."
origin=$(.tools/bin/terraform -chdir=infra/aws/runtime output -raw public_origin)
if [[ ! "$origin" =~ ^https://[a-z0-9.-]+$ ]]; then
  echo 'Origen público inválido.' >&2
  exit 1
fi
check() {
  local path=$1 expected=$2 actual
  actual=$(curl --silent --show-error --max-time 30 --output /dev/null --write-out '%{http_code}' "${origin}${path}")
  if [[ "$actual" != "$expected" ]]; then
    echo "${path}: esperaba ${expected}, recibió ${actual}" >&2
    exit 1
  fi
  echo "${path}: ${actual} OK"
}
check /health 200
check /panel 200
check /acceso 404
check /alta 404
check /auth/me 401
check /templates 404
echo 'HTTP verificado. Falta comprobar Entrar/Ayuda/Uso/Salir en WhatsApp.'
