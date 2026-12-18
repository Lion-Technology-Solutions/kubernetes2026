#!/usr/bin/env bash
# Generate ready-to-apply manifests for every lesson from its templates/ folder.
#
#   ./render-manifests.sh dockerhub     images from Docker Hub (public, no pull secret)
#   ./render-manifests.sh ecr           images from your private Amazon ECR (run ./ecr-pull-secret.sh)
#
# Reads the registries and tag that build-push.sh saved in .registry.env.
# Each NN-*/templates/*.yaml (01-..., 02-...) becomes NN-*/manifests/*.yaml with
#   __REGISTRY__ → docker.io/<user>  or  <account>.dkr.ecr.<region>.amazonaws.com
#   __TAG__      → the image tag, e.g. 1.0.0
set -euo pipefail
cd "$(dirname "$0")"

CHOICE="${1:-dockerhub}"
[ -f .registry.env ] || { echo "No .registry.env yet: run ./build-push.sh first."; exit 1; }
# shellcheck disable=SC1091
. ./.registry.env

case "$CHOICE" in
  dockerhub) REGISTRY="$DOCKERHUB_REGISTRY" ;;
  ecr) REGISTRY="$ECR_REGISTRY" ;;
  *) echo "Usage: $0 dockerhub|ecr"; exit 1 ;;
esac
[ -n "$REGISTRY" ] || { echo "Nothing was pushed to $CHOICE. Run ./build-push.sh with that registry first."; exit 1; }

count=0
for templates in ../[0-9][0-9]-*/templates; do
  [ -d "$templates" ] || continue
  out="$(dirname "$templates")/manifests"
  rm -rf "$out"
  mkdir -p "$out"
  while IFS= read -r -d '' file; do
    rel="${file#"$templates"/}"
    mkdir -p "$out/$(dirname "$rel")"
    sed -e "s#__REGISTRY__#$REGISTRY#g" -e "s#__TAG__#$TAG#g" "$file" > "$out/$rel"
    count=$((count + 1))
  done < <(find "$templates" -type f -name '*.yaml' -print0)
  echo "  $out"
done
echo "Rendered $count manifests with images from $REGISTRY (tag $TAG)."
