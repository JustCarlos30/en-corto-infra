#!/usr/bin/env bash
# Escribe en CI la configuración de runtime desde variables del environment
# release-runtime de GitHub. Nada de esto es secreto: los secretos viven en
# Secrets Manager y ECS los lee al arrancar cada tarea.
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${TF_STATE_BUCKET:?}" "${TF_STATE_PREFIX:?}" "${AWS_REGION:?}" "${RUNTIME_TFVARS_JSON:?}" "${RELEASE_IMAGES:?}"
python3 - <<'PY'
import json, os, pathlib, re
bucket, prefix, region = os.environ['TF_STATE_BUCKET'], os.environ['TF_STATE_PREFIX'], os.environ['AWS_REGION']
for value, pattern in ((bucket, r'[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]'), (prefix, r'[a-z0-9-]+(/[a-z0-9-]+)*'), (region, r'[a-z]{2}-[a-z]+-[0-9]')):
    if not re.fullmatch(pattern, value):
        raise SystemExit(f'Valor inválido: {value!r}')
runtime = pathlib.Path('infra/aws/runtime')
(runtime / 'backend.tfbackend').write_text(
    f'bucket       = "{bucket}"\nkey          = "{prefix}/runtime.tfstate"\nregion       = "{region}"\nuse_lockfile = true\nencrypt      = true\n')
tfvars = json.loads(os.environ['RUNTIME_TFVARS_JSON'])
images = json.loads(os.environ['RELEASE_IMAGES'])
if not isinstance(tfvars, dict) or 'images' in tfvars:
    raise SystemExit('RUNTIME_TFVARS_JSON debe ser un objeto sin "images".')
if set(images) != {'images'}:
    raise SystemExit('RELEASE_IMAGES debe venir de publish-images.sh.')
(runtime / 'terraform.tfvars.json').write_text(json.dumps(tfvars, indent=2) + '\n')
(runtime / 'release.auto.tfvars.json').write_text(json.dumps(images, indent=2) + '\n')
PY
