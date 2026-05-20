# Custom sandbox image for deploy-subtext-coding-agent.
#
# deepagents-deploy's LangSmith sandbox is a Firecracker microVM booted from a
# snapshot. The agent runtime (LangGraph deployment) is a separate environment;
# its `execute()` calls land in the sandbox, which doesn't inherit env vars or
# files from the agent runtime. So anything the agent needs in the shell — the
# helper scripts, Python tooling, and the app under test — must be baked into
# this image.
#
# Default build: minimal — bakes only Python + PyYAML + the recipe's helper
# scripts + a placeholder static page at /workspace/web/index.html. No customer
# repo, no secrets, no GitHub PAT needed.
#
#   docker build -t ghcr.io/<you>/deploy-subtext-coding-agent-sandbox:dev \
#     -f sandbox/Dockerfile sandbox
#
# Push to a registry LangSmith can pull from (public GHCR works without auth),
# then point `deepagents.toml`'s `[sandbox] image` at the tag and
# `deepagents deploy`.
#
# To bake your own app into the sandbox, uncomment the "Optional: clone a
# customer repo" block below. For private repos, build with a BuildKit secret
# so the PAT never lands in a layer:
#
#   DOCKER_BUILDKIT=1 docker build \
#     --secret id=gh_token,env=GITHUB_TOKEN \
#     --build-arg REPO_URL=https://github.com/your/repo.git \
#     --build-arg REPO_REF=main \
#     -t ghcr.io/<you>/deploy-subtext-coding-agent-sandbox:dev \
#     -f sandbox/Dockerfile sandbox

FROM node:22-bookworm

# Python is needed for the sightmap upload script. PyYAML is its only third-party dep.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 python3-pip git ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && pip3 install --break-system-packages --no-cache-dir pyyaml

# Recipe's helper scripts (tunnel-shim.mjs + upload_sightmap.py) at /workspace/scripts/.
# The build context for this Dockerfile is the sandbox/ dir; build-and-push.sh
# mirrors ../scripts/ into sandbox/scripts/ before invoking docker build.
COPY scripts/ /workspace/scripts/
RUN cd /workspace/scripts && npm install --no-fund --no-audit

# Placeholder web page the demo prompt edits. Subtext's hosted browser hits
# whatever http://localhost:8081 serves; for the default flow that's the
# placeholder below, served by `python3 -m http.server` (started by the agent
# in Phase 2 of the proof skill). Customers wiring in their own backend would
# replace /workspace/web/ — or run their own server from somewhere else and
# update the proof skill's Phase 2 to start it.
RUN mkdir -p /workspace/web \
 && cat > /workspace/web/index.html <<'HTML'
<!DOCTYPE html>
<html lang="en">
  <head>
    <meta charset="UTF-8">
    <title>deploy-subtext-coding-agent — placeholder</title>
    <style>
      body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; margin: 0; padding: 0; background: #fafafa; }
      .header { padding: 48px 24px; background: #4338ca; color: white; text-align: center; }
      .title { margin: 0; font-size: 48px; font-weight: 700; }
      .body { padding: 24px; max-width: 720px; margin: 0 auto; }
    </style>
  </head>
  <body>
    <div class="header">
      <h1 class="title">Hello, world.</h1>
    </div>
    <div class="body">
      <p>Placeholder page served by <code>python3 -m http.server</code> inside the
         deepagents-deploy sandbox. The recipe's demo prompt edits the &lt;h1&gt;
         text and proofs the change end-to-end via Subtext.</p>
      <p>Swap this file (or replace it from your own backend) to make the recipe
         drive proofs against your real UI.</p>
    </div>
  </body>
</html>
HTML

# -----------------------------------------------------------------------------
# Optional: clone a customer repo into the sandbox
# -----------------------------------------------------------------------------
# Uncomment this block (and pass REPO_URL/REPO_REF via --build-arg) to pre-clone
# your codebase at /workspace/app. For private repos, pass --secret id=gh_token
# so the PAT never lands in an image layer. The default flow doesn't need this.
#
# ARG REPO_URL
# ARG REPO_REF=main
# ARG APP_DIR=/workspace/app
# ARG SKIP_NPM_INSTALL=0
#
# RUN --mount=type=secret,id=gh_token \
#     GH_TOKEN=$(cat /run/secrets/gh_token 2>/dev/null || echo "") && \
#     mkdir -p $(dirname ${APP_DIR}) && \
#     if [ -n "${GH_TOKEN}" ]; then \
#       AUTH_URL=$(echo "${REPO_URL}" | sed -E "s#https://(github.com)#https://${GH_TOKEN}@\\1#"); \
#     else \
#       AUTH_URL="${REPO_URL}"; \
#     fi && \
#     git clone --depth=1 --branch ${REPO_REF} "${AUTH_URL}" ${APP_DIR} && \
#     cd ${APP_DIR} && \
#     git remote set-url origin "${REPO_URL}"   # scrub token from .git/config
#
# RUN cd ${APP_DIR} && [ "${SKIP_NPM_INSTALL}" = "1" ] || npm install --no-fund --no-audit
# -----------------------------------------------------------------------------

WORKDIR /workspace

# Sanity-check the image at build time
RUN python3 -c "import yaml; print('pyyaml ok')" \
 && cd /workspace/scripts \
 && node --input-type=module -e "import('@fullstory/subtext-tunnel/build/src/client.js').then(m => console.log('TunnelClient ok:', 'TunnelClient' in m))" \
 && ls /workspace/web/index.html >/dev/null \
 && echo "image ok"
