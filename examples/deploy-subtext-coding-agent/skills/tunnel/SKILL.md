---
name: tunnel
description: Establish a Subtext reverse tunnel from inside the LangSmith sandbox to Subtext's hosted browser via the vendored tunnel-shim.mjs. Includes allowlist syntax for OAuth/SSO redirects.
---

# Tunnel Setup (Sandbox / deepagents-deploy)

> **Context:** This skill is for the deepagents-deploy recipe. The upstream
> tunnel skill (Claude Code, runs locally) uses the `tunnel-connect`
> MCP tool. That approach is **not available here** — `deepagents deploy` rejects
> stdio MCP servers, and `@fullstory/subtext-tunnel` only ships an MCP stdio
> server. Instead this recipe vendors a Node shim (`tunnel-shim.mjs`) that
> imports `TunnelClient` directly and runs it as a long-lived background process
> inside the sandbox. See `deploy-subtext-coding-agent/IMPL_NOTES.md` for the
> full rationale.

The tunnel is the only way for the Subtext hosted browser to reach the dev server
running on `localhost:8081` inside the sandbox. The shim must be running before
`live-view-new` is called.

---

## 1. One-Time Setup (handled by the sandbox snapshot)

In this recipe the shim's dependencies (and the shim file itself) are pre-baked
into the sandbox image at `/workspace/scripts/` (see `sandbox/Dockerfile`). No
runtime `npm install` is needed.

For sanity, Phase 2 verifies the path exists:

```bash
execute("ls /workspace/scripts/tunnel-shim.mjs /workspace/scripts/node_modules > /dev/null")
```

If the path is missing, the snapshot is stale — rebuild and redeploy.

---

## 2. The Flow (Phase 3)

### Step 1 — Allocate the relay

```
live-tunnel() → { relayUrl, connectionId, sightmapUploadUrl }   # JSON field is camelCase; see `shared` skill
```

Save `relayUrl` and `connectionId`. You will pass `connectionId` to
`live-view-new` in Phase 3 after the tunnel is ready.

### Step 2 — Start the shim in the background

```bash
execute("python3 - <<'PY'
import os, sys
pid = os.fork()
if pid > 0:
    open('/tmp/tunnel.pid','w').write(str(pid))
    print('shim launched, pid', pid)
    sys.exit(0)
os.setsid()
# child: explicitly redirect every inherited fd before exec
os.dup2(os.open('/dev/null', os.O_RDONLY), 0)
os.dup2(os.open('/tmp/tunnel-ready.json', os.O_WRONLY|os.O_CREAT|os.O_TRUNC, 0o644), 1)
os.dup2(os.open('/tmp/tunnel.log',        os.O_WRONLY|os.O_CREAT|os.O_TRUNC, 0o644), 2)
os.chdir('/workspace/scripts')
os.execvp('node', ['node', '/workspace/scripts/tunnel-shim.mjs',
                   '<relayUrl>', 'http://localhost:8081'])
PY")
```

> **Why a Python double-fork instead of `&`:** the LangSmith sandbox's
> `execute()` keeps the call open while the spawned process has any inherited
> file descriptors back to the calling shell. Plain `&` (even with `setsid` and
> `< /dev/null`) was observed to hang indefinitely in T17. The Python pattern
> above forks once, *then* the child calls `setsid()` and explicitly `dup2()`s
> fd 0, 1, 2 to files before `execvp`'ing node. The parent prints the child PID
> and exits — `execute()` returns immediately, the shim runs as a true daemon.

For this PoC the placeholder static server is the only proxy target, so a single
loopback allowlist entry suffices. If your real backend talks to additional
origins (OAuth IdPs etc.), each must follow the strict grammar in §3 —
including an **explicit numeric port**. Non-conforming entries cause the shim
to crash on startup with `Error: invalid origin pattern ...`.

Shell-quoting rules:
- Wrap the entire outer command in double quotes (for `execute()`).
- Use **single quotes** around the relay URL and the origin string inside the
  shell command to avoid word-splitting or glob expansion.

### Step 3 — Wait for readiness

The shim prints a single JSON line to stdout when `state="ready"`, then stays
alive. Redirect stdout to `/tmp/tunnel-ready.json` (Step 2 above), then poll:

```bash
execute("for i in $(seq 1 100); do \
  if [ -s /tmp/tunnel-ready.json ]; then cat /tmp/tunnel-ready.json; exit 0; fi; \
  sleep 0.2; \
done; echo 'tunnel did not become ready'; tail -50 /tmp/tunnel.log; exit 1")
```

This polls for up to 20 s (100 × 200 ms). On success you get JSON like:

