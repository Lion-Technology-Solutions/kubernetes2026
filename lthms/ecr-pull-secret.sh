#!/usr/bin/env bash
# Let the cluster pull LTHMS images from your private Amazon ECR.
#
#   ./ecr-pull-secret.sh [namespace]      (default namespace: lthms)
#
# Creates the namespace if needed, stores an ECR login as a docker-registry Secret called
# "ecr-pull", and attaches it to the namespace's default ServiceAccount, so every Pod there
# uses it without any change to the manifests. ECR logins last 12 hours: run it again next class.
set -euo pipefail
cd "$(dirname "$0")"

NAMESPACE="${1:-lthms}"
[ -f .registry.env ] || { echo "No .registry.env yet: run ./build-push.sh first."; exit 1; }
# shellcheck disable=SC1091
. ./.registry.env
[ -n "$ECR_REGISTRY" ] || { echo "No ECR registry recorded: run ./build-push.sh without --no-ecr."; exit 1; }

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NAMESPACE" create secret docker-registry ecr-pull \
  --docker-server="$ECR_REGISTRY" --docker-username=AWS \
  --docker-password="$(aws ecr get-login-password --region "$REGION")" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NAMESPACE" patch serviceaccount default -p '{"imagePullSecrets":[{"name":"ecr-pull"}]}'
echo "Pods in namespace $NAMESPACE can now pull from $ECR_REGISTRY (valid for 12 hours)."
