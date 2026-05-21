---
name: live
description: Catalog of Subtext live browser MCP tools (live-connect, live-view-*, live-act-*, live-tunnel, live-signal) and the sightmap-upload ordering rule.
---

# Live Browser

API catalog for live browser tools (all prefixed `live-`) on the unified Subtext MCP server. These tools let you open browser connections, navigate views, interact with elements, and inspect console/network activity.

## Sightmap Ordering Rule

After `live-tunnel` returns the `relayUrl` (and before calling `live-view-new`), always run the sightmap upload so snapshots include semantic component names. From the sandbox working directory, run:

```bash
python scripts/upload_sightmap.py --url <sightmap_upload_url>
```

The `<sightmap_upload_url>` value is provided during session setup. See the `shared` skill for the full command and environment variable conventions. Skipping this step causes snapshots to show generic a11y roles instead of component names.

## Tool Catalog

### Connection

| Tool | When to use |
|------|-------------|
| `live-connect` | Open a browser connection to a non-localhost URL. Returns screenshot, component tree, `trace_url`, `trace_id`, `fs_session_url`, and `capture_status`. |
| `live-tunnel` | Allocate a browser connection for a localhost/local-dev URL. Returns `relayUrl` and `connectionId` — in this recipe, pair it with the `tunnel-shim.mjs` flow (see `tunnel` skill) before calling `live-view-new`. |
| `live-disconnect` | Close a browser connection and free server resources. Returns final `trace_url` and `trace_id`. |

### Views

| Tool | When to use |
|------|-------------|
| `live-view-new` | Open a new browser tab/view within an existing connection. Call this *after* sightmap upload. |
| `live-view-close` | Close a specific view when it is no longer needed. |
| `live-view-navigate` | Navigate the current view to a new URL. |
| `live-view-screenshot` | Capture a visual screenshot; pass `component_id` to clip to a specific element's bounding box. Use for visual evidence in proofs. |
| `live-view-snapshot` | Capture the component tree without a screenshot. Prefer this over `live-view-screenshot` when visual evidence is not needed — it's cheaper. |
| `live-view-inspect` | Get the component tree with full CSS selectors. Use only for sightmap authoring, not as a general snapshot replacement. |
| `live-view-list` | List all open views for the current connection. |
| `live-view-select` | Switch the active view to a different open tab. |
| `live-view-resize` | Resize the viewport dimensions. |

### Actions

| Tool | When to use |
|------|-------------|
| `live-act-click` | Click an element by its UID from a snapshot. |
| `live-act-fill` | Type text into an input field. |
| `live-act-drag` | Drag from one element UID to another. |
| `live-act-hover` | Hover over an element to trigger hover states or tooltips. |
| `live-act-keypress` | Press a key or key combination (e.g. Enter, Tab, Escape). |
| `live-act-dialog` | Accept or dismiss a browser-native dialog (alert, confirm, prompt). |
| `live-act-upload` | Supply a file to a file-input element. |
| `live-act-wait-for` | Wait for a selector, navigation event, or timeout before continuing. |

### Control

| Tool | When to use |
|------|-------------|
| `live-signal` | Poll the trace for operator state and new comment signals. Call between action loops; pass the previous `cursor` back as `since` on each subsequent call. |
| `live-emulate` | Set device emulation (viewport size, user agent, etc.) on the current connection. |
| `live-eval-script` | Execute JavaScript in the page context to read state or trigger actions not reachable via DOM tools. |

### Inspection

| Tool | When to use |
|------|-------------|
| `live-log-list` | List console messages captured during the session. |
| `live-log-get` | Get the full details of a specific console message by ID. |
| `live-net-list` | List network requests captured during the session. |
| `live-net-get` | Get the full details of a specific network request by ID. |

## `trace_url` Discipline

After every call to `live-connect` or `live-view-new`, immediately print the returned `trace_url` on its own line so the operator can open the live viewer:

```
Viewer: {trace_url}
```

Do not bury this URL inside a paragraph. It must appear alone on its own line immediately after the connection is established.

## Capture Status

Every view-touching tool (`live-connect`, `live-view-new`, `live-view-navigate`, `live-view-snapshot`, `live-view-screenshot`) returns a `capture_status` field. Check it after every such call:

- `active` — proceed normally.
- `blocked` — tell the user to check capture quota and verify the domain is allow-listed in Subtext data capture settings.
- `snippet_not_found` or `api_unavailable` — something went wrong during setup; the user should re-run onboarding.
- Any other status — something went wrong; try again.

This check matters especially in the tunnel-first flow, where `live-connect` is never called.

## Operator Gate

`live-signal` returns an `operator` field (`"agent"` or `"human"`). When `operator=human`, the user has taken browser control. All `live-act-*` input tools (click, fill, hover, keypress, drag, dialog, upload) are blocked and must not be retried. Read-only tools (`live-view-snapshot`, `live-view-screenshot`, `live-log-*`, `live-net-*`, `live-signal`) remain available. Resume normal work when `operator` flips back to `"agent"`.

## Tips

- Always `live-view-snapshot` before interacting — you need element UIDs to click/fill.
- `live-view-inspect` is for sightmap authoring only; use it once to discover selectors, write `.sightmap/` YAML, then switch back to `live-view-snapshot`.
- Component names from sightmap appear in snapshots via `[src: ...]` annotations.
- Close connections when done to free server resources.

## See Also

- `shared` — MCP conventions and sightmap upload command
- `tunnel` — Reverse tunnel setup for localhost access
