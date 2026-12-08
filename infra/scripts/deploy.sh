#!/usr/bin/env bash
# One shot: the state bucket (created if missing), terraform init, then up.sh. Safe to rerun.
# Run from the repository root with AWS credentials. Tear it down with destroy.sh.
#
#   infra/scripts/deploy.sh [--no-build] <variables file> [state bucket]
#
# --no-build is passed to up.sh: no image build or push, for a change in the variables file only.
#
# The bucket defaults to <name>-tfstate-<account id>, which is unique across AWS.
set -euo pipefail
flags=()
if [ "${1:-}" = --no-build ]; then flags=(--no-build); shift; fi
vars=${1:?variables file}
bucket=${2:-}
tf=infra

# Plain `key = "value"` lines of the variables file.
setting() { awk -F'"' -v k="$1" '$1 ~ "^"k"[ ]*=" {print $2; exit}' "$vars"; }

name=$(setting name) region=$(setting region)
if [ -z "$bucket" ]; then
  bucket="$name-tfstate-$(aws sts get-caller-identity --query Account --output text)"
fi

echo "== state bucket $bucket"
if aws s3api head-bucket --bucket "$bucket" 2>/dev/null; then
  echo "exists"
else
  infra/scripts/create-state-bucket.sh "$bucket" "$region"
fi

echo "== terraform init"
terraform -chdir=$tf init -input=false -backend-config="bucket=$bucket" -backend-config="region=$region"

exec infra/scripts/up.sh ${flags[@]+"${flags[@]}"} "$vars"
