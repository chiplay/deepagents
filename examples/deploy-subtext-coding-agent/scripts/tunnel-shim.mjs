#!/usr/bin/env node
// Vendored CLI shim around @fullstory/subtext-tunnel's TunnelClient.
//
// Why this exists:
//   - deepagents deploy rejects stdio MCP servers in mcp.json
//     (libs/cli/deepagents_cli/deploy/config.py validator, http/sse only).
//   - The upstream package only ships an MCP stdio server (no CLI flags).
//   - TunnelClient enforces a loopback-only DNS-rebinding guard, so the
//     tunnel must run on the same host as the dev server (= the sandbox).
//
// Usage:
//   node tunnel-shim.mjs <relayUrl> <allowedOrigin> [<allowedOrigin>...]
//
// On success, prints a single JSON line {state,tunnelId,connectionId,traceId}
// on stdout when state="ready", then stays alive until SIGTERM/SIGINT.
// Exit codes: 0 normal shutdown; 2 bad usage; 3 resume token rejected
// (caller must obtain a fresh relayUrl via live-tunnel); 4 not ready within
// the 10s deadline.

import { TunnelClient } from '@fullstory/subtext-tunnel/build/src/client.js';

const [relayUrl, ...allowedOrigins] = process.argv.slice(2);
if (!relayUrl || allowedOrigins.length === 0) {
  console.error('usage: tunnel-shim.mjs <relayUrl> <allowedOrigin> [<allowedOrigin>...]');
  process.exit(2);
}

const log = (msg) => console.error(`[tunnel-shim] ${msg}`);
const client = new TunnelClient({ relayUrl, allowedOrigins, log });

client.once('need_live_tunnel', () => {
  log('resume token rejected — caller must call live-tunnel for a fresh relayUrl');
  process.exit(3);
});

client.connect();

const deadline = Date.now() + 10000;
while (client.state !== 'ready' && Date.now() < deadline) {
  await new Promise((r) => setTimeout(r, 100));
}
if (client.state !== 'ready') {
  log(`tunnel did not reach ready within 10s (state=${client.state})`);
  process.exit(4);
}

console.log(JSON.stringify({
  state: client.state,
  tunnelId: client.tunnelId ?? null,
  connectionId: client.connectionId ?? null,
  traceId: client.traceId ?? null,
}));

const shutdown = () => { client.disconnect(); process.exit(0); };
process.on('SIGTERM', shutdown);
process.on('SIGINT', shutdown);
