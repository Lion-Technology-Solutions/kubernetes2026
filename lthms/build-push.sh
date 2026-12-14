#!/usr/bin/env bash
# LionTech Health Management System (LTHMS) - build, tag and push every image, then generate the
# Kubernetes manifests for every lesson.
#
#   ./build-push.sh -u <dockerhub-user>            Docker Hub + Amazon ECR (default)
#   ./build-push.sh -u <dockerhub-user> --no-ecr   Docker Hub only
#   ./build-push.sh --no-dockerhub                 Amazon ECR only
#
# Options
#   -u USER        Docker Hub user or organisation (or set DOCKERHUB_USER)
#   -r REGION      AWS region for ECR (default: your AWS CLI region, else us-east-1)
#   -t TAG         image tag / app version (default 1.0.0)
#   -m REGISTRY    which registry the generated manifests pull from: dockerhub or ecr
#                  (default: dockerhub when pushed there, else ecr)
#   -p PLATFORM    image platform (default linux/amd64, the lab's EC2 servers)
#   --no-dockerhub / --no-ecr   skip a registry
#
# Images:  docker.io/<user>/lthms-<service>:<tag>
#          <account>.dkr.ecr.<region>.amazonaws.com/lthms-<service>:<tag>
set -euo pipefail
cd "$(dirname "$0")"

SERVICES=(frontend patient doctor appointment billing pharmacy)
DOCKERHUB_USER="${DOCKERHUB_USER:-}"
REGION="${AWS_REGION:-$(aws configure get region 2>/dev/null || true)}"
REGION="${REGION:-us-east-1}"
TAG="${TAG:-1.0.0}"
PLATFORM="linux/amd64"
MANIFEST_REGISTRY=""
USE_DOCKERHUB=1
USE_ECR=1

while [ $# -gt 0 ]; do
  case "$1" in
    -u) DOCKERHUB_USER="$2"; shift 2 ;;
    -r) REGION="$2"; shift 2 ;;
    -t) TAG="$2"; shift 2 ;;
    -m) MANIFEST_REGISTRY="$2"; shift 2 ;;
    -p) PLATFORM="$2"; shift 2 ;;
    --no-dockerhub) USE_DOCKERHUB=0; shift ;;
    --no-ecr) USE_ECR=0; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)"; exit 1 ;;
  esac
done

say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
fail() { printf '\033[1;31mERROR:\033[0m %s\n' "$*"; exit 1; }
image_name() { [ "$1" = frontend ] && echo "lthms-frontend" || echo "lthms-$1-service"; }

[[ "$TAG" =~ ^[A-Za-z0-9_.-]{1,64}$ ]] || fail "Tag '$TAG' is not a valid image tag."
command -v docker >/dev/null || fail "Docker is not installed (see PREREQUISITES.md)."
docker info >/dev/null 2>&1 || fail "Docker is not running. Start Docker Desktop (or the docker service) and try again."
docker buildx version >/dev/null 2>&1 || fail "docker buildx is missing. Update Docker Desktop / install the buildx plugin."

if [ "$USE_DOCKERHUB" = 1 ] && [ -z "$DOCKERHUB_USER" ]; then
  fail "Give your Docker Hub user with -u <user> (or use --no-dockerhub)."
fi
[ "$USE_DOCKERHUB" = 1 ] || [ "$USE_ECR" = 1 ] || fail "Nothing to push: both registries are disabled."

TAGS_FOR=()   # filled per service below
DOCKERHUB_REGISTRY=""
ECR_REGISTRY=""

# ── Docker Hub ──────────────────────────────────────────────────────────────
if [ "$USE_DOCKERHUB" = 1 ]; then
  [[ "$DOCKERHUB_USER" =~ ^[a-z0-9]+([._-][a-z0-9]+)*$ ]] || fail "'$DOCKERHUB_USER' is not a valid Docker Hub user name (lower case)."
  DOCKERHUB_REGISTRY="docker.io/$DOCKERHUB_USER"
  say "Docker Hub: $DOCKERHUB_REGISTRY"
  if ! grep -qs 'index.docker.io' "${DOCKER_CONFIG:-$HOME/.docker}/config.json"; then
    echo "Log in to Docker Hub (use an access token as the password: Account settings → Personal access tokens)."
    docker login -u "$DOCKERHUB_USER"
  fi
fi

# ── Amazon ECR ──────────────────────────────────────────────────────────────
if [ "$USE_ECR" = 1 ]; then
  command -v aws >/dev/null || fail "AWS CLI not found (or use --no-ecr)."
  ACCOUNT="$(aws sts get-caller-identity --query Account --output text 2>/dev/null)" \
    || fail "AWS credentials not working. Run: aws configure   (or use --no-ecr)"
  ECR_REGISTRY="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"
  say "Amazon ECR: $ECR_REGISTRY"
  for service in "${SERVICES[@]}"; do
    repo="$(image_name "$service")"
    if ! aws ecr describe-repositories --region "$REGION" --repository-names "$repo" >/dev/null 2>&1; then
      echo "  creating repository $repo"
      aws ecr create-repository --region "$REGION" --repository-name "$repo" \
        --image-scanning-configuration scanOnPush=true --image-tag-mutability MUTABLE >/dev/null
    fi
  done
  aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$ECR_REGISTRY"
fi

# ── Build and push ──────────────────────────────────────────────────────────
say "Building ${#SERVICES[@]} images for $PLATFORM, tag $TAG"
for service in "${SERVICES[@]}"; do
  name="$(image_name "$service")"
  TAGS_FOR=()
  [ -n "$DOCKERHUB_REGISTRY" ] && TAGS_FOR+=(-t "$DOCKERHUB_REGISTRY/$name:$TAG")
  [ -n "$ECR_REGISTRY" ] && TAGS_FOR+=(-t "$ECR_REGISTRY/$name:$TAG")
  echo "  → $name"
  docker buildx build --platform "$PLATFORM" -f "services/$service/Dockerfile" \
    --build-arg "APP_VERSION=$TAG" --label "org.opencontainers.image.version=$TAG" \
    --label "org.opencontainers.image.source=https://github.com/Lion-Technology-Solutions/kubernetes2026" \
    "${TAGS_FOR[@]}" --push .
done

# ── Remember what was pushed, then generate the manifests ────────────────────
cat > .registry.env <<EOF
# Written by build-push.sh on $(date -u +%Y-%m-%dT%H:%MZ). Used by render-manifests.sh.
TAG=$TAG
REGION=$REGION
DOCKERHUB_REGISTRY=$DOCKERHUB_REGISTRY
ECR_REGISTRY=$ECR_REGISTRY
EOF

if [ -z "$MANIFEST_REGISTRY" ]; then
  MANIFEST_REGISTRY=$([ -n "$DOCKERHUB_REGISTRY" ] && echo dockerhub || echo ecr)
fi
./render-manifests.sh "$MANIFEST_REGISTRY"

say "Done. Pushed:"
for service in "${SERVICES[@]}"; do
  name="$(image_name "$service")"
  [ -n "$DOCKERHUB_REGISTRY" ] && echo "  $DOCKERHUB_REGISTRY/$name:$TAG"
  [ -n "$ECR_REGISTRY" ] && echo "  $ECR_REGISTRY/$name:$TAG"
done
if [ "$MANIFEST_REGISTRY" = ecr ]; then
  echo
  echo "Manifests pull from ECR. Once your cluster is up, give it pull access:  ./ecr-pull-secret.sh"
fi
