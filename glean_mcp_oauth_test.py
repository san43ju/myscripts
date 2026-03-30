#!/usr/bin/env python3
"""
Glean MCP Server - OAuth Test Script

Demonstrates two approaches for connecting to a Glean Remote MCP Server:
  1. OAuth 2.1 Authorization Code + PKCE (recommended, interactive)
  2. Bearer Token fallback (simpler, for testing/non-OAuth hosts)

Requirements:
  pip install mcp httpx

Environment variables (see below for details):
  GLEAN_SERVER_URL  - e.g. https://your-company-be.glean.com
  GLEAN_API_TOKEN   - (optional) bearer token for fallback auth
"""

import asyncio
import hashlib
import http.server
import json
import os
import secrets
import sys
import threading
import urllib.parse
import webbrowser
from dataclasses import dataclass, field

import httpx

# ---------------------------------------------------------------------------
# MCP SDK imports (pip install mcp>=1.9)
# ---------------------------------------------------------------------------
from mcp import ClientSession
from mcp.client.streamable_http import streamablehttp_client

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
GLEAN_SERVER_URL = os.environ.get("GLEAN_SERVER_URL", "")  # e.g. https://acme-be.glean.com
GLEAN_MCP_ENDPOINT = f"{GLEAN_SERVER_URL}/mcp/default"
GLEAN_API_TOKEN = os.environ.get("GLEAN_API_TOKEN", "")

# OAuth settings (discovered automatically via well-known, but can override)
OAUTH_REDIRECT_PORT = 8976
OAUTH_REDIRECT_URI = f"http://localhost:{OAUTH_REDIRECT_PORT}/callback"
OAUTH_SCOPES = ["MCP", "SEARCH", "CHAT", "AGENTS", "DOCUMENTS", "TOOLS", "ENTITIES"]


# ===================================================================
# Approach 1 - OAuth 2.1 Authorization Code Flow with PKCE
# ===================================================================

def generate_pkce() -> tuple[str, str]:
    """Generate PKCE code_verifier and code_challenge (S256)."""
    verifier = secrets.token_urlsafe(64)
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    challenge = (
        digest.hex()  # not used directly
    )
    # proper S256: base64url(sha256(verifier)) without padding
    import base64
    challenge = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
    return verifier, challenge


async def discover_oauth_metadata(server_url: str) -> dict:
    """
    Fetch the OAuth Authorization Server metadata from Glean's
    well-known endpoint.

    Glean serves this at:
        {server_url}/.well-known/oauth-authorization-server
    """
    metadata_url = f"{server_url}/.well-known/oauth-authorization-server"
    async with httpx.AsyncClient() as client:
        resp = await client.get(metadata_url)
        resp.raise_for_status()
        return resp.json()


async def register_dynamic_client(registration_endpoint: str) -> dict:
    """
    Register this script as a dynamic OAuth client (DCR) with Glean.

    Glean supports OAuth 2.0 Dynamic Client Registration (RFC 7591)
    for MCP hosts.
    """
    client_metadata = {
        "client_name": "Glean MCP Python Test Script",
        "redirect_uris": [OAUTH_REDIRECT_URI],
        "grant_types": ["authorization_code", "refresh_token"],
        "response_types": ["code"],
        "token_endpoint_auth_method": "none",  # public client (PKCE)
        "scope": " ".join(OAUTH_SCOPES),
    }
    async with httpx.AsyncClient() as client:
        resp = await client.post(registration_endpoint, json=client_metadata)
        resp.raise_for_status()
        return resp.json()


def wait_for_auth_code(timeout: int = 120) -> str:
    """
    Start a tiny HTTP server on localhost to capture the OAuth callback
    and extract the authorization code.
    """
    auth_code = None
    error_msg = None

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            nonlocal auth_code, error_msg
            qs = urllib.parse.urlparse(self.path).query
            params = urllib.parse.parse_qs(qs)
            if "code" in params:
                auth_code = params["code"][0]
                self.send_response(200)
                self.end_headers()
                self.wfile.write(b"<h1>Auth successful! You can close this tab.</h1>")
            else:
                error_msg = params.get("error", ["unknown"])[0]
                self.send_response(400)
                self.end_headers()
                self.wfile.write(f"<h1>Error: {error_msg}</h1>".encode())

        def log_message(self, *args):
            pass  # silence logs

    server = http.server.HTTPServer(("127.0.0.1", OAUTH_REDIRECT_PORT), Handler)
    server.timeout = timeout
    server.handle_request()
    server.server_close()

    if error_msg:
        raise RuntimeError(f"OAuth error: {error_msg}")
    if not auth_code:
        raise RuntimeError("Timed out waiting for authorization code")
    return auth_code


async def exchange_code_for_token(
    token_endpoint: str,
    code: str,
    client_id: str,
    code_verifier: str,
) -> dict:
    """Exchange the authorization code for an access token."""
    payload = {
        "grant_type": "authorization_code",
        "code": code,
        "redirect_uri": OAUTH_REDIRECT_URI,
        "client_id": client_id,
        "code_verifier": code_verifier,
    }
    async with httpx.AsyncClient() as client:
        resp = await client.post(token_endpoint, data=payload)
        resp.raise_for_status()
        return resp.json()


