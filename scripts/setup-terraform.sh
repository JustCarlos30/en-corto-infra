#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(cat .terraform-version)
if [[ "$version" != "1.14.0" || "$(uname -s)" != Linux || "$(uname -m)" != x86_64 ]]; then
  echo 'Este instalador verificado requiere Terraform 1.14.0, Linux x86_64.' >&2
  exit 1
fi
mkdir -p .tools/bin .tools/downloads
archive="terraform_${version}_linux_amd64.zip"
curl --fail --location --silent --show-error --max-time 120 \
  "https://releases.hashicorp.com/terraform/${version}/${archive}" \
  -o ".tools/downloads/${archive}"
(
  cd .tools/downloads
  echo "33ac217458ba8b44ce2813553083bc132c9a07e41a79c2e3627977682d283093  ${archive}" | sha256sum --check
)
unzip -p ".tools/downloads/${archive}" terraform > .tools/bin/terraform
chmod 755 .tools/bin/terraform
.tools/bin/terraform version
