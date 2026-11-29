# Kali tool box served over MCP (mcp-kali-server, stdio bridge).
#
#   docker build -t kali-mcp .
#   docker run -d --name kali-mcp --restart unless-stopped kali-mcp
#
# Then point any MCP client at it: transport stdio, command docker,
# args ["exec","-i","kali-mcp","kali-bridge"].
FROM kalilinux/kali-rolling@sha256:84f3e2652478d27ec240743a5935be6948c409e099207f407517f7891ab56321
# metasploit-framework and wpscan are left out: the bridge drops metasploit_run,
# and wpscan_analyze answers "not found" until wpscan is added here.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      mcp-kali-server nmap nikto gobuster dirb sqlmap hydra john enum4linux wordlists ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY bridge.py /usr/local/lib/kali-bridge.py
COPY entrypoint.sh /usr/local/bin/kali-entrypoint
RUN printf '#!/bin/sh\nexec python3 /usr/local/lib/kali-bridge.py "$@"\n' > /usr/local/bin/kali-bridge \
    && chmod +x /usr/local/bin/kali-bridge /usr/local/bin/kali-entrypoint \
    && python3 -c "import runpy; m = runpy.run_path('/usr/local/lib/kali-bridge.py')['mcp']; names = {t.name for t in m._tool_manager.list_tools()}; assert not names & {'execute_command','metasploit_run'}, names; assert {'nmap_scan','run_script'} <= names, names; print(sorted(names))"
ENTRYPOINT ["/usr/local/bin/kali-entrypoint"]
