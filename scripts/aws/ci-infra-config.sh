#!/usr/bin/env bash
# Escribe en CI el backend y las variables de foundation o site. Nada es
# secreto: región, nombre del ambiente, ubicación del estado y, opcionales,
# el dominio propio (DOMAIN, la raíz) y su zona de Route 53 (HOSTED_ZONE_ID).
# Con dominio, la landing va en la raíz y www, y la API en api.<raíz>.
set -euo pipefail
cd "$(dirname "$0")/../.."
stack="${1:?Uso: ci-infra-config.sh foundation|site}"
case "$stack" in foundation | site) ;; *) echo "Stack no permitido: $stack" >&2; exit 2 ;; esac
: "${TF_STATE_BUCKET:?}" "${TF_STATE_PREFIX:?}" "${AWS_REGION:?}" "${STACK_NAME:?}"
STACK="$stack" python3 - <<'PY'
import json, os, pathlib, re
bucket, prefix, region, name = (os.environ[k] for k in ('TF_STATE_BUCKET', 'TF_STATE_PREFIX', 'AWS_REGION', 'STACK_NAME'))
domain, zone = os.environ.get('DOMAIN', ''), os.environ.get('HOSTED_ZONE_ID', '')
if bool(domain) != bool(zone):
    raise SystemExit('DOMAIN y HOSTED_ZONE_ID van juntos')
if domain and not (re.fullmatch(r'([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,}', domain) and re.fullmatch(r'Z[A-Z0-9]{4,31}', zone)):
    raise SystemExit('DOMAIN o HOSTED_ZONE_ID inválido')
for value, pattern in ((bucket, r'[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]'), (prefix, r'[a-z0-9-]+(/[a-z0-9-]+)*'),
                       (region, r'[a-z]{2}-[a-z]+-[0-9]'), (name, r'[a-z][a-z0-9-]{1,30}')):
    if not re.fullmatch(pattern, value):
        raise SystemExit(f'Valor inválido: {value!r}')
stack = pathlib.Path('aws') / os.environ['STACK']
(stack / 'backend.tfbackend').write_text(
    f'bucket       = "{bucket}"\nkey          = "{prefix}/{stack.name}.tfstate"\nregion       = "{region}"\nuse_lockfile = true\nencrypt      = true\n')
tfvars = {'region': region, 'name': name}
if domain:
    tfvars |= {'domain_name': f'api.{domain}' if stack.name == 'foundation' else domain, 'hosted_zone_id': zone}
(stack / 'terraform.tfvars.json').write_text(json.dumps(tfvars, indent=2) + '\n')
PY
