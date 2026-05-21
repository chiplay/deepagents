---
name: proof
description: The Subtext proof flow — Bootstrap → Tunnel → Capture BEFORE → Implement → Verify AFTER → Deliver. Single-pass PoC variant (no /loop heartbeat).
---

# Proof

> **PREREQUISITE — Read before any other action:** Read skills `shared`, `live`, `comments`, `docs`, and `tunnel`. They carry the full tool catalogs; this skill references them by name rather than restating parameter lists.

**Type:** Rigid workflow — follow exactly. Skipping phases means unverified work ships.

Every code change that affects what a user sees must be visually proven. This skill creates a before/after evidence trail. No exceptions, no "it should look fine."

---

## Phase 1 — Plan

Read the task description fully. Use `write_todos` to draft a step list. The last item must read: *"drive Subtext proof flow."*

For non-trivial tasks (more than a one-line edit), read the `planning` skill before touching code. Identify:

- The files that need changing
- The URL(s) that will show the change in the browser
- Any edge cases (empty states, mobile viewport, dark mode)

---

## Phase 2 — Bootstrap

The sandbox boots from a custom snapshot image (`sandbox/Dockerfile`) that has already pre-cloned the repo into `/workspace/app`, installed Python + PyYAML, staged the recipe's helper scripts at `/workspace/scripts/`, and dropped a placeholder web page at `/workspace/web/index.html`. **The recipe serves the placeholder rather than the full Expo dev server** — the latter OOM-crashes default LangSmith sandboxes during Metro bundling, and the recipe's value is demonstrating Subtext integration, not running Metro.

### Verify the workspace layout

```bash
execute("ls -la /workspace/app/package.json /workspace/scripts/tunnel-shim.mjs /workspace/scripts/upload_sightmap.py /workspace/web/index.html")
```

Any missing path means the snapshot is wrong — stop and surface the failure.

### Start the static server

```bash
execute("python3 -m http.server 8081 --directory /workspace/web > /tmp/devserver.log 2>&1 & echo $! > /tmp/devserver.pid")
```

### Wait for `:8081` to be ready

```bash
execute("for i in $(seq 1 30); do \
  code=$(curl -s -o /dev/null -w '%{http_code}' http://localhost:8081 || true); \
  if echo \"$code\" | grep -qE '^2'; then echo 'server ready'; exit 0; fi; \
  sleep 1; \
done; echo 'server did not start in time'; tail -50 /tmp/devserver.log; exit 1")
```

> **Why placeholder, not Expo?** A previous PoC run OOM-crashed the LangSmith sandbox during `npm run web` (Metro bundling consumes 1–2 GB by itself). Since the recipe's purpose is demonstrating Subtext integration end-to-end, not running React Native Metro, we serve a static page that has the same header text the agent edits. Customers wiring in their own production server would replace `/workspace/web/` and adjust this step.
>
> See `IMPL_FINDINGS.md` ("Phase 2 OOM finding") for the trace evidence.

---

## Phase 3 — Tunnel + Connect

Read the `tunnel` skill for the full shim invocation, quoting rules, and failure modes. The sequence is:

### Step 1 — Allocate the relay

```
live-tunnel()
  → { relayUrl, connectionId, sightmapUploadUrl }   # JSON field is camelCase; see `shared` skill
```

Save all three values.

### Step 2 — Upload sightmap (before live-view-new)

Upload the sightmap **before** opening a browser view. Skipping this causes snapshots to show generic a11y roles.

```bash
execute("cd /workspace/app && python3 /workspace/scripts/upload_sightmap.py \
  --url '<sightmapUploadUrl>' \
  --sightmap-dir ./.sightmap")
```

Replace `<sightmap_upload_url>` with the value from `live-tunnel`. See the `shared` skill for the full upload command and token conventions.

### Step 3 — Start the tunnel shim

Follow the shim invocation from the `tunnel` skill exactly (Step 2 of "The Flow"):

```bash
execute("python3 - <<'PY'
import os, sys
pid = os.fork()
if pid > 0:
    open('/tmp/tunnel.pid','w').write(str(pid))
    print('shim launched, pid', pid)
    sys.exit(0)
os.setsid()
os.dup2(os.open('/dev/null', os.O_RDONLY), 0)
os.dup2(os.open('/tmp/tunnel-ready.json', os.O_WRONLY|os.O_CREAT|os.O_TRUNC, 0o644), 1)
os.dup2(os.open('/tmp/tunnel.log',        os.O_WRONLY|os.O_CREAT|os.O_TRUNC, 0o644), 2)
os.chdir('/workspace/scripts')
os.execvp('node', ['node', '/workspace/scripts/tunnel-shim.mjs',
                   '<relayUrl>', 'http://localhost:8081'])
PY")
```

Then poll for readiness (see tunnel skill Step 3 — up to 20 s).

### Step 4 — Open the browser view

