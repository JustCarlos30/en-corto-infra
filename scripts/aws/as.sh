#!/usr/bin/env bash
# Corre un comando con las credenciales temporales de un perfil de AWS.
# La CLI resuelve la cadena (aws login → rol de operador), que el SDK de
# Terraform no sabe recorrer. Uso: scripts/aws/as.sh encorto-infra terraform …
set -euo pipefail
profile=${1:?Uso: as.sh <perfil> <comando…>}
shift
credentials=$(aws configure export-credentials --profile "$profile" --format env-no-export) || {
  echo "Sin sesión para ${profile}. Usa: aws login --profile encorto-admin" >&2
  exit 1
}
if ! grep -q '^AWS_SESSION_TOKEN=.' <<<"$credentials"; then
  echo 'Credenciales permanentes detectadas. Usa SSO, aws login o un rol con MFA.' >&2
  exit 1
fi
while IFS='=' read -r key value; do
  [[ "$key" =~ ^AWS_[A-Z_]+$ ]] && export "$key=$value"
done <<<"$credentials"
unset AWS_PROFILE
AWS_REGION=$(aws configure get region --profile "$profile" 2>/dev/null || true)
export AWS_REGION="${AWS_REGION:-us-east-2}"
exec "$@"
