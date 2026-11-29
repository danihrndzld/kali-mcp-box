# kali-mcp-box

A Kali Linux box full of pentest tools, wrapped so an AI agent can call them over
[MCP](https://modelcontextprotocol.io). You run it as one Docker container. Any
MCP client (Claude, an agent framework, your own code) then gets a set of tools
like `nmap_scan`, `nikto_scan`, `sqlmap_scan`, and a `run_script` tool that runs
a whole shell script on the box.

It builds on [MCP-Kali-Server](https://github.com/Wh0am123/MCP-Kali-Server) (the
`mcp-kali-server` package in Kali) and removes the two tools that let an agent run
anything with no target in sight, so your scope and approval rules still mean
something.

---

## Why this exists

An MCP server that just exposes "run any command" is easy to build and hard to
control. The agent can reach any host, and your client can't tell what it's
about to touch before it runs.

This box fixes that in two ways:

1. **It drops the wide-open tools.** `execute_command` (run any command) and
   `metasploit_run` (which built an msfconsole script from unescaped input) are
   not served.
2. **It keeps a powerful escape hatch that still names its target.** `run_script`
   takes the target host(s) as a **separate argument** and the script as another.
   Your client can read that target and check it against scope *before* the
   script runs. The script itself is a normal bash script — any tool, any flags,
   as many lines as you want.

So the agent keeps its power, and you keep a place to say "no" first.

---

## Quick start

You need Docker.

```sh
git clone https://github.com/danihrndzld/kali-mcp-box.git
cd kali-mcp-box
docker build -t kali-mcp .
docker run -d --name kali-mcp --restart unless-stopped kali-mcp
```

That's it. The container is now running and waiting. Nothing is exposed on your
network: the tool API listens only inside the container, and MCP talks to it over
`docker exec`, not a port.

### Point an MCP client at it

The server speaks MCP over **stdio**. Configure your client with:

- **command:** `docker`
- **args:** `["exec", "-i", "kali-mcp", "kali-bridge"]`

As JSON (the shape many clients use):

```json
{
  "mcpServers": {
    "kali": {
      "command": "docker",
      "args": ["exec", "-i", "kali-mcp", "kali-bridge"]
    }
  }
}
```

Using it with ARTEX (registration, scope gate, and a ready-to-paste agent
prompt): see [docs/artex.md](docs/artex.md).

### Check it by hand

```sh
docker exec -i kali-mcp kali-bridge
```

Then paste a line of JSON-RPC (or just use your client). A quick health check:

```sh
docker exec kali-mcp curl -s localhost:5000/health
```

---

## The tools

| Tool | What it does |
|---|---|
| `run_script` | Run a full bash script against a declared target. **This is the main one.** |
| `nmap_scan` | Port/service scan. |
| `nikto_scan` | Web server scan. |
| `gobuster_scan` | Directory / DNS brute force. |
| `dirb_scan` | Directory brute force. |
| `sqlmap_scan` | SQL injection testing. |
| `hydra_attack` | Password brute force. |
| `john_crack` | Offline password cracking. |
| `enum4linux_scan` | SMB / Windows enumeration. |
| `wpscan_analyze` | WordPress scan (needs `wpscan` added, see below). |
| `server_health` | Reports which tools are installed. |

### `run_script` in detail

```
run_script(target, script, timeout=900)
```

- **target** — the host(s) in scope, separated by spaces or commas. It is a
  separate argument on purpose, so your MCP client can check it against your
  scope rules before anything runs. The script reads it as:
  - `$TARGET` — the raw string you passed
  - `$RHOSTS` — the same hosts, space-separated (good for `for h in $RHOSTS`)
  - `$RHOST` — the first host
- **script** — a bash script. Any tool in the box, any flags, many lines.
- **timeout** — seconds before the script is killed (default 900).

Example argument an agent might send:

```json
{
  "target": "scanme.example, 10.0.0.5",
  "script": "for h in $RHOSTS; do nmap -sV -Pn $h; done"
}
```

If `target` is empty, `run_script` refuses to run and tells the caller to name
the host first. One honest limit: the script body can still reach a host you did
not name in `target` — same as handing someone a raw shell. The declared
`target` is what your client gets to check up front.

---

## What's inside

- Base: `kalilinux/kali-rolling`, pinned by digest.
- Tools: nmap, nikto, gobuster, dirb, sqlmap, hydra, john, enum4linux, plus the
  `wordlists` package.
- `mcp-kali-server`: the tool API (loopback only) and the MCP bridge.
- `bridge.py`: the thin wrapper that drops the two risky tools and adds
  `run_script`. The image build fails if either risky tool ever comes back or if
  `run_script` goes missing.

### Adding tools

Edit the `apt-get install` line in the `Dockerfile` and rebuild. For example, to
enable `wpscan_analyze`, add `wpscan`. Metasploit is left out on purpose; if you
add it back, `metasploit_run` is still not served (use `run_script`).

---

## Security notes, in plain terms

- **No open ports.** The tool API binds to `127.0.0.1` inside the container. It
  has no authentication, which is fine *because nothing outside the container can
  reach it* — MCP comes in over `docker exec`.
- **Root in the container.** Scripts run as root inside the box. That's normal for
  a tools container; don't mount sensitive host paths into it.
- **It will scan and attack whatever you tell it to.** That's the point. Only use
  it against systems you are allowed to test. The `target`-first design is there
  so *your* client can enforce scope — this box does not know your rules.
- **Your client is the brake.** This image makes scope *checkable*; it does not
  check it. Pair it with an MCP client that reads the `target` and can block,
  ask, or log.

---

## Credits

- [MCP-Kali-Server](https://github.com/Wh0am123/MCP-Kali-Server) by Wh0am123 —
  the tool API and MCP bridge this image installs and wraps.
- [Kali Linux](https://www.kali.org/) — the tools and the base image.

## License

MIT, for the glue in this repo (`Dockerfile`, `bridge.py`, `entrypoint.sh`). The
tools it installs keep their own licenses.
