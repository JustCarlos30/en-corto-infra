#!/usr/bin/env bash
# Planea un stack sin tomar el lock y publica solo QUÉ recursos cambian. El
# plan completo nunca se imprime: el repositorio y sus logs son públicos.
# Escribe changed=true|false en GITHUB_OUTPUT (si existe).
set -euo pipefail
cd "$(dirname "$0")/../.."
stack="${1:?Uso: plan-summary.sh foundation|site}"
dir="infra/aws/$stack"
tf=.tools/bin/terraform
log="$(mktemp)"
plan="$(mktemp)"
trap 'rm -f "$log" "$plan"' EXIT
fail() {
  # Solo la primera línea de cada error; nunca el detalle con valores.
  grep -E '^(│ )?Error: ' "$log" | sed 's/^│ //' | head -5 >&2 || true
  echo "plan de $stack falló" >&2
  exit 1
}
$tf -chdir="$dir" init -input=false -lockfile=readonly -backend-config=backend.tfbackend -no-color >"$log" 2>&1 || fail
$tf -chdir="$dir" plan -input=false -lock=false -no-color -out="$plan" >"$log" 2>&1 || fail
summary="$($tf -chdir="$dir" show -json "$plan" | python3 -c '
import json, sys
plan = json.load(sys.stdin)
rows = []
for rc in plan.get("resource_changes", []):
    actions = rc["change"]["actions"]
    if actions in (["no-op"], ["read"]):
        continue
    rows.append(("replace" if set(actions) == {"create", "delete"} else actions[0], rc["address"]))
counts = {a: sum(1 for x, _ in rows if x == a) for a in ("create", "update", "replace", "delete")}
print("changed=" + ("true" if rows else "false"))
print(", ".join(f"{n} {a}" for a, n in counts.items() if n) or "sin cambios")
for action, address in sorted(rows):
    print(f"{action}\t{address}")
')"
changed="$(sed -n 1p <<<"$summary" | cut -d= -f2)"
headline="$(sed -n 2p <<<"$summary")"
echo "$stack: $headline"
{
  echo "### $stack: $headline"
  if [ "$changed" = true ]; then
    echo '| Acción | Recurso |'
    echo '| --- | --- |'
    sed -n '3,$p' <<<"$summary" | awk -F'\t' '{print "| " $1 " | `" $2 "` |"}'
  fi
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
[ -n "${GITHUB_OUTPUT:-}" ] && echo "changed=$changed" >>"$GITHUB_OUTPUT"
exit 0
