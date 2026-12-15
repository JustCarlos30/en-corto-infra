#!/usr/bin/env bash
# Comprueba el contrato HTTP público tras desplegar runtime.
set -euo pipefail
cd "$(dirname "$0")/../.."
origin=$(.tools/bin/terraform -chdir=aws/runtime output -raw public_origin)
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
# API v1 viva: sin token responde 401, no 404.
check /v1/me 401
# Retirados: panel viejo, sesión web por cookie y entradas anteriores.
check /panel 404
check /auth/me 404
check /acceso 404
check /alta 404
check /templates 404
echo 'HTTP verificado. Falta comprobar la entrada con Google desde la app o la web.'
