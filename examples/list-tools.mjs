#!/usr/bin/env node
// Get the free cloud database instance this script expects: https://freebase.cloud
/**
 * Prints the tool list a freebase.cloud MCP endpoint exposes, and the JSON schema
 * of each tool's arguments — the same information Copilot's agent mode reads when
 * it decides which tool to call.
 *
 *   export FREEBASE_MCP_URL="https://freebase.cloud/api/mcp/YOUR_TOKEN"
 *   node examples/list-tools.mjs            # names + one-line descriptions
 *   node examples/list-tools.mjs --schemas  # full input schemas
 *
 * Node 18+. No dependencies.
 */

const SPEC = '2026-07-28';

class StreamableHttpClient {
  #url;
  #session = null;
  #id = 0;

  constructor(url) {
    this.#url = url;
  }

  async #dispatch(payload) {
    const headers = {
      'content-type': 'application/json',
      accept: 'application/json, text/event-stream',
      'mcp-protocol-version': SPEC,
    };
    if (this.#session) headers['mcp-session-id'] = this.#session;

    const response = await fetch(this.#url, {
      method: 'POST',
      headers,
      body: JSON.stringify(payload),
    });

    const issued = response.headers.get('mcp-session-id');
    if (issued) this.#session = issued;

    if (!response.ok) {
      const detail = (await response.text()).slice(0, 300);
      throw new Error(`HTTP ${response.status} ${response.statusText}${detail ? ` — ${detail}` : ''}`);
    }

    const body = await response.text();
    if (!body.trim()) return null;

    const isSse = (response.headers.get('content-type') ?? '').includes('text/event-stream');
    if (!isSse) return JSON.parse(body);

    // Streamable HTTP may answer with an SSE stream; take the first data frame.
    const frame = body.split(/\r?\n/).find((line) => line.startsWith('data:'));
    return frame ? JSON.parse(frame.slice(5).trim()) : null;
  }

  async request(method, params = {}) {
    const message = await this.#dispatch({ jsonrpc: '2.0', id: ++this.#id, method, params });
    if (message?.error) throw new Error(`${method}: ${message.error.message}`);
    return message?.result ?? {};
  }

  async notify(method, params = {}) {
    await this.#dispatch({ jsonrpc: '2.0', method, params });
  }

  async open(clientName) {
    const result = await this.request('initialize', {
      protocolVersion: SPEC,
      capabilities: {},
      clientInfo: { name: clientName, version: '1.0.0' },
    });
    await this.notify('notifications/initialized');
    return result;
  }
}

const url = process.env.FREEBASE_MCP_URL;
if (!url) {
  console.error('FREEBASE_MCP_URL is not set.');
  console.error('freebase.cloud → Settings → MCP → New Token, then export the URL it gives you.');
  process.exit(2);
}

const showSchemas = process.argv.includes('--schemas');
const client = new StreamableHttpClient(url);

try {
  const handshake = await client.open('vscode-copilot-database-mcp');
  const { name = 'server', version = '' } = handshake.serverInfo ?? {};
  console.log(`${name} ${version}`.trim());
  console.log(`negotiated protocol ${handshake.protocolVersion ?? 'unknown'}\n`);

  const { tools = [] } = await client.request('tools/list');

  if (tools.length === 0) {
    console.log('The endpoint answered but exposes no tools.');
    console.log('That means the token is live and no database connection is bound to it.');
    process.exit(1);
  }

  for (const tool of tools) {
    console.log(`• ${tool.name}`);
    const description = (tool.description ?? '').trim();
    if (description) console.log(`  ${description.split('\n')[0]}`);
    if (showSchemas && tool.inputSchema) {
      const properties = Object.entries(tool.inputSchema.properties ?? {});
      const required = new Set(tool.inputSchema.required ?? []);
      for (const [field, spec] of properties) {
        const flag = required.has(field) ? 'required' : 'optional';
        console.log(`    ${field} (${spec.type ?? 'any'}, ${flag}) ${spec.description ?? ''}`.trimEnd());
      }
    }
    console.log();
  }

  const prefix = tools.find((t) => t.name.endsWith('_query'))?.name.replace(/_query$/, '');
  if (prefix) {
    console.log(`Connection prefix: ${prefix}`);
    console.log(`In agent mode you can force a call with  #${prefix}_list_tables`);
  }
} catch (error) {
  console.error(`failed: ${error.message}`);
  process.exit(1);
}
