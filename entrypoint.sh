#!/bin/sh
# The tools API listens on the container's loopback only: it has no auth.
# ARTEX reaches the tools through `docker exec -i <container> kali-bridge` (stdio).
exec kali-server-mcp --ip 127.0.0.1 --port 5000
