#!/usr/bin/env bash
# Tears the whole stack down and checks that nothing billable is left. Two checks: the resources
# that actually bill are looked up directly, and the tagging API is asked for anything still
# carrying the stack's tag. The state bucket is not part of the stack and stays (it costs cents).
#
#   infra/scripts/destroy.sh <variables file>
set -euo pipefail
vars=${1:?variables file}
vars=$(cd "$(dirname "$vars")" && pwd)/$(basename "$vars")
tf=infra
get() { terraform -chdir=$tf output -raw "$1"; }

name=$(get name) region=$(get region) destroyable=$(get destroyable)
if [ "$destroyable" != true ]; then
  echo "destroyable is false: the database has deletion protection and keeps a final snapshot." >&2
  echo "Set destroyable = true in $vars and apply once, if this stack really is to be removed with its data." >&2
  exit 1
fi

terraform -chdir=$tf destroy -auto-approve -var-file="$vars"

echo "== what still bills"
left=0
check() { # <what> <command output that must be empty>
  if [ -n "$2" ]; then echo "STILL THERE ($1): $2" >&2; left=1; fi
}
check "Aurora clusters" "$(aws rds describe-db-clusters --region "$region" --query "DBClusters[?starts_with(DBClusterIdentifier, '$name')].DBClusterIdentifier" --output text)"
check "load balancers" "$(aws elbv2 describe-load-balancers --region "$region" --query "LoadBalancers[?starts_with(LoadBalancerName, '$name-')].LoadBalancerName" --output text)"
check "NAT gateways" "$(aws ec2 describe-nat-gateways --region "$region" --filter "Name=tag:Project,Values=$name" "Name=state,Values=pending,available" --query 'NatGateways[].NatGatewayId' --output text)"
check "Elastic IPs" "$(aws ec2 describe-addresses --region "$region" --filters "Name=tag:Project,Values=$name" --query 'Addresses[].PublicIp' --output text)"
check "ECR repositories" "$(aws ecr describe-repositories --region "$region" --query "repositories[?starts_with(repositoryName, '$name/')].repositoryName" --output text)"
check "ECS clusters" "$(aws ecs list-clusters --region "$region" --query "clusterArns[?contains(@, '/$name')]" --output text)"
check "network interfaces" "$(aws ec2 describe-network-interfaces --region "$region" --filters "Name=tag:Project,Values=$name" --query 'NetworkInterfaces[].NetworkInterfaceId' --output text)"
check "CloudFront distributions" "$(aws cloudfront list-distributions --query "DistributionList.Items[?Comment=='$name'].Id" --output text | grep -v '^None$' || true)"
check "KMS aliases" "$(aws kms list-aliases --region "$region" --query "Aliases[?AliasName=='alias/$name'].AliasName" --output text)"
check "secrets" "$(aws secretsmanager list-secrets --region "$region" --filters "Key=name,Values=$name/" --query 'SecretList[].Name' --output text)"

echo "== anything still tagged Project=$name"
# The tagging API lags a little behind deletions, so a name that is gone may still be listed.
check "tagged resources" "$(aws resourcegroupstaggingapi get-resources --region "$region" --tag-filters "Key=Project,Values=$name" --query 'ResourceTagMappingList[].ResourceARN' --output text | tr '\t' '\n' | grep -v ':kms:' | tr '\n' ' ' || true)"

if [ "$left" != 0 ]; then
  echo "Look at each in the console. A resource that is gone but still tagged disappears within the hour." >&2
  exit 1
fi
echo "Nothing left that bills. The budgets are part of the stack and are gone too."
