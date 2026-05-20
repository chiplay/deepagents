---
name: docs
description: Subtext proof-document tools (doc-create, doc-attach, doc-close, doc-read). Includes Before/After/Evidence section conventions.
---

# Docs

Tool catalog and conventions for agent-produced proof documents. All tools are available on the subtext MCP server.

## MCP Tools

| Tool | When to use |
|------|-------------|
| `doc-create` | Open a new proof document with a title and optional seed markdown |
| `doc-update` | Edit the document: replace text, append content, or update metadata |
| `doc-attach` | Attach evidence (screenshot, log, diff, replay) into a named section |
| `doc-close` | Finalize the document, write a permanent snapshot, get a stable URL |
| `doc-read` | Read the current or a past version of a document |
| `doc-diff` | Diff two document versions |
| `doc-list` | List open or closed documents, filtered by tag, ref, trace_id, or status |

## Lifecycle

```
doc-create → [doc-update / doc-attach]* → doc-close
```

- `doc-create` writes the title, auto-managed metadata, and optional seed markdown. Without `content`, creates a document with a single empty `## Evidence` section.
- `doc-update` and `doc-attach` fill evidence during work.
- `doc-close` writes an immutable snapshot (`v1.md`, `v2.md`, …) and marks the doc `complete`, `partial`, or `abandoned`.
- Open docs auto-close as `abandoned` after 24h of inactivity.
- A closed doc can be reopened via `doc-update`; the next `doc-close` bumps to `v{N+1}`.

## Section Conventions

Proof documents use these standard sections:

- **Before** — Evidence of the problem or starting state (screenshots, session replays, errors)
- **Changes** — Files modified, diffs, approach taken
- **After** — Evidence the fix or feature works (screenshots, test output)
- **Test Results** — Repro check, regression checks, test run output
- **Evidence** — General-purpose catch-all (auto-populated by `doc-attach`)
- **Session Replays** — Viewer URLs

Seed structure on `doc-create` using the `content` parameter. Example for a bug fix:

```markdown
## Context
<!-- What broke and what the expected behavior was -->

## Root Cause
<!-- Why it broke -->

## Before
<!-- Evidence of the bug: screenshots, console errors -->

## Changes
<!-- Files modified, approach taken -->

## After
<!-- Evidence the fix works -->

## Test Results
<!-- Repro and regression checks -->
```

## Attaching Evidence

`doc-attach` has four source modes — provide exactly one:

| Mode | Use when | Notes |
|------|----------|-------|
| `base64_data` + `content_type` | Binary content (images, PDF) generated in-session | Use for screenshots |
| `text` + `content_type` | Plain-text content (logs, JSON, markdown) | Prefer over base64 for text |
| `artifact_id` | Referencing a file from a prior `artifact-upload` | Add `artifact_ext` if needed |
| `url` | External URL (session replay, viewer link, Loom) | Stored as-is |

Key params:

- **`section`** — Markdown heading to insert under. Defaults to `Evidence`. Creates the section if absent.
- **`render_as`** — `"image"` inlines as `![label](url)`; `"link"` inserts `- [label](url)`. Use `"image"` for screenshots; `"link"` for diffs, logs, replays.

GCS-backed attachments (`base64_data`, `text`, `artifact_id`) are stored as `gs://` URIs and signed at render time — closed documents stay readable indefinitely.

## Rules

1. **Create at entry, not end.** A doc started after the work captures nothing useful.
2. **Seed structure up front.** Pass `content` on `doc-create`; editing shape after-the-fact is slower.
3. **Pass `doc_id` to subagents.** Evidence from subagents belongs in the same document.
4. **Fill sections progressively.** Don't batch all `doc-update` calls at the end.
5. **Prefer `text` over `base64_data`** for textual evidence — avoids ~33% token inflation.
6. **Close with a useful summary.** The summary appears in `doc-list` and the permanent snapshot.
7. **Share the `doc_url`.** Give it to the user when closing so they have the permanent link.
8. **Re-read before closing.** Call `doc-read` and ask whether a cold reviewer would understand what changed, what was tested, and why.

## Gotchas

- Forgetting to `doc-create` at entry — no document to attach evidence to
- Seeding without `content` then painting structure via `doc-update` — slower than seeding up front
- Using `base64_data` for text — use `text` instead to avoid ~33% inflation
- Not sharing the `doc_url` — the user cannot find the proof document without it
