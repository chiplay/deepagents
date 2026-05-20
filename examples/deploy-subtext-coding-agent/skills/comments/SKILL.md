---
name: comments
description: Subtext comment tools (comment-add, comment-list, comment-reply, comment-resolve). Includes the intent enum for proof-flow comments.
---

# Comments

Tool catalog and conventions for comment-based agent-user collaboration. All tools are available on the subtext MCP server.

## MCP Tools

| Tool | When to use |
|------|-------------|
| `comment-list` | Read all comments/annotations on a trace, with thread structure |
| `comment-add` | Leave a comment on a trace, optionally tied to a page and timestamp |
| `comment-reply` | Reply to an existing comment by ID |
| `comment-resolve` | Mark a comment thread as resolved |

All comment tools are **stateless** — they identify the parent trace by `trace_id` (preferred) or `session_id` (legacy `deviceId:sessionId` format).

- `trace_id` — 12-char base62 id from `live-connect` or `review-open`. Stable, works for traces with no underlying FS session. Preferred.
- `session_id` — legacy form, still accepted; server promotes it to a `trace_id` internally.
- `comment-resolve` only needs `comment_id`; parent is looked up server-side.

## Intents

Classify every comment with an `intent`:

| Intent | Use when |
|--------|----------|
| `bug` | Something is broken |
| `tweak` | Minor improvement needed |
| `ask` | Question for user or another agent |
| `looks-good` | Confirming an area passes review |

## Screenshots

Comment tools do not auto-capture screenshots. To attach a screenshot, pass a `screenshot_url` to `comment-add`. Capture first via `live-view-screenshot` or `review-view`, then pass the returned URL verbatim — the signed query string (`?Expires=…&GoogleAccessId=…&Signature=…`) is the credential; stripping it returns 403.

When the comment is about a specific element, capture a focused clip using `component_id` (and a small `expand_pct` for context) — a focused clip is more useful than a full viewport.

## Comment Text

Comment text renders as Markdown. Use standard formatting: bold, lists, code spans, links. Keep formatting proportional — a one-line observation doesn't need a bulleted list.

## Rules

1. **List before acting.** Every time you receive a session or page URL, call `comment-list` first. Never assume you know what feedback exists.
2. **Reply before resolving.** The reply is the audit trail. A silent resolve is invisible history.
3. **Agents resolve their own observations freely** after visual verification confirms the fix.
4. **User comments: reply with status, let users resolve** — unless they explicitly say "resolve it" or you have screenshot proof the specific issue is gone.
5. **Agent-to-agent handoffs:** Read prior agent's comments via `comment-list`, reply to acknowledge before starting your own work, don't resolve another agent's comments without verifying.

## Review Handoff Loop

1. Agent does work → runs visual verification
2. Agent calls `comment-add` with observations (`bug`, `tweak`, `looks-good`)
3. Agent shares the trace URL with the user
4. User reviews → reads agent comments → leaves own comments/replies
5. User shares URL back to agent
6. Agent calls `comment-list` to read ALL feedback
7. Agent addresses each issue → `comment-reply` with status
8. Agent calls `comment-resolve` ONLY on verified fixes
9. Repeat from step 4 until user is satisfied

## Gotchas

- Forgetting to `comment-list` on entry — you'll duplicate work or miss user feedback
- Resolving user comments without replying — no audit trail, user doesn't know what happened
- Resolving without visual verification — "I fixed it" without a screenshot is a claim, not evidence
- Adding comments without navigating to the relevant page first — comments attach to what's currently visible
