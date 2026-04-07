#!/usr/bin/env python3
"""
Local mem0 MCP Server for Claude Code
Wraps the nero-mem0 REST API (localhost:8420) so all hive instances
share persistent semantic memory across sessions and channels.

Usage: configured via ~/.claude/settings.json mcpServers
"""

import asyncio
import json
import os
import sys
from datetime import datetime

import httpx
from mcp.server import Server
from mcp.server.stdio import stdio_server
from mcp.types import Tool, TextContent

BASE_URL = os.environ.get("MEM0_URL", "http://localhost:8420")

server = Server("mem0-local")


@server.list_tools()
async def list_tools() -> list[Tool]:
    return [
        Tool(
            name="memory_store",
            description="Save important information to shared long-term memory. Use for: key decisions, client facts, conversation outcomes, task results, preferences, anything that should persist across sessions. Include who/what/when context.",
            inputSchema={
                "type": "object",
                "properties": {
                    "content": {
                        "type": "string",
                        "description": "What to remember. Be specific: include names, dates, amounts, decisions, and context.",
                    },
                    "agent_id": {
                        "type": "string",
                        "description": "Which instance is storing this (e.g. 's-mva', 'k-general'). Helps with attribution.",
                    },
                },
                "required": ["content"],
            },
        ),
        Tool(
            name="memory_search",
            description="Search shared long-term memory for relevant context. Use BEFORE responding to any question about past conversations, decisions, client history, or business context. Returns semantically similar memories.",
            inputSchema={
                "type": "object",
                "properties": {
                    "query": {
                        "type": "string",
                        "description": "What to search for. Use natural language: 'what did Carlos say about GHL reporting' or 'DK Law deal status'",
                    },
                    "limit": {
                        "type": "integer",
                        "description": "Max results (default 5)",
                        "default": 5,
                    },
                },
                "required": ["query"],
            },
        ),
        Tool(
            name="memory_list",
            description="List all stored memories. Use sparingly — prefer memory_search for targeted recall.",
            inputSchema={
                "type": "object",
                "properties": {
                    "limit": {
                        "type": "integer",
                        "description": "Max results (default 20)",
                        "default": 20,
                    },
                },
            },
        ),
        Tool(
            name="memory_delete",
            description="Delete a specific memory by ID. Use when information is outdated or incorrect.",
            inputSchema={
                "type": "object",
                "properties": {
                    "memory_id": {
                        "type": "string",
                        "description": "The memory ID to delete",
                    },
                },
                "required": ["memory_id"],
            },
        ),
    ]


async def _req(method: str, path: str, **kwargs) -> dict:
    async with httpx.AsyncClient(timeout=15) as client:
        resp = await client.request(method, f"{BASE_URL}{path}", **kwargs)
        resp.raise_for_status()
        return resp.json()


@server.call_tool()
async def call_tool(name: str, arguments: dict) -> list[TextContent]:
    try:
        if name == "memory_store":
            content = arguments["content"]
            agent_id = arguments.get("agent_id", "unknown")
            timestamp = datetime.now().isoformat()
            # Prepend metadata to content for searchability
            tagged = f"[{agent_id} | {timestamp[:10]}] {content}"
            result = await _req("POST", "/memories", json={"content": tagged, "user_id": "hive"})
            return [TextContent(type="text", text=f"Stored memory: {json.dumps(result)}")]

        elif name == "memory_search":
            query = arguments["query"]
            limit = arguments.get("limit", 5)
            result = await _req("GET", "/memories/search", params={"query": query, "limit": limit})
            memories = result if isinstance(result, list) else result.get("results", result.get("memories", []))
            if not memories:
                return [TextContent(type="text", text="No matching memories found.")]
            formatted = []
            for m in memories[:limit]:
                mem = m.get("memory", m.get("content", str(m)))
                mid = m.get("id", "?")
                score = m.get("score", "")
                score_str = f" (score: {score:.2f})" if isinstance(score, (int, float)) else ""
                formatted.append(f"[{mid[:8]}]{score_str} {mem}")
            return [TextContent(type="text", text="\n\n".join(formatted))]

        elif name == "memory_list":
            limit = arguments.get("limit", 20)
            result = await _req("GET", "/memories", params={"limit": limit})
            memories = result if isinstance(result, list) else result.get("results", result.get("memories", {}).get("results", []))
            if not memories:
                return [TextContent(type="text", text="No memories stored.")]
            formatted = []
            for m in memories[:limit]:
                mem = m.get("memory", m.get("content", str(m)))
                mid = m.get("id", "?")
                formatted.append(f"[{mid[:8]}] {mem}")
            return [TextContent(type="text", text="\n".join(formatted))]

        elif name == "memory_delete":
            memory_id = arguments["memory_id"]
            await _req("DELETE", f"/memories/{memory_id}")
            return [TextContent(type="text", text=f"Deleted memory: {memory_id}")]

        else:
            return [TextContent(type="text", text=f"Unknown tool: {name}")]

    except Exception as e:
        return [TextContent(type="text", text=f"Error: {e}")]


async def main():
    async with stdio_server() as (read_stream, write_stream):
        await server.run(read_stream, write_stream, server.create_initialization_options())


if __name__ == "__main__":
    asyncio.run(main())
