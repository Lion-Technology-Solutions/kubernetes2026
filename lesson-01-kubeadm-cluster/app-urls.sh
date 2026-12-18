#!/usr/bin/env bash
# LionTech Academy · Kubernetes
# List the public address of every node and check the app published with a NodePort Service.
# A NodePort opens the same port on every node, so the app answers on each of these URLs.
#
#   ./app-urls.sh                 # the LionTech Health frontend (namespace lthms, Service frontend)
#   ./app-urls.sh -n dev -s web   # any other NodePort Service
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
namespace="lthms"
service="frontend"
while getopts "n:s:h" opt; do
  case "$opt" in
    n) namespace="$OPTARG" ;;
    s) service="$OPTARG" ;;
    h) sed -n '2,8p' "$0"; exit 0 ;;
    *) exit 1 ;;
  esac
done

cd "$here/terraform"
terraform output -raw control_plane_public_ip >/dev/null 2>&1 \
  || { echo "No cluster found: run ./startup.sh first."; exit 1; }

[ -n "${KUBECONFIG:-}" ] || export KUBECONFIG="$here/kubeconfig"

# The node port: read it from the Service if it exists, else the one Terraform expects.
port="$(kubectl get svc "$service" -n "$namespace" -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null || true)"
if [ -z "$port" ]; then
  port="$(terraform output -json app_urls | tr -d '[]"' | tr ',' '\n' | head -1 | sed 's/.*://')"
  echo "Service $service in namespace $namespace has no NodePort yet."
  echo "Create it first:  kubectl apply -f ../lesson-02-pods-services/manifests/20-services.yaml"
  echo
fi

ips="$(terraform output -raw control_plane_public_ip) $(terraform output -json worker_public_ips | tr -d '[]"' | tr ',' ' ')"
names="control-plane"
i=1; for _ in $(terraform output -json worker_public_ips | tr -d '[]"' | tr ',' ' '); do names="$names worker-$i"; i=$((i + 1)); done

printf '\n%-15s %-34s %s\n' "NODE" "URL" "CHECK"
set -- $names
for ip in $ips; do
  url="http://$ip:$port"
  if curl -fsS -m 4 -o /dev/null "$url/" 2>/dev/null; then result="OK"; else result="no answer"; fi
  printf '%-15s %-34s %s\n' "$1" "$url" "$result"
  shift
done

echo
echo "Open to: $(terraform output -raw nodeport_access)   (change with ./startup.sh -o, or nodeport_cidr in terraform.tfvars)"
echo "No answer? Check: kubectl get pods,svc,endpointslices -n $namespace"
echo "               and that your public IP has not changed (re-run ./startup.sh)."
