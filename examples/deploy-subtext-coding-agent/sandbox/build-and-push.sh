#!/usr/bin/env bash
# Build the deploy-subtext-coding-agent sandbox image and push it to a registry
# LangSmith can pull from (public registries work without auth; private images
# require workspace-level registry credentials in LangSmith).
#
# Required env:
#   IMAGE   — image reference to build/push, e.g. ghcr.io/<you>/deploy-subtext-coding-agent-sandbox
#   TAG     — image tag, e.g. dev (defaults to "dev")
#
# Optional env:
#   REGISTRY_USER     — username for `docker login` (defaults to the GitHub user
#                       parsed from $IMAGE when IMAGE starts with ghcr.io/)
#   REGISTRY_TOKEN    — password/token for `docker login`. For ghcr.io this is
#                       a GitHub PAT with `write:packages` scope.
#   DOCKER_HOST       — point at Colima or another Docker socket if needed
#                       (auto-detected for ~/.colima/default/docker.sock).
#   SKIP_PUSH=1       — build locally, skip docker login + push.
#   GITHUB_TOKEN      — only if you uncomment the "Optional: clone a customer
#                       repo" block in sandbox/Dockerfile and your repo is
#                       private; passed via BuildKit secret so the PAT never
#                       lands in an image layer.
#   REPO_URL/REPO_REF — only if you uncomment the customer-repo block in
#                       sandbox/Dockerfile.
#
# After push, make sure LangSmith can pull the image. For public GHCR packages
# this is a one-click visibility toggle in the GitHub UI.

set -euo pipefail

if ! command -v docker >/dev/null 2>&1; then
  echo "error: docker not on PATH" >&2
  exit 1
fi

# Auto-detect Colima if the default socket isn't there
if [ -z "${DOCKER_HOST:-}" ] && [ ! -S /var/run/docker.sock ] \
   && [ -S "$HOME/.colima/default/docker.sock" ]; then
  export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"
  echo "→ using DOCKER_HOST=$DOCKER_HOST (Colima)"
fi

if [ -z "${IMAGE:-}" ]; then
  echo "error: IMAGE not set. Example:" >&2
  echo "  IMAGE=ghcr.io/<you>/deploy-subtext-coding-agent-sandbox $0" >&2
  exit 1
fi
TAG="${TAG:-dev}"

cd "$(dirname "$0")/.."   # → deploy-subtext-coding-agent/

# Stage the scripts/ directory into the sandbox/ build context.
# (Dockerfile COPYs from sandbox/scripts/, not ../scripts/, so we mirror.)
rm -rf sandbox/scripts
mkdir -p sandbox/scripts
cp scripts/tunnel-shim.mjs sandbox/scripts/
cp scripts/upload_sightmap.py sandbox/scripts/
cp scripts/package.json sandbox/scripts/

# Build args (only used when the customer-repo block in the Dockerfile is uncommented)
BUILD_ARGS=()
[ -n "${REPO_URL:-}" ] && BUILD_ARGS+=(--build-arg "REPO_URL=$REPO_URL")
[ -n "${REPO_REF:-}" ] && BUILD_ARGS+=(--build-arg "REPO_REF=$REPO_REF")

# BuildKit secret: only mount gh_token when a real GITHUB_TOKEN is set. The
# default Dockerfile doesn't reference it; this is here for the customer-repo case.
SECRET_FLAGS=()
[ -n "${GITHUB_TOKEN:-}" ] && SECRET_FLAGS+=(--secret id=gh_token,env=GITHUB_TOKEN)

echo "=== building $IMAGE:$TAG ==="
DOCKER_BUILDKIT=1 docker build \
  "${SECRET_FLAGS[@]}" \
  "${BUILD_ARGS[@]}" \
  --platform linux/amd64 \
  --progress plain \
  -t "$IMAGE:$TAG" \
  -f sandbox/Dockerfile \
  sandbox

if [ "${SKIP_PUSH:-0}" = "1" ]; then
  echo "=== SKIP_PUSH=1 — built locally, not pushing ==="
  exit 0
fi

# Resolve registry username for ghcr.io if not provided
if [ -z "${REGISTRY_USER:-}" ] && [[ "$IMAGE" == ghcr.io/* ]]; then
  REGISTRY_USER="${IMAGE#ghcr.io/}"
  REGISTRY_USER="${REGISTRY_USER%%/*}"
fi

REGISTRY="${IMAGE%%/*}"

if [ -n "${REGISTRY_TOKEN:-}" ]; then
  echo "=== logging into $REGISTRY as ${REGISTRY_USER:-<unset>} ==="
  echo "$REGISTRY_TOKEN" | docker login "$REGISTRY" -u "${REGISTRY_USER:-_}" --password-stdin
else
  echo "→ REGISTRY_TOKEN not set; assuming docker is already logged in to $REGISTRY"
fi

echo "=== pushing $IMAGE:$TAG ==="
docker push "$IMAGE:$TAG"

echo
echo "=== done ==="
echo "Image: $IMAGE:$TAG"
echo
echo "Next:"
echo "  • If using GHCR, make the package public so LangSmith can pull it"
echo "    without registry credentials."
echo "  • Set [sandbox] image = \"$IMAGE:$TAG\" in deepagents.toml."
echo "  • \`deepagents deploy\`."
