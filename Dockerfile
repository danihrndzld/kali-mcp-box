# Kali tool box served over MCP (stdio bridge, no HTTP service).
#
#   docker build -t kali-mcp .
#   docker run -d --name kali-mcp --restart unless-stopped kali-mcp
#
# Then point any MCP client at it: transport stdio, command docker,
# args ["exec","-i","kali-mcp","kali-bridge"]. The container just stays alive;
# each connection runs the bridge, which runs the tools directly.
FROM kalilinux/kali-rolling@sha256:84f3e2652478d27ec240743a5935be6948c409e099207f407517f7891ab56321
# python3-mcp gives FastMCP; the rest are the tools the bridge drives. wpscan and
# metasploit are left out (bigger); add wpscan here to enable wpscan_analyze.
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      python3-mcp nmap nikto gobuster dirb sqlmap hydra john enum4linux wordlists ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY bridge.py /usr/local/lib/kali-bridge.py
RUN printf '#!/bin/sh\nexec python3 /usr/local/lib/kali-bridge.py "$@"\n' > /usr/local/bin/kali-bridge \
    && chmod +x /usr/local/bin/kali-bridge \
    && python3 -c "import runpy; m = runpy.run_path('/usr/local/lib/kali-bridge.py')['mcp']; names = {t.name for t in m._tool_manager.list_tools()}; assert not names & {'execute_command','metasploit_run'}, names; assert {'nmap_scan','run_script'} <= names, names; print(sorted(names))"
# No service runs in the image; the container only needs to stay alive so that
# `docker exec ... kali-bridge` can start a bridge per connection.
ENTRYPOINT ["sleep", "infinity"]
