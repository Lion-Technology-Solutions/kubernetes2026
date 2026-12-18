#!/usr/bin/env bash
# LionTech Health Management System (LTHMS) - fresh start.
# Delete every LTHMS image from Docker Hub and from this computer (and, if you ask, from Amazon ECR),
# plus the files build-push.sh generated, so you can run ./build-push.sh again from zero.
#
#   ./fresh-start.sh -u <dockerhub-user>          Docker Hub + this computer (asks first)
#   ./fresh-start.sh -u <dockerhub-user> --ecr    ...and the Amazon ECR repositories too (needs AWS CLI)
#   ./fresh-start.sh --local-only                 only this computer
#   ./fresh-start.sh -u <user> --dockerhub-only   only Docker Hub
#   add -y to skip the question (for scripts)
#
# Docker Hub needs an access token with "Read, Write, Delete" permission
# (hub.docker.com → Account settings → Personal access tokens). Give it in DOCKERHUB_TOKEN,
# or the script asks for it (typing is hidden). The token is never saved.
#
# Deletes: Docker Hub repositories <user>/lthms-*  ·  local images named lthms-* (any registry,
# any tag) and the Docker Compose stack  ·  the build cache  ·  .registry.env and lesson-*/manifests/
set -euo pipefail
cd "$(dirname "$0")"

REPOS=(lthms-frontend lthms-patient-service lthms-doctor-service lthms-appointment-service lthms-billing-service lthms-pharmacy-service)
DOCKERHUB_USER="${DOCKERHUB_USER:-}"
DO_DOCKERHUB=1
DO_LOCAL=1
DO_ECR=0
ASSUME_YES=0

while [ $# -gt 0 ]; do
  case "$1" in
    -u) DOCKERHUB_USER="$2"; shift 2 ;;
    --ecr) DO_ECR=1; shift ;;
    --local-only) DO_DOCKERHUB=0; shift ;;
    --dockerhub-only) DO_LOCAL=0; shift ;;
    -y) ASSUME_YES=1; shift ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)"; exit 1 ;;
  esac
done

say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
fail() { printf '\033[1;31mERROR:\033[0m %s\n' "$*"; exit 1; }

# The Docker Hub user build-push.sh used, if none was given.
if [ "$DO_DOCKERHUB" = 1 ] && [ -z "$DOCKERHUB_USER" ] && [ -f .registry.env ]; then
  # shellcheck disable=SC1091
  DOCKERHUB_USER="$(. ./.registry.env; echo "${DOCKERHUB_REGISTRY#docker.io/}")"
fi
if [ "$DO_DOCKERHUB" = 1 ]; then
  [ -n "$DOCKERHUB_USER" ] || fail "Give your Docker Hub user with -u <user> (or use --local-only)."
  [[ "$DOCKERHUB_USER" =~ ^[a-z0-9]+([._-][a-z0-9]+)*$ ]] || fail "'$DOCKERHUB_USER' is not a valid Docker Hub user name."
  command -v curl >/dev/null || fail "curl is not installed."
fi
if [ "$DO_LOCAL" = 1 ]; then
  command -v docker >/dev/null || fail "Docker is not installed."
  docker info >/dev/null 2>&1 || fail "Docker is not running (or permission denied: sudo usermod -aG docker \$USER, then newgrp docker)."
fi

# ── Confirm ──────────────────────────────────────────────────────────────────
echo "This permanently deletes:"
if [ "$DO_DOCKERHUB" = 1 ]; then
  for repo in "${REPOS[@]}"; do echo "  - Docker Hub: $DOCKERHUB_USER/$repo (every tag)"; done
fi
if [ "$DO_LOCAL" = 1 ]; then
  echo "  - This computer: every image named lthms-*, the Docker Compose stack and its volumes, the build cache"
  echo "  - Generated files: .registry.env and lesson-*/manifests/"
fi
[ "$DO_ECR" = 1 ] && echo "  - Amazon ECR: the six lthms-* repositories (via ./cleanup-registries.sh)"
echo
echo "Pods already running in a cluster keep working, but a new Pod cannot pull these images until you"
echo "run ./build-push.sh again."
if [ "$ASSUME_YES" != 1 ]; then
  read -r -p "Type delete to continue: " answer
  [ "$answer" = delete ] || { echo "Cancelled. Nothing was deleted."; exit 0; }
fi

# ── Docker Hub ───────────────────────────────────────────────────────────────
if [ "$DO_DOCKERHUB" = 1 ]; then
  say "Docker Hub: $DOCKERHUB_USER"
  token="${DOCKERHUB_TOKEN:-}"
  if [ -z "$token" ]; then
    read -r -s -p "Docker Hub access token (Read, Write, Delete): " token
    echo
  fi
  [ -n "$token" ] || fail "No token given."

  body="$(printf '{"username":"%s","password":"%s"}' "$DOCKERHUB_USER" "$token")"
  jwt="$(curl -fsS -X POST -H 'Content-Type: application/json' -d "$body" \
          https://hub.docker.com/v2/users/login/ 2>/dev/null \
        | sed -n 's/.*"token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')" || true
  unset token body
  [ -n "$jwt" ] || fail "Docker Hub login failed. Check the user name and that the token has Delete permission."

  for repo in "${REPOS[@]}"; do
    code="$(curl -sS -o /dev/null -w '%{http_code}' -X DELETE \
              -H "Authorization: Bearer $jwt" \
              "https://hub.docker.com/v2/repositories/$DOCKERHUB_USER/$repo/")" || code="000"
    case "$code" in
      200|202|204) echo "  deleted   $DOCKERHUB_USER/$repo" ;;
      404)         echo "  not found $DOCKERHUB_USER/$repo" ;;
      401|403)     echo "  REFUSED   $DOCKERHUB_USER/$repo (token needs Delete permission)" ;;
      *)           echo "  FAILED    $DOCKERHUB_USER/$repo (HTTP $code)" ;;
    esac
  done
  unset jwt
fi

# ── Amazon ECR ───────────────────────────────────────────────────────────────
if [ "$DO_ECR" = 1 ]; then
  say "Amazon ECR"
  ./cleanup-registries.sh -y
fi

# ── This computer ────────────────────────────────────────────────────────────
if [ "$DO_LOCAL" = 1 ]; then
  say "This computer"
  if [ -f docker-compose.yml ]; then
    docker compose down --rmi all --volumes --remove-orphans >/dev/null 2>&1 \
      && echo "  Docker Compose stack, its images and volumes removed" || true
  fi

  # Every image whose name ends in lthms-<something>, from any registry, with any tag.
  images="$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '(^|/)lthms-[a-z-]+:' || true)"
  if [ -n "$images" ]; then
    echo "$images" | while read -r img; do
      docker rmi -f "$img" >/dev/null 2>&1 && echo "  removed   $img" || echo "  in use    $img (stop the container using it, then re-run)"
    done
  else
    echo "  no lthms-* images found"
  fi

  docker builder prune -af >/dev/null 2>&1 && echo "  build cache cleared" || true
  docker image prune -f >/dev/null 2>&1 || true

  rm -f .registry.env
  rm -rf ../lesson-*/manifests
  echo "  removed .registry.env and lesson-*/manifests/"
fi

printf '\n\033[1;32mFresh start ready.\033[0m Rebuild and push with:  ./build-push.sh -u %s\n' "${DOCKERHUB_USER:-<dockerhub-user>}"
