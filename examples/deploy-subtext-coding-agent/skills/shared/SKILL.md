---
name: shared
description: Subtext MCP conventions, security rules, and sightmap upload ordering. Read before any live-* / doc-* / comment-* work.
---

# Shared

Foundation for all subtext skills. Read this when any workflow or recipe lists it in PREREQUISITE.

## MCP Servers

All tools are served from the **subtext** MCP server. A **subtext-eu1** variant exists for EU1 data center sessions (`app.eu1.fullstory.com`). The agent framework resolves tool prefixes automatically based on the configured MCP servers — you do not need to hardcode prefixes.

## Sightmap Upload

Three tools return a sightmap upload URL:

| Tool | Field | Format |
|------|-------|--------|
| `review-open` | `sightmap_upload_url:` | text line in response |
| `live-connect` | `sightmap_upload_url:` | text line in response |
| `live-tunnel` | `sightmapUploadUrl` | JSON field in response |

If the project has `.sightmap/` definitions, upload them via the side-band script after getting the URL and **before** proceeding (before `review-view`/`review-diff` for review flows; before `live-view-new` for the tunnel-first flow):

Run `scripts/upload_sightmap.py --url <sightmap_upload_url> --sightmap-dir ./.sightmap` inside the sandbox *before* `live-view-new`. The script lives in this recipe at `deploy-subtext-coding-agent/scripts/upload_sightmap.py` and was vendored from the Subtext plugin's shared skill.

The upload uses a single-use token embedded in the URL — no additional auth is needed. Do NOT pass the `sightmap` parameter directly to `review-open`/`live-connect`.

## Tool Name Prefixes

Tools within the subtext server are grouped by prefix:

| Prefix | Tools |
|--------|-------|
| `review-` | Session replay: `review-open`, `review-view`, `review-diff`, `review-close` |
| `live-` | Browser automation: `live-connect`, `live-disconnect`, `live-view-*`, `live-act-*`, `live-log-*`, `live-net-*`, `live-tunnel`, `live-emulate`, `live-eval-script` |
| `comment-` | Comments: `comment-add`, `comment-list`, `comment-reply`, `comment-resolve` |
| `doc-` | Proof documents: `doc-create`, `doc-update`, `doc-attach`, `doc-close`, `doc-read`, `doc-diff`, `doc-list` |

The **subtext-tunnel** MCP server (for the reverse tunnel client) is a separate stdio server with its own tool namespace.

## Output Discipline

After calling `live-view-new`, print the `trace_url` on its own line immediately — before any further actions or commentary. Example:

```
trace_url: https://app.fullstory.com/...
```

This ensures the trace link is always surfaced for review, even if subsequent steps fail.

## Discovering MCP Tool Parameters

Each MCP tool is self-describing. If you're unsure about parameters, the tool's schema is available at call time. Don't memorize parameter lists — consult the atomic skill (`session`, `live`, or `comments`) for which tools exist, then let the schema guide parameter usage.

## Security Rules

- Never expose API tokens, session tokens, or credentials in output
- Never log API keys or bearer tokens, even in debug output
- Scrub PII (emails, names, user IDs visible in screenshots) before including screenshots in shared artifacts
- Confirm with the user before any write operation that modifies production data
- Session URLs may contain sensitive user data — don't log or repeat them unnecessarily
