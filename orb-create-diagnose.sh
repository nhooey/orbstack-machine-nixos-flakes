#!/usr/bin/env bash
#
# diagnose-orbstack-create-dhcp.sh
#
# Usage examples:
#   ./diagnose-orbstack-create-dhcp.sh alpine test-alpine
#   ./diagnose-orbstack-create-dhcp.sh nixos:unstable my-nixos --arch arm64
#   ./diagnose-orbstack-create-dhcp.sh ubuntu:24.04 ubuntu-test --arch amd64
#
# What it does:
#   1. Runs `orb create <image> <name> [flags...]` in background (since it blocks on failure)
#   2. Polls until the machine is ready (by attempting a simple command inside it)
#   3. Starts the machine if needed
#   4. Copies and runs a diagnostic script inside the guest to check DHCP/IPv4
#   5. Shows output to help diagnose why IPv4 lease fails
#

set -euo pipefail

if [[ $# -lt 2 ]]; then
    echo "Usage: $0 <image> <machine-name> [--arch arm64|amd64] [other-create-flags...]"
    echo ""
    echo "Examples:"
    echo "  $0 alpine test-alpine"
    echo "  $0 nixos:unstable my-nixos --arch arm64"
    echo "  $0 ubuntu:24.04 ubuntu-test --arch amd64"
    exit 1
fi

IMAGE="$1"
MACHINE="$2"
shift 2  # remaining args are flags for orb create (e.g. --arch arm64)

echo "──────────────────────────────────────────────────────────────"
echo "  Creating OrbStack machine and diagnosing IPv4 DHCP issue    "
echo "  Image:       $IMAGE                                         "
echo "  Machine:     $MACHINE                                       "
echo "  Extra flags: $*                                             "
echo "──────────────────────────────────────────────────────────────"

# Step 1: Start orb create in background (since it blocks until timeout/fail)
echo ""
echo "Starting: orb create \"$IMAGE\" \"$MACHINE\" $* &"
orb create "$IMAGE" "$MACHINE" "$@" &
CREATE_PID=$!

# Step 2: Poll for machine readiness (try simple command until succeeds; up to 120s)
echo ""
echo "Polling for machine '$MACHINE' readiness (up to 120s)..."
TIMEOUT=40
INTERVAL=1
ELAPSED=0

while [[ $ELAPSED -lt $TIMEOUT ]]; do
    if orb run --machine "$MACHINE" --user root 'true' >/dev/null 2>&1; then
        echo; echo;
        echo "==> Machine '$MACHINE' is ready (command executed successfully)."
        echo "Waiting a few seconds before killing create process..."
        sleep 3
        kill -9 $CREATE_PID 2>/dev/null || true
        echo "Killed 'orb create' process."
        break
    fi
    echo " -- Waiting for '$MACHINE' to be ready... ($ELAPSED s elapsed)"
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

echo; echo "----- 1"

if [[ $ELAPSED -ge $TIMEOUT ]]; then
    echo; echo;
    echo "Timeout: Machine '$MACHINE' not ready after ${TIMEOUT}s (orb run failed), killing create process..."
    kill $CREATE_PID 2>/dev/null || true
    wait $CREATE_PID || true
    echo "Check GUI/logs for partial machine state."
    exit 1
fi

echo; echo "----- 2"

# ------------------------------------------------------------------------------
# Diagnostic script (runs inside guest)
# ------------------------------------------------------------------------------
DIAG_SCRIPT=$(cat <<'END_DIAG_SCRIPT'
#!/bin/sh
set -x

echo "=== Guest environment ==="
uname -a
cat /etc/os-release 2>/dev/null || cat /etc/alpine-release 2>/dev/null || echo "No release file"

echo "=== Current network ==="
ip -4 -6 addr show
ip -4 -6 route show

echo "=== /etc/resolv.conf ==="
cat /etc/resolv.conf

echo "=== DHCP client processes ==="
ps aux | grep -E 'udhcpc|dhclient|systemd-networkd|dhcpcd' || echo "None visible"

echo "=== Force DHCP renew attempt ==="
if command -v udhcpc >/dev/null; then
    echo "→ udhcpc (Alpine)"
    killall udhcpc 2>/dev/null || true
    udhcpc -i eth0 -fnq -t 5 -T 1 || echo "udhcpc failed (no lease?)"
elif command -v dhclient >/dev/null; then
    echo "→ dhclient"
    dhclient -r eth0 || true
    dhclient eth0 || echo "dhclient failed"
else
    echo "No standard DHCP client found"
fi

sleep 5

echo "=== Network AFTER renew ==="
ip -4 addr show eth0 || echo "eth0 not found"
ip -4 route show

echo "=== Test connectivity ==="
ping -c 3 -W 5 198.19.248.1  2>/dev/null || echo "Gateway ping failed"
ping -c 3 -W 5 8.8.8.8       2>/dev/null || echo "External IPv4 ping failed"
curl -4 -s -m 8 https://1.1.1.1 >/dev/null && echo "curl -4 succeeded" || echo "curl -4 failed"

echo "=== dmesg network hints ==="
dmesg | grep -i 'eth\|virtio\|dhcp' || echo "No relevant dmesg lines"

echo "=== Done ==="
END_DIAG_SCRIPT
)

echo; echo "----- 3"

# Step 2: Copy & run diagnostic inside guest
echo ""
echo "Copying diagnostic script to guest..."
echo "$DIAG_SCRIPT" | orb run -m "$MACHINE" -u root sh -c "cat > /tmp/diagnose-dhcp.sh && chmod +x /tmp/diagnose-dhcp.sh"

echo ""
echo "Running diagnostic inside guest (as root)..."
orb run -m "$MACHINE" -u root "/tmp/diagnose-dhcp.sh"

echo ""
echo "Diagnostic complete."
echo ""
echo "Key things to check in output:"
echo "  • Did an IPv4 address (198.19.x.x) appear after renew?"
echo "  • Did udhcpc/dhclient get a lease or timeout?"
echo "  • Can gateway (198.19.248.1 or similar) be pinged?"
echo "  • Does curl -4 work?"
echo ""
echo "If no IPv4 → OrbStack host-side DHCP responder is not replying."
echo "Next: Try 'orb reset', reinstall, or file GitHub issue with this output."

# Wait for create process to finish (may have timed out, but machine is partial-ready)
echo ""
echo "Waiting for background 'orb create' to exit (may have timed out)..."
wait $CREATE_PID || {
    echo "orb create exited with error (expected on timeout)."
}

echo; echo "Completed"
