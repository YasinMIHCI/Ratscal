#!/bin/bash
# scripts/dev/test_two_peers.sh
GODOT="${GODOT_BIN:-godot}"

# Lance l'hôte
timeout 30 "$GODOT" --headless --path . -- --host "$@" > /tmp/host.log 2>&1 &
sleep 1.5

# Lance le client
timeout 30 "$GODOT" --headless --path . -- "$@" > /tmp/client.log 2>&1 &
wait

echo "=== ERRORS ==="
grep -iE "SCRIPT ERROR|Parse Error" /tmp/host.log /tmp/client.log || true

echo "=== HOST LOG ==="
cat /tmp/host.log