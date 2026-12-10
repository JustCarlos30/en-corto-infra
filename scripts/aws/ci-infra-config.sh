#!/usr/bin/env bash
# Escribe en CI el backend y las variables de foundation o site. Nada es
# secreto: región, nombre del ambiente y ubicación del estado.
set -euo pipefail
cd "$(dirname "$0")/../.."
stack="${1:?Uso: ci-infra-config.sh foundation|site}"
case "$stack" in foundation | site) ;; *) echo "Stack no permitido: $stack" >&2; exit 2 ;; esac
: "${TF_STATE_BUCKET:?}" "${TF_STATE_PREFIX:?}" "${AWS_REGION:?}" "${STACK_NAME:?}"
STACK="$stack" python3 - <<'PY'
import json, os, pathlib, re
bucket, prefix, region, name = (os.environ[k] for k in ('TF_STATE_BUCKET', 'TF_STATE_PREFIX', 'AWS_REGION', 'STACK_NAME'))
for value, pattern in ((bucket, r'[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]'), (prefix, r'[a-z0-9-]+(/[a-z0-9-]+)*'),
                       (region, r'[a-z]{2}-[a-z]+-[0-9]'), (name, r'[a-z][a-z0-9-]{1,30}')):
    if not re.fullmatch(pattern, value):
        raise SystemExit(f'Valor inválido: {value!r}')
stack = pathlib.Path('infra/aws') / os.environ['STACK']
(stack / 'backend.tfbackend').write_text(
    f'bucket       = "{bucket}"\nkey          = "{prefix}/{stack.name}.tfstate"\nregion       = "{region}"\nuse_lockfile = true\nencrypt      = true\n')
(stack / 'terraform.tfvars.json').write_text(json.dumps({'region': region, 'name': name}, indent=2) + '\n')
PY