async def oauth_flow() -> str:
    """
    Run the full OAuth 2.1 Authorization Code + PKCE flow against Glean
    and return an access_token.
    """
    print("[1/5] Discovering OAuth metadata...")
    metadata = await discover_oauth_metadata(GLEAN_SERVER_URL)
    authorization_endpoint = metadata["authorization_endpoint"]
    token_endpoint = metadata["token_endpoint"]
    registration_endpoint = metadata.get("registration_endpoint")

    print(f"  Authorization endpoint: {authorization_endpoint}")
    print(f"  Token endpoint:         {token_endpoint}")

    # Dynamic Client Registration (if endpoint available)
    if registration_endpoint:
        print("[2/5] Registering dynamic client (DCR)...")
        client_info = await register_dynamic_client(registration_endpoint)
        client_id = client_info["client_id"]
        print(f"  Registered client_id: {client_id}")
    else:
        # Fall back to a static client_id (must be pre-registered by admin)
        client_id = os.environ.get("GLEAN_OAUTH_CLIENT_ID", "")
        if not client_id:
            raise RuntimeError(
                "No DCR endpoint and GLEAN_OAUTH_CLIENT_ID not set. "
                "Ask your Glean admin to create a static OAuth client."
            )
        print(f"[2/5] Using static client_id: {client_id}")

    # PKCE
    print("[3/5] Generating PKCE challenge...")
    code_verifier, code_challenge = generate_pkce()

    # Build authorization URL and open browser
    auth_params = urllib.parse.urlencode({
        "response_type": "code",
        "client_id": client_id,
        "redirect_uri": OAUTH_REDIRECT_URI,
        "scope": " ".join(OAUTH_SCOPES),
        "code_challenge": code_challenge,
        "code_challenge_method": "S256",
        "state": secrets.token_urlsafe(16),
    })
    auth_url = f"{authorization_endpoint}?{auth_params}"
    print("[4/5] Opening browser for login...")
    print(f"  If it doesn't open, visit:\n  {auth_url}\n")
    webbrowser.open(auth_url)

    # Wait for callback
    print("  Waiting for authorization callback...")
    auth_code = await asyncio.to_thread(wait_for_auth_code)

    # Exchange code for token
    print("[5/5] Exchanging code for access token...")
    token_resp = await exchange_code_for_token(
        token_endpoint, auth_code, client_id, code_verifier
    )
    access_token = token_resp["access_token"]
    print(f"  Token obtained (expires_in={token_resp.get('expires_in', '?')}s)")
    return access_token


# ===================================================================
# Approach 2 - Bearer Token (simpler fallback)
# ===================================================================

async def get_bearer_token() -> str:
    """Return the GLEAN_API_TOKEN env var, or run OAuth flow."""
    if GLEAN_API_TOKEN:
        print("Using bearer token from GLEAN_API_TOKEN env var")
        return GLEAN_API_TOKEN
    print("No GLEAN_API_TOKEN set — starting OAuth flow...\n")
    return await oauth_flow()


# ===================================================================
# MCP Client - connect and test
# ===================================================================

async def test_glean_mcp(access_token: str):
    """
    Connect to the Glean Remote MCP server via Streamable HTTP
    and exercise available tools.
    """
    headers = {
        "Authorization": f"Bearer {access_token}",
    }

    print(f"\nConnecting to Glean MCP at {GLEAN_MCP_ENDPOINT} ...")

    async with streamablehttp_client(
        url=GLEAN_MCP_ENDPOINT,
        headers=headers,
    ) as (read_stream, write_stream, _):
        async with ClientSession(read_stream, write_stream) as session:
            await session.initialize()
            print("Session initialized!\n")

            # List available tools
            tools_result = await session.list_tools()
            tools = tools_result.tools
            print(f"Available tools ({len(tools)}):")
            for t in tools:
                print(f"  - {t.name}: {t.description[:80] if t.description else ''}")

            # Example: call the search tool if available
            search_tools = [t for t in tools if "search" in t.name.lower()]
            if search_tools:
                tool_name = search_tools[0].name
                print(f"\nTesting '{tool_name}' tool...")
                result = await session.call_tool(
                    tool_name, {"query": "company policies"}
                )
                print(f"Result preview: {str(result)[:500]}")
            else:
                print("\nNo search tool found. Available tool names:")
                for t in tools:
                    print(f"  {t.name}")

            # Example: call the chat tool if available
            chat_tools = [t for t in tools if "chat" in t.name.lower()]
            if chat_tools:
                tool_name = chat_tools[0].name
                print(f"\nTesting '{tool_name}' tool...")
                result = await session.call_tool(
                    tool_name, {"message": "What is Glean?"}
                )
                print(f"Result preview: {str(result)[:500]}")

    print("\nDone!")


# ===================================================================
# Main
# ===================================================================

async def main():
    if not GLEAN_SERVER_URL:
        print("ERROR: Set GLEAN_SERVER_URL environment variable")
        print("  Example: export GLEAN_SERVER_URL=https://your-company-be.glean.com")
        sys.exit(1)

    access_token = await get_bearer_token()
    await test_glean_mcp(access_token)


if __name__ == "__main__":
    asyncio.run(main())