```
live-view-new({ connection_id: "<connectionId>", url: "http://localhost:8081" })
  → { trace_url, trace_id, view_id, capture_status }
```

**Print `trace_url` on its own line immediately:**

```
Viewer: {trace_url}
```

Check `capture_status`; if not `active`, stop and surface the error. See the `live` skill's "Capture Status" section.

Save `trace_url`, `trace_id`, and `view_id` — they travel through every remaining phase.

---

## Phase 4 — Capture BEFORE

Navigate to the exact page/state that the change will affect.

```
live-view-screenshot({ connection_id, view_id, upload: true })
  → { screenshot_url: before_screenshot_url }

comment-add({
  trace_id,
  intent: "ask",
  screenshot_url: before_screenshot_url,
  text: "BEFORE: <one-line description of current state>. About to make <planned change>."
})

doc-create({
  title: "<task-derived title>",
  content: "<verification seed — see docs skill for bug-fix/changeset templates>"
})
  → { doc_id, doc_url }

doc-attach({
  doc_id,
  section: "Before",
  render_as: "image",
  url: before_screenshot_url,
  label: "Before: <description>"
})
```

Save `doc_id` and `doc_url`. The `doc_id` travels through every remaining phase.

> **Multiple affected areas:** If the change touches more than one page or state, capture a BEFORE screenshot for each one before making any edits.

---

## Phase 5 — Implement

The file served by Phase 2 is `/workspace/web/index.html`. **Edit that file** — that's what the Subtext browser sees. The `/workspace/app/` source is reference material only; edits there have no visible effect because Phase 2 doesn't serve it.

After edits, run lint if cheap:

```bash
execute("python3 -c \"import xml.etree.ElementTree as ET; ET.fromstring(open('/workspace/web/index.html').read()); print('html parses ok')\"")
```

Attach the diff to the proof document:

```
doc-attach({
  doc_id,
  section: "Changes",
  render_as: "link",
  text: "<git diff output>",
  content_type: "text/plain",
  label: "<one-line description of what changed>"
})
```

**No heartbeat polling between edits in this PoC.** See PoC Limitations below. Proceed directly to Phase 6 when edits are complete.

---

## Phase 6 — Verify AFTER

Return to the browser. Refresh and navigate back to the same state from Phase 4.

```
live-view-navigate({ connection_id, view_id, url: "http://localhost:8081" })
live-view-snapshot({ connection_id, view_id })
live-view-screenshot({ connection_id, view_id, upload: true })
  → { screenshot_url: after_screenshot_url }

doc-attach({
  doc_id,
  section: "After",
  render_as: "image",
  url: after_screenshot_url,
  label: "After: <description>"
})
```

**Visually compare** BEFORE vs AFTER against the original intent or acceptance criteria.

Add a comment:

```
comment-add({
  trace_id,
  intent: "looks-good",           # or "bug" if something is wrong
  screenshot_url: after_screenshot_url,
  text: "AFTER: <describe what changed>. <Assessment against acceptance criteria>."
})
```

**If the After does not reflect the intended change**, loop back to Phase 5. Maximum **3 iterations** of Phases 5↔6. Beyond that, stop and surface the failure (see PoC Limitations).

---

## Phase 7 — Deliver

Take a final screenshot of the confirmed state, close the proof document, commit, and push.

```
live-view-screenshot({ connection_id, view_id, upload: true })
  → { screenshot_url: final_screenshot_url }

comment-add({
  trace_id,
  intent: "looks-good",
  screenshot_url: final_screenshot_url,
  text: "VERIFIED: <one-sentence summary of what was changed and confirmed>."
})

doc-attach({
  doc_id,
  section: "Evidence",
  render_as: "link",
  url: trace_url,
  label: "Session trace"
})

doc-read({ doc_id })
# Cold-reviewer check: would a reviewer understand what changed, what was tested, and why?
# Attach anything missing before closing.

doc-close({
  doc_id,
  status: "complete",
  summary: "<one-sentence outcome>"
})

live-disconnect({ connection_id })
```

Kill the tunnel shim:

```bash
execute("kill $(cat /tmp/tunnel.pid) 2>/dev/null || true")
```

**Do not commit/push** — `/workspace/web/index.html` is the placeholder PoC file, not a tracked repo file. A customer running this recipe against a real backend would swap in their `git add` + commit + push here.

Share `doc_url` and `trace_url` with the user.

---

## PoC limitations

- **No heartbeat polling** between code edits in Phase 5. Do not use this skill against tasks with multi-minute edit phases — user comments arriving during the edit window will be missed until Phase 6 begins.
- **Single-pass acceptance**: Phases 5↔6 loop up to 3 times. Beyond that, the agent should stop and surface the failure rather than thrashing.
- **Tunnel allowlist** is loopback-only by construction (`TunnelClient`'s DNS-rebinding guard). The recipe ships with a single `http://localhost:8081` entry; additional origins must each have an explicit numeric port and resolve as loopback.
