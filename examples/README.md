# Examples

## Config files

`../.vscode/mcp.json` at the root of this repository is the live one — open the repo in VS Code and
it will prompt you for a token instead of failing. It is the pattern described in the main README:
a `promptString` input, a placeholder in the URL, nothing secret on disk.

`mcp.two-environments.json` shows the same idea with two servers, each with its own prompted token.
Copy the parts you need into your workspace's `.vscode/mcp.json`:

```bash
cp examples/mcp.two-environments.json .vscode/mcp.json
```

Note that the server name in this file (`lending-dev`) and the tool prefix are independent. Tool
names come from the connection name you chose when creating the token on freebase.cloud; the key in
`servers` is only what VS Code labels the entry in its list. Keeping them the same saves confusion.

## list-tools.mjs

```bash
export FREEBASE_MCP_URL="https://freebase.cloud/api/mcp/YOUR_TOKEN"
node examples/list-tools.mjs
node examples/list-tools.mjs --schemas
```

Node 18 or newer, no `npm install`. Plain mode prints tool names and their first description line.
`--schemas` additionally prints each argument, its type, and whether it is required — useful when
you want to know exactly what shape `lending_query` expects before you write a prompt around it.

Because this runs outside the editor, it is the quickest way to answer "is my token broken or is my
`mcp.json` broken". If it prints four tools, the endpoint is healthy.

## tool_library.sql

A community tool library: members, items, loans, reservations.

```bash
mysql -h HOST -P 3306 -u USER -p toollib < examples/tool_library.sql
```

MySQL 8.0.36. The file drops its four tables before recreating them. Beyond the schema it runs four
queries — open loans with days overdue, mean hold duration per item joined against the waiting
queue, a per-member borrowing sequence built with `ROW_NUMBER()` and `LAG()`, and a `JSON_TABLE`
expansion of the per-item service log.

Two prompts worth trying in agent mode afterwards:

> Which items are out and overdue, and who has them?

> Annotate the loans table: is_open is a generated column, returned_at NULL means still out.

The second one uses `lending_annotate_table`, and it measurably improves every query that follows,
because the model stops having to infer what a nullable `returned_at` implies.
