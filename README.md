# kali-mcp-box

A Kali Linux box full of pentest tools, wrapped so an AI agent can call them over
[MCP](https://modelcontextprotocol.io). You run it as one Docker container. Any
MCP client (Claude, an agent framework, your own code) then gets a set of tools
like `nmap_scan`, `nikto_scan`, `sqlmap_scan`, and a `run_script` tool that runs
a whole shell script on the box.

It takes the tool set from [MCP-Kali-Server](https://github.com/Wh0am123/MCP-Kali-Server)
and reimplements it without that project's HTTP tool API and without the two tools
that let an agent run anything with no target in sight — so there's no local
service to call back into, and your scope and approval rules still mean something.

---

## Why this exists

An MCP server that just exposes "run any command" is easy to build and hard to
control. The agent can reach any host, and your client can't tell what it's
about to touch before it runs.

This box fixes that in two ways:

1. **There's no "run any command" tool and no local tool API.** `execute_command`
   and `metasploit_run` (which built an msfconsole script from unescaped input)
   are gone, and tools run their binaries directly — nothing listens on a port
   inside the container for a script to call back into.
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
network — there's no service at all. The container just stays alive, and each MCP
connection runs the bridge over `docker exec`.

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

That starts a bridge speaking JSON-RPC on stdin/stdout (what your client drives).
To just see the tools are wired, call the `server_health` tool from your client,
or confirm the binaries are present:

```sh
docker exec kali-mcp sh -c 'for t in nmap nikto sqlmap hydra; do command -v $t; done'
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

The `target` / `url` of each tool is validated (a single host, CIDR or URL; never
a flag), so it can't be turned into an option like `-oN`. The `additional_args`
field is left free so you can pass real flags — which means, like `run_script`, it
can name hosts or files beyond the declared target. The declared `target` / `url`
is what a scope-aware client checks; `additional_args` is not.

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
- `python3-mcp`: the MCP library (FastMCP) the bridge is built on.
- `bridge.py`: a self-contained MCP server. Each tool runs its binary directly
  with an argv list (no shell), so there's no HTTP tool API. The image build fails
  if `execute_command`/`metasploit_run` ever appear or if `run_script` goes
  missing.

### Adding tools

Edit the `apt-get install` line in the `Dockerfile` and rebuild. For example, to
enable `wpscan_analyze`, add `wpscan`. Metasploit is left out on purpose; if you
add it back, `metasploit_run` is still not served (use `run_script`).

---

## Security notes, in plain terms

- **No service, no open ports.** Tools run as direct subprocesses of the bridge;
  nothing listens on a port. There's no local API for a `run_script` body to call
  back into, so dropping `execute_command` actually sticks.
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
  the tool set this image's bridge is modeled on.
- [Kali Linux](https://www.kali.org/) — the tools and the base image.

## License

MIT, for the glue in this repo (`Dockerfile`, `bridge.py`). The
tools it installs keep their own licenses.
