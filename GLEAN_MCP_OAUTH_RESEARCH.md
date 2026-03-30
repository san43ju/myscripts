# Glean MCP Server - OAuth Research

## Overview

Glean provides a **Remote MCP Server** that gives AI assistants (Claude, Cursor, VS Code, etc.) secure, real-time access to enterprise knowledge via the Model Context Protocol. Authentication uses **OAuth 2.1 Authorization Code + PKCE** (recommended) or **Bearer Tokens** (fallback).

---

## Requirements

### 1. Glean Admin Prerequisites

| Requirement | Where to configure |
|---|---|
| MCP Server enabled | Admin Console > Platform > Glean MCP server |
| OAuth Authorization Server enabled | Admin Console > Users & permissions > Third-party access (OAuth) |
| SSO IdP configured (Google, Entra ID, Okta, etc.) | Already set up for your org |

### 2. Python Dependencies

```bash
pip install mcp httpx
```

- `mcp` >= 1.9 (the official MCP Python SDK with OAuth + Streamable HTTP support)
- `httpx` (async HTTP client)

### 3. Environment Variables

| Variable | Required | Description |
|---|---|---|
| `GLEAN_SERVER_URL` | **Yes** | Your Glean backend URL, e.g. `https://acme-be.glean.com` |
| `GLEAN_API_TOKEN` | No | User-scoped API token (fallback if OAuth not used) |
| `GLEAN_OAUTH_CLIENT_ID` | No | Static OAuth client ID (only if DCR not available) |

### 4. Network / Firewall

- Outbound HTTPS to `*.glean.com`
- Localhost port `8976` available (for OAuth redirect callback)
- Browser access (for SSO login during OAuth flow)

---

## How It Works

### OAuth 2.1 Flow (Recommended)

```
┌──────────┐     ┌──────────────┐     ┌───────────┐     ┌──────────┐
│  Script   │────>│ Glean OAuth  │────>│  Your SSO │────>│  Browser │
│ (MCP Host)│<────│   Server     │<────│    IdP    │<────│  (User)  │
└──────────┘     └──────────────┘     └───────────┘     └──────────┘
      │
      │  Bearer token
      ▼
┌──────────────────┐
│ Glean Remote MCP │
│ /mcp/default     │
└──────────────────┘
```

**Steps:**

1. **Discover** OAuth metadata at `{GLEAN_SERVER_URL}/.well-known/oauth-authorization-server`
2. **Register** as dynamic client via DCR endpoint (or use static `client_id`)
3. **Generate** PKCE `code_verifier` + `code_challenge` (S256)
4. **Open browser** to authorization endpoint → user logs in via SSO
5. **Capture** authorization code on `localhost:8976/callback`
6. **Exchange** code + verifier for access token at token endpoint
7. **Connect** to MCP endpoint with `Authorization: Bearer <token>`

### Bearer Token Fallback (Simpler)

For testing or hosts that don't support OAuth:
1. Get a user-scoped API token from your Glean admin (scopes: MCP, SEARCH, CHAT, AGENTS, DOCUMENTS, TOOLS, ENTITIES)
2. Set `GLEAN_API_TOKEN=<token>`
3. Connect to MCP endpoint with `Authorization: Bearer <token>`

---

## Key Endpoints

| Endpoint | URL |
|---|---|
| MCP Server | `https://<instance>-be.glean.com/mcp/default` |
| OAuth Metadata | `https://<instance>-be.glean.com/.well-known/oauth-authorization-server` |
| Protected Resource Metadata | `https://<instance>-be.glean.com/.well-known/oauth-protected-resource/mcp` |

---

## OAuth Scopes

| Scope | Purpose |
|---|---|
| `MCP` | MCP server access |
| `SEARCH` | Enterprise search |
| `CHAT` | Chat/assistant |
| `AGENTS` | Agent execution |
| `DOCUMENTS` | Document access |
| `TOOLS` | Tool invocation |
| `ENTITIES` | Entity lookups |

---

## Quick Start with the CLI Configurator

If you just want to connect a supported client (Claude Desktop, Cursor, VS Code, etc.), use Glean's official CLI:

```bash
# Remote MCP with OAuth (recommended)
npx -y @gleanwork/configure-mcp-server remote \
  --url https://your-instance-be.glean.com/mcp/default \
  --client claude-code

# Remote MCP with bearer token
npx -y @gleanwork/configure-mcp-server remote \
  --url https://your-instance-be.glean.com/mcp/default \
  --client claude-code \
  --token YOUR_API_TOKEN

# Local MCP server (older approach)
npx -y @gleanwork/configure-mcp-server local \
  --client cursor \
  --token YOUR_API_TOKEN \
  --server-url https://your-company-be.glean.com
```

---

## Sample Python Script

See `glean_mcp_oauth_test.py` in this directory. It demonstrates:
- OAuth metadata discovery
- Dynamic Client Registration (DCR)
- PKCE code challenge generation
- Browser-based SSO login with localhost callback
- Token exchange
- Connecting to Glean MCP via Streamable HTTP
- Listing and calling MCP tools (search, chat)

### Usage

```bash
# With OAuth (interactive - opens browser)
export GLEAN_SERVER_URL=https://acme-be.glean.com
python glean_mcp_oauth_test.py

# With bearer token (non-interactive)
export GLEAN_SERVER_URL=https://acme-be.glean.com
export GLEAN_API_TOKEN=your-token-here
python glean_mcp_oauth_test.py
```

---

## Important Notes

- **Glean does NOT replace your SSO** — it acts only as the OAuth authorization server; user authentication goes through your existing IdP
- **Permissions are enforced** — Glean's Knowledge Graph enforces user-level access control on all MCP responses
- **Redirect URIs must match exactly** and the PKCE verifier must match the original challenge
- **Token secret shown only once** when creating Glean-issued tokens — save it securely
- **Token scopes are immutable** — plan carefully when creating API tokens

---

## Sources

- [Glean MCP Developer Guide](https://developers.glean.com/guides/mcp)
- [Glean OAuth Authorization Server](https://docs.glean.com/administration/oauth/authorization-server)
- [Setting Up Glean MCP Server](https://docs.glean.com/administration/platform/mcp/enable-mcp-servers)
- [About Glean MCP Server](https://docs.glean.com/administration/platform/mcp/about)
- [Glean API Authentication](https://developers.glean.com/api-info/client/authentication/overview)
- [OAuth Authentication](https://developers.glean.com/api-info/client/authentication/oauth)
- [Glean MCP Configurator CLI](https://github.com/gleanwork/configure-mcp-server)
- [MCP Python SDK](https://github.com/modelcontextprotocol/python-sdk)
