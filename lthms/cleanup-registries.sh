#!/usr/bin/env bash
# Delete the LTHMS repositories (and every image in them) from Amazon ECR.
# Run this only when you have finished the course: later lessons reuse the same images.
#
#   ./cleanup-registries.sh          asks first
#   ./cleanup-registries.sh -y       no question
set -euo pipefail
cd "$(dirname "$0")"

REPOS=(lthms-frontend lthms-patient-service lthms-doctor-service lthms-appointment-service lthms-billing-service lthms-pharmacy-service)
REGION="${AWS_REGION:-}"
if [ -z "$REGION" ] && [ -f .registry.env ]; then
  # shellcheck disable=SC1091
  REGION="$(. ./.registry.env; echo "$REGION")"
fi
REGION="${REGION:-$(aws configure get region 2>/dev/null || echo us-east-1)}"

echo "This deletes these ECR repositories in $REGION and all their images:"
printf '  %s\n' "${REPOS[@]}"
if [ "${1:-}" != "-y" ]; then
  read -r -p "Type delete to continue: " answer
  [ "$answer" = delete ] || { echo "Cancelled."; exit 0; }
fi
for repo in "${REPOS[@]}"; do
  if aws ecr delete-repository --region "$REGION" --repository-name "$repo" --force >/dev/null 2>&1; then
    echo "  deleted $repo"
  else
    echo "  $repo not found"
  fi
done
echo
echo "Docker Hub repositories are free to keep. To remove them: hub.docker.com → Repositories → Settings → Delete."
