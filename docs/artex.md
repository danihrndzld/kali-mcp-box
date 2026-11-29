# Using kali-mcp-box with ARTEX

[ARTEX](https://github.com/Autumn-27/ARTEX) is an MCP client, so it talks to this
box the same way any client does. This page shows how to register it and how to
tell the ARTEX agent to use it well.

## 1. Run the box

```sh
docker build -t kali-mcp .
docker run -d --name kali-mcp --restart unless-stopped kali-mcp
```

ARTEX must be able to run `docker`. If ARTEX itself runs in a container, that
container needs access to the Docker socket, or run the box on the same host and
reach it another way.

## 2. Register it in ARTEX

**In the UI:** System Settings → MCP → add a server:

- **Name:** `kali`
- **Transport:** `stdio`
- **Command:** `docker` (use the full path if ARTEX can't find it on PATH, e.g.
  `/usr/bin/docker` or `/opt/homebrew/bin/docker`)
- **Args:** `["exec", "-i", "kali-mcp", "kali-bridge"]`
- **Timeout:** `600` (scans take a while)

ARTEX discovers the tools and caches them. You should see it log
`[mcp] kali discovered 11 tools and cached them`. They show up to the agent as
`mcp__kali__run_script`, `mcp__kali__nmap_scan`, and so on.

**By SQL** (if you prefer, adjust the docker path):

```sql
INSERT INTO mcp_servers (name, transport, command, args, timeout_seconds, enabled)
VALUES ('kali', 'stdio', '/usr/bin/docker',
        '["exec","-i","kali-mcp","kali-bridge"]', 600, true);
```

If you change the box's tools later, clear the cache so ARTEX re-discovers:

```sql
DELETE FROM mcp_tools_cache WHERE server_id = (SELECT id FROM mcp_servers WHERE name='kali');
```

then restart ARTEX (it re-discovers servers that have no cached tools on startup),
or use the refresh button on the MCP page.

## 3. Does ARTEX need extra wiring to "talk to" the MCP?

No. ARTEX already dispatches every MCP tool through its own `ExecuteExtraTool`
path, which runs through the same scope gate and approval rules as its built-in
tools. Once the server is registered, the agent calls `mcp__kali__*` natively.
You don't write any glue.

Two things are worth knowing:

- **The scope gate reads the `target` field.** ARTEX extracts the host from
  fields named `target` / `host` / `url` (and a few more) on MCP tools, so a
  `run_script` or `nmap_scan` call with a host in `target` is checked against the
  task's scope before it runs. This is why `run_script` takes the target
  separately — a raw command string would slip past the gate unseen.
- **Risk score is generic.** By default ARTEX scores MCP tools "medium". If you
  want password attacks or whole scripts to pause for a human, add an intercept
  rule (next section).

## 4. (Optional) Make some tools ask first

In ARTEX, intercept rules on MCP tools match against the **tool input**, because
the agent-facing name (`ExecuteExtraTool`) wraps the real one. To make every
`run_script` call wait for operator approval:

- **Match target:** `tool_input`
- **Match type:** `regex`
- **Pattern:** `mcp__kali__run_script`
- **Action:** `ask`

Swap the pattern for `mcp__kali__hydra_attack` to gate brute-force only, or
`mcp__kali__` to gate the whole server.

## 5. A prompt for the ARTEX agent

Paste this as a task hint (the `add_hint` / steer field), or keep it as a skill so
it applies to every task. It tells the agent what the tools are and how to use
`run_script` correctly.

```
You have a Kali tool box available over MCP as the tools mcp__kali__*.

Main tool: mcp__kali__run_script(target, script, timeout).
- Put the in-scope host(s) in `target`, space- or comma-separated. This is how
  the scope gate checks you, so always fill it in with the real target. A call
  with an empty target is refused.
- Write the work as a bash `script`. Inside it, refer to the target as $TARGET
  (raw), $RHOSTS (space-separated, loop with `for h in $RHOSTS`), or $RHOST (the
  first host). Use any Kali tool and any flags; chain them with pipes and loops.
- Example: target "10.0.0.5", script
  "nmap -sV -Pn -oN - $RHOST; nikto -h http://$RHOST".
- Do not try to reach hosts that are not in `target`; that is out of scope.

Single-purpose helpers also exist when you don't need a full script:
mcp__kali__nmap_scan, nikto_scan, gobuster_scan, dirb_scan, sqlmap_scan,
hydra_attack, john_crack, enum4linux_scan, wpscan_analyze. Each takes a `target`
or `url` plus its own options. Use mcp__kali__server_health to see which tools
are installed.

There is no "run any command" tool on purpose. Use run_script and always declare
the target.
```

For a durable version, save that text as an ARTEX skill (the `create_skill` tool,
or drop a file under the `skills/` directory) so you don't paste it per task.
