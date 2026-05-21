# deploy-subtext-coding-agent

A deepagents-deploy recipe that drives the [Subtext](https://subtext.fullstory.com/docs) hosted-browser proof flow end-to-end from inside a LangSmith sandbox. Given a task description, the agent edits a web app in the sandbox, captures Before/After screenshots through a tunneled Subtext browser session, and produces a proof document with visual evidence + comments.

The default build serves a `Hello, world.` placeholder so the recipe runs out-of-the-box. Swap the placeholder (or pre-clone your own app) via `sandbox/Dockerfile` to point the recipe at your real UI.

## Prerequisites

| Variable | Description |
|---|---|
| `ANTHROPIC_API_KEY` | Claude model access |
| `LANGSMITH_API_KEY` | LangSmith deploy + sandbox |
| `SUBTEXT_API_KEY` | Subtext MCP server auth (Authorization header) |
| `GITHUB_TOKEN` | Optional — only if you customize `sandbox/Dockerfile` to clone a private repo |

Copy `.env.example` to `.env` and fill in the first three (the fourth is optional).

You also need `deepagents` CLI installed (`uv tool install deepagents-cli` or `pip install deepagents-cli`) and a Docker daemon for building the sandbox image.

## Deploy

This recipe requires a **custom sandbox snapshot image**: a `node:22-bookworm`-based image that bakes in Python + PyYAML, the recipe's helper scripts, and a placeholder web app. LangSmith's sandbox doesn't inherit env vars or files from the deployment runtime, so the bake is the right place to ship anything the agent needs in the shell.

### 1. Build and push the sandbox image (one-time)

```bash
cd deploy-subtext-coding-agent
IMAGE=ghcr.io/<your-gh-user>/deploy-subtext-coding-agent-sandbox \
TAG=dev \
REGISTRY_USER=<your-gh-user> \
REGISTRY_TOKEN=<gh-pat-with-write:packages> \
  ./sandbox/build-and-push.sh
```

On GHCR specifically, set the package visibility to **public** so LangSmith can pull without registry credentials. For other registries (Docker Hub, ECR, etc.), the build script just runs `docker login`/`push` — configure as appropriate.

### 2. Resolve `${VAR}` references in `mcp.json` (workaround)

`deepagents deploy` does not yet expand `${VAR}` in `mcp.json` header values ([issue #3507](https://github.com/langchain-ai/deepagents/issues/3507), fix in [PR #3506](https://github.com/langchain-ai/deepagents/pull/3506)). Until that lands, the recipe ships `mcp.json.template` with `${SUBTEXT_API_KEY}` and a small `scripts/prepare-mcp.sh` that expands it into a gitignored `mcp.json`:

```bash
./scripts/prepare-mcp.sh
```

Once PR #3506 is merged you can delete `prepare-mcp.sh`, rename `mcp.json.template` to `mcp.json`, and let deepagents do the substitution itself.

### 3. Update `deepagents.toml` and deploy

Edit `deepagents.toml` to set `[sandbox] image` to the tag you just pushed, then:

```bash
deepagents deploy
```

This provisions a LangSmith deployment and (lazily, on the first run) a sandbox booted from your custom snapshot. The agent loads the Subtext MCP server over HTTP and the skills bundled from `skills/`.

## Demo task

Open the deployment in LangSmith and send it:

> *Change the home-screen heading from "Hello, world." to "Hello, Subtext." and prove it.*

A successful run produces:

1. The edited HTML in `/workspace/web/index.html` (visible in the sandbox)
2. A Subtext proof document with Before / After / Evidence sections
3. At least one comment on the trace
4. The proof doc URL and trace URL printed in the agent's final reply

Open the trace URL to watch the hosted Subtext browser frames inline with the agent's MCP tool calls. The fact that one `connection_id`, one `doc_id`, and one `trace_id` thread through every call is empirical confirmation that the Subtext MCP session is stateful across a LangGraph run.

## Structure

```
deploy-subtext-coding-agent/
├── README.md
├── .env.example
├── AGENTS.md            ← agent system prompt (workflow phases 1-7)
├── deepagents.toml      ← agent + sandbox config
├── mcp.json.template    ← mcp.json with ${VAR} placeholders (committed)
├── sandbox/             ← custom snapshot image
│   ├── Dockerfile
│   └── build-and-push.sh
├── scripts/
│   ├── package.json     ← @fullstory/subtext-tunnel dep
│   ├── tunnel-shim.mjs  ← vendored CLI shim around TunnelClient
│   ├── upload_sightmap.py
│   └── prepare-mcp.sh   ← envsubst over mcp.json.template (workaround; see Deploy step 2)
└── skills/
    ├── proof/SKILL.md   ← orchestration core (single-pass, no heartbeat)
    ├── tunnel/SKILL.md  ← shim invocation + allowlist
    ├── live/SKILL.md    ← live-* tool catalog
    ├── docs/SKILL.md    ← proof-doc lifecycle
    ├── comments/SKILL.md ← comment tools + intent enum
    ├── shared/SKILL.md  ← MCP conventions + sightmap ordering
    └── planning/SKILL.md ← upstream deepagents planning skill
```

## Why a custom sandbox image

deepagents-deploy's LangSmith sandbox is a Firecracker microVM booted from a snapshot. `execute()` calls land in the sandbox, which doesn't inherit env vars or files from the LangGraph deployment runtime — so the recipe's helper scripts and any pre-installed tooling must be baked into the snapshot. The minimal image is small (~150 MB above the Node 22 base); customers wiring in their own app pay whatever their app's deps cost on top.

## Why a vendored tunnel shim

`@fullstory/subtext-tunnel` is published as an MCP stdio server, but `deepagents deploy`'s `mcp.json` only accepts http/sse transports. The recipe vendors a ~30-line Node shim (`scripts/tunnel-shim.mjs`) that imports the upstream package's `TunnelClient` class directly and runs it from a CLI invocation. The shim is launched via a Python double-fork from `skills/tunnel/SKILL.md` — a plain `&` (even with `setsid` + `< /dev/null`) was observed to leave the LangSmith sandbox's `execute()` hanging on inherited file descriptors.

If `@fullstory/subtext-tunnel` adds a `--relay-url` CLI mode upstream, the shim becomes a one-liner around `npx`. If LangSmith adds `execute(detach=True)`, the Python double-fork becomes a parameter flip.

## Known constraints

- **No heartbeat polling** between code edits — single-pass. Works for small tasks (typography, copy changes). For multi-minute edits where user comments may arrive mid-flow, spawn a polling subagent.
- **Loopback-only allowlist** — `TunnelClient`'s DNS-rebinding guard requires every `allowedOrigin` to resolve as loopback and have an explicit numeric port. The recipe ships one entry (`http://localhost:8081`).
- **Sandbox image must be reachable by LangSmith** — public registries work without auth; private images require workspace-level registry credentials in LangSmith.

## Resources

- [deepagents deploy docs](https://docs.langchain.com/oss/python/deepagents/going-to-production)
- [LangSmith sandbox docs](https://docs.langchain.com/langsmith/sandboxes)
- [Subtext docs](https://subtext.fullstory.com/docs)
- Issue: [deepagents `${VAR}` expansion gap](https://github.com/langchain-ai/deepagents/issues/3507) · PR: [#3506](https://github.com/langchain-ai/deepagents/pull/3506)
