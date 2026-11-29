"""Kali MCP bridge for ARTEX.

It serves the packaged mcp-kali-server tools minus the two that bypass ARTEX's
gates, and adds run_script for the red team to pass whole scripts while still
declaring the target the scope gate checks.

Dropped:
  execute_command  - any command, no declared target: the scope gate reads
                     nothing from it, so it would run out of scope unchecked.
  metasploit_run   - option values go unescaped into an msfconsole resource
                     script, so a newline in a value runs any msfconsole command.
"""
import os
import subprocess
import sys

sys.path.insert(0, "/usr/share/mcp-kali-server")
import client  # noqa: E402

REMOVED = ("execute_command", "metasploit_run")

mcp = client.setup_mcp_server(client.KaliToolsClient("http://127.0.0.1:5000", 300))
for name in REMOVED:
    mcp.remove_tool(name)


@mcp.tool(name="run_script")
def run_script(target: str, script: str, timeout: int = 900) -> dict:
    """Run a full shell script against a declared target on the Kali box.

    Use this instead of the single-tool wrappers when you need to chain tools,
    pipe output, loop, or use flags the wrappers do not expose. The script is
    bash, may span many lines, and may call any tool installed in the container.

    target: the in-scope host(s), space- or comma-separated. It is a separate
      argument so ARTEX's scope gate can check it before the script runs. The
      script reads it as $TARGET and $RHOSTS ($RHOST is the first host). A script
      that reaches a host not named here runs unchecked, the same as a raw shell.
    script: the bash script to run.
    timeout: seconds before the script is killed (default 900).
    """
    target = target.strip()
    if not target:
        return {"error": "target is required: name the in-scope host(s) so the "
                         "scope gate can check them before the script runs"}
    hosts = target.replace(",", " ").split()
    env = {**os.environ, "TARGET": target, "RHOSTS": " ".join(hosts), "RHOST": hosts[0]}
    try:
        p = subprocess.run(["bash", "-c", script], env=env, capture_output=True,
                           text=True, timeout=timeout)
    except subprocess.TimeoutExpired as e:
        return {"timed_out": True, "return_code": None,
                "stdout": e.stdout or "", "stderr": e.stderr or ""}
    return {"timed_out": False, "return_code": p.returncode, "success": p.returncode == 0,
            "stdout": p.stdout, "stderr": p.stderr}


if __name__ == "__main__":
    mcp.run()