```json
{"state":"ready","tunnelId":"...","connectionId":"...","traceId":"..."}
```

Once the tunnel is ready, open a browser view:

```
live-view-new({ connection_id: "<connectionId from live-tunnel>", url: "http://localhost:8081" })
```

---

## 3. Allowlist Semantics

The `allowedOrigins` list passed to `tunnel-shim.mjs` is forwarded verbatim to
`TunnelClient`:

| Origin | Purpose |
|--------|---------|
| `http://localhost:8081` | The dev server inside the sandbox — the tunnel's actual proxy target. Must be loopback (enforced by `TunnelClient`'s DNS-rebinding guard). |

The `TunnelClient` allowlist grammar (from `allowlist.ts`), confirmed empirically
during T17:

- **Exact origin:** `scheme://host:port` — e.g. `http://localhost:8081`. **The
  port is required**; non-numeric or missing ports cause the shim to crash with
  `Error: invalid origin pattern ...: must be host:port with an explicit numeric port`.
- **Subdomain wildcard:** `scheme://*.suffix:port` — matches any subdomain on
  the given scheme and port. Still requires an explicit port.
- No bare `*`. No port ranges. No paths.
- **Loopback-only constraint:** hosts must resolve as loopback — `localhost`,
  `127.x`, `::1`, `*.test`, `*.localhost`. Public hostnames like `*.supabase.co`
  used to be documented as "outbound allowlist" but the upstream shim's
  `parseOriginPattern` rejects them at construction. For PoC purposes against a
  local static server, those entries aren't needed anyway.

> **Empirical note (T17):** earlier drafts of this skill included
> `'https://*.supabase.co'`, `'https://accounts.google.com'`, and
> `'https://oauth2.googleusercontent.com'` for OAuth redirect coverage. Those
> all crashed `tunnel-shim.mjs` on startup because they lack explicit ports.
> If you really need OAuth coverage in your own recipe, format them as
> `'https://accounts.google.com:443'` (etc.) — but verify the loopback guard
> still allows them, which it may not. OAuth round-trips are **not** part of
> this PoC acceptance
> criteria. If needed, document the narrowed invocation:
>
> ```bash
> node tunnel-shim.mjs '<relayUrl>' 'http://localhost:8081'
> ```

---

## 4. Cleanup (Phase 7)

```bash
execute("kill $(cat /tmp/tunnel.pid) 2>/dev/null || true")
```

The shim handles `SIGTERM`: it calls `client.disconnect()` then exits 0.

Alternatively, calling `live-disconnect` on the Subtext MCP server tears down
the relay side. When the relay drops the WebSocket, the shim detects the
disconnection and exits on its own — no explicit `kill` required in that case.

---

## 5. Failure Modes

The shim exits with a specific code on failure:

| Exit code | Meaning | Recovery |
|-----------|---------|---------|
| `2` | Bad usage — missing `relayUrl` or no `allowedOrigins`. | Fix the `execute()` call; check quoting. |
| `3` | Resume token rejected — the `relayUrl` is stale. | Call `live-tunnel()` again for a fresh `relayUrl`, then re-run `tunnel-shim.mjs`. |
| `4` | Did not reach `state="ready"` within 10 s. | Check `/tmp/tunnel.log` for the underlying error (network issue, allowlist parse failure, relay unreachable). If the log shows an allowlist error, narrow to `http://localhost:8081` only and retry. |

On exit code `3` or `4`, the polling command in Step 3 above will also emit the
tail of `/tmp/tunnel.log` before exiting non-zero — read that output before
retrying.

---

## Notes

- The shim (`tunnel-shim.mjs`) is vendored at
  `scripts/tunnel-shim.mjs in this recipe (baked into the sandbox image at /workspace/scripts/tunnel-shim.mjs)`. It must not be edited
  during a recipe run — it is part of the recipe's static scaffold.
- `tunnel-shim.mjs` depends on `@fullstory/subtext-tunnel` declared in
  `scripts/package.json in this recipe (baked into the sandbox image at /workspace/scripts/package.json)`. The `npm install` in
  Section 1 installs it.
- Only one tunnel per sandbox run is needed. The tunnel carries all origins in
  its allowlist; do not start a second shim instance.
- The shim writes nothing to `/tmp/tunnel-ready.json` until `state="ready"`.
  The polling loop in Step 3 uses `[ -s ... ]` (non-empty file) as the readiness
  signal, which is correct.
- If `live-view-new` returns a `chrome-error://chromewebdata/` page after
  the tunnel is marked ready, the most likely cause is an allowlist miss on a
  redirect. Kill the shim, call `live-tunnel()` again, and restart with an
  expanded allowlist (or narrowed if public domains are causing construction
  errors).
