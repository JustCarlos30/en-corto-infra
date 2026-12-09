#!/usr/bin/env bash
# Formato, validación y tests de Terraform sin credenciales (proveedores simulados).
# Usa su propio directorio de datos por stack: no toca el .terraform de un
# despliegue real (que apunta al backend S3) ni necesita AWS.
set -euo pipefail
cd "$(dirname "$0")/../.."
terraform_bin="${PWD}/.tools/bin/terraform"
export TF_PLUGIN_CACHE_DIR="${PWD}/.tools/terraform-plugins"
mkdir -p "$TF_PLUGIN_CACHE_DIR"
"$terraform_bin" fmt -check -recursive infra/aws
for stack in bootstrap foundation atlas runtime site; do
  export TF_DATA_DIR="${PWD}/.tools/terraform-check/${stack}"
  "$terraform_bin" -chdir="infra/aws/${stack}" init -backend=false -input=false -lockfile=readonly >/dev/null
  "$terraform_bin" -chdir="infra/aws/${stack}" validate -no-color
  "$terraform_bin" -chdir="infra/aws/${stack}" test -no-color
done
bash -n scripts/setup-terraform.sh scripts/aws/*.sh
node scripts/docs-check.mjs
