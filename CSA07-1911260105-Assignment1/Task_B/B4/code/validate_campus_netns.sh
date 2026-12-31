#!/usr/bin/env bash
# CSA0710 Assignment 1 - Task B4.2 Real Kernel Validation Lab (WSL2 Linux)
# Builds the multi-VLAN campus topology using isolated Linux network namespaces,
# 802.1Q router subinterfaces, Linux bridges with VLAN filtering, and IEEE 802.1D STP.
# NOTE: This is a REAL Linux kernel networking lab (not Cisco Packet Tracer).
# Nothing on the host/real network is touched. Run as root: sudo bash validate_campus_netns.sh
set -euo pipefail

OUT="${1:-../results}"
mkdir -p "$OUT"

NS_LIST=(campus-r1 core-sw eng-sw lab-sw server adm-pc lab-pc1 lab-pc2 lib-pc dlc-pc hos-pc)

cleanup() {
  for ns in "${NS_LIST[@]}"; do
    ip netns del "$ns" 2>/dev/null || true
  done
}
trap cleanup EXIT
cleanup

modprobe 8021q 2>/dev/null || true
modprobe bridge 2>/dev/null || true

# 1. Create namespaces
for ns in "${NS_LIST[@]}"; do
  ip netns add "$ns"
  ip -n "$ns" link set lo up
done

# Helper: connect two namespaces via veth pair
link_ns() {
  local ns1="$1" if1="$2" ns2="$3" if2="$4"
  ip link add "$if1" netns "$ns1" type veth peer name "$if2" netns "$ns2"
  ip -n "$ns1" link set "$if1" up
  ip -n "$ns2" link set "$if2" up
}

# 2. Create switches (Linux bridges)
# core-sw: VLAN-aware bridge, STP enabled, priority 4096 (root bridge)
ip -n core-sw link add br-core type bridge vlan_filtering 1 stp_state 1 priority 4096 forward_delay 1500 max_age 2000 hello_time 200
ip -n core-sw link set br-core up

# eng-sw: STP enabled, default priority 32768 (blocks redundant link to core-sw)
ip -n eng-sw link add br-eng type bridge stp_state 1 priority 32768 forward_delay 1500 max_age 2000 hello_time 200
ip -n eng-sw link set br-eng up

# lab-sw: Layer-2 access switch for lab hosts
ip -n lab-sw link add br-lab type bridge stp_state 0
ip -n lab-sw link set br-lab up

# 3. Wire topology
link_ns core-sw c-r1   campus-r1 r1-tr
link_ns core-sw c-srv  server    eth0
link_ns core-sw c-adm  adm-pc    eth0
link_ns core-sw c-lib  lib-pc    eth0
link_ns core-sw c-dlc  dlc-pc    eth0
link_ns core-sw c-hos  hos-pc    eth0
link_ns core-sw c-eng1 eng-sw    e-c1   # primary Engineering link
link_ns core-sw c-eng2 eng-sw    e-c2   # backup Engineering link
link_ns eng-sw  e-lab  lab-sw    l-eng
link_ns lab-sw  l-pc1  lab-pc1   eth0
link_ns lab-sw  l-pc2  lab-pc2   eth0

# Attach switch ports to bridges
for p in c-r1 c-srv c-adm c-lib c-dlc c-hos c-eng1 c-eng2; do
  ip -n core-sw link set "$p" master br-core
done
# Set deterministic path costs on eng-sw so e-c1 (cost 4) is preferred over e-c2 (cost 19)
for p in e-c1 e-c2 e-lab; do
  ip -n eng-sw link set "$p" master br-eng
done
ip -n eng-sw link set e-c1 type bridge_slave cost 4
ip -n eng-sw link set e-c2 type bridge_slave cost 19
for p in l-eng l-pc1 l-pc2; do
  ip -n lab-sw link set "$p" master br-lab
done

# 4. Configure 802.1Q VLANs on core-sw (matching A4.1)
# Remove default VLAN 1 from trunk/access ports and assign proper PVIDs/tags
bridge -n core-sw vlan del dev c-r1 vid 1 2>/dev/null || true
for v in 10 20 30 40 50 99; do
  bridge -n core-sw vlan add dev c-r1 vid "$v" tagged
done

set_access_vlan() {
  local port="$1" vid="$2"
  bridge -n core-sw vlan del dev "$port" vid 1 2>/dev/null || true
  bridge -n core-sw vlan add dev "$port" vid "$vid" pvid untagged
}
set_access_vlan c-adm  10
set_access_vlan c-eng1 20
set_access_vlan c-eng2 20
set_access_vlan c-lib  30
set_access_vlan c-dlc  40
set_access_vlan c-hos  50
set_access_vlan c-srv  99

# 5. Configure campus-r1 802.1Q subinterfaces + IPv4 forwarding
ip netns exec campus-r1 sysctl -w net.ipv4.ip_forward=1 >/dev/null
for v in 10 20 30 40 50 99; do
  ip -n campus-r1 link add link r1-tr name "r1-tr.$v" type vlan id "$v"
  ip -n campus-r1 addr add "192.168.$v.1/24" dev "r1-tr.$v"
  ip -n campus-r1 link set "r1-tr.$v" up
done

# 6. Configure end hosts (exact A4.1 static /24 addressing)
cfg_host() {
  local ns="$1" ip_cidr="$2" gw="$3"
  ip -n "$ns" addr add "$ip_cidr" dev eth0
  ip -n "$ns" route add default via "$gw"
}
cfg_host server  192.168.99.10/24 192.168.99.1
cfg_host adm-pc  192.168.10.11/24 192.168.10.1
cfg_host lab-pc1 192.168.20.11/24 192.168.20.1
cfg_host lab-pc2 192.168.20.12/24 192.168.20.1
cfg_host lib-pc  192.168.30.11/24 192.168.30.1
cfg_host dlc-pc  192.168.40.11/24 192.168.40.1
cfg_host hos-pc  192.168.50.11/24 192.168.50.1

echo "Waiting for initial IEEE 802.1D STP convergence (~34s)..."
for i in $(seq 1 40); do
  s1=$(ip netns exec eng-sw cat /sys/class/net/e-c1/brport/state 2>/dev/null || echo 0)
  s2=$(ip netns exec eng-sw cat /sys/class/net/e-c2/brport/state 2>/dev/null || echo 0)
  # state: 0=disabled, 1=listening, 2=learning, 3=forwarding, 4=blocking
  if [[ "$s1" == "3" && "$s2" == "4" ]]; then
    echo "STP converged after ${i}s: e-c1=forwarding(3), e-c2=blocking(4)"
    break
  fi
  sleep 1
done

# Helper to convert numeric STP state
stp_name() {
  case "$1" in
    0) echo "disabled(0)" ;;
    1) echo "listening(1)" ;;
    2) echo "learning(2)" ;;
    3) echo "forwarding(3)" ;;
    4) echo "blocking(4)" ;;
    *) echo "unknown($1)" ;;
  esac
}

# --- LOG 1: Addressing, VLANs, Routing, STP ---
{
  echo "=== CSA0710 B4.2 WSL2 Real Kernel Validation: Addressing, VLANs & STP ==="
  date -Iseconds
  echo "--- Kernel ---"
  uname -sr
  echo
  echo "--- campus-r1 802.1Q Subinterfaces ---"
  ip -n campus-r1 -br addr
  echo
  echo "--- campus-r1 Routing Table ---"
  ip -n campus-r1 route
  echo
  echo "--- core-sw VLAN Table (bridge vlan show) ---"
  bridge -n core-sw vlan show
  echo
  echo "--- Initial STP Port States ---"
  echo "eng-sw e-c1 (primary, cost 4): $(stp_name "$(ip netns exec eng-sw cat /sys/class/net/e-c1/brport/state)")"
  echo "eng-sw e-c2 (backup, cost 19): $(stp_name "$(ip netns exec eng-sw cat /sys/class/net/e-c2/brport/state)")"
  echo "core-sw c-eng1: $(stp_name "$(ip netns exec core-sw cat /sys/class/net/c-eng1/brport/state)")"
  echo "core-sw c-eng2: $(stp_name "$(ip netns exec core-sw cat /sys/class/net/c-eng2/brport/state)")"
  echo
  echo "--- Host Addresses & Default Routes ---"
  for h in server adm-pc lab-pc1 lab-pc2 lib-pc dlc-pc hos-pc; do
    echo "[$h] $(ip -n "$h" -br addr show eth0) | $(ip -n "$h" route show default)"
  done
} > "$OUT/01_addressing_and_vlan.txt"

# --- LOG 2: Real ICMP Connectivity & ARP Tables ---
CSV="$OUT/validation_summary.csv"
echo "test_id,category,command_or_action,sent,received,loss_pct,rtt_avg_ms,notes" > "$CSV"

run_ping() {
  local tid="$1" cat="$2" ns="$3" dst="$4" count="$5" desc="$6"
  echo ">>> [$tid] ip netns exec $ns ping -c $count -W 1 $dst ($desc)"
  local out
  out=$(ip netns exec "$ns" ping -c "$count" -W 1 "$dst" 2>&1 || true)
  echo "$out"
  echo
  local sent recv loss avg
  sent=$(echo "$out" | awk '/packets transmitted/ {print $1}')
  recv=$(echo "$out" | awk '/packets transmitted/ {print $4}')
  loss=$(echo "$out" | grep -oE '[0-9.]+% packet loss' | cut -d'%' -f1 || echo "100")
  avg=$(echo "$out" | awk -F'/' '/^rtt|^round-trip/ {print $5}')
  echo "$tid,$cat,$ns -> $dst,${sent:-$count},${recv:-0},${loss:-100},${avg:-NA},$desc" >> "$CSV"
}

{
  echo "=== CSA0710 B4.2 WSL2 Real Kernel Validation: Connectivity & ARP ==="
  date -Iseconds
  echo
  run_ping "CONN-1" "connectivity" hos-pc  192.168.99.10 5 "Inter-VLAN 50->99 (hostel to server)"
  run_ping "CONN-2" "connectivity" adm-pc  192.168.99.10 5 "Inter-VLAN 10->99 (admin to server)"
  run_ping "CONN-3" "connectivity" lib-pc  192.168.99.10 5 "Inter-VLAN 30->99 (library to server)"
  run_ping "CONN-4" "connectivity" dlc-pc  192.168.99.10 5 "Inter-VLAN 40->99 (DLC to server)"
  run_ping "ADDR-1" "addressing"   lab-pc1 192.168.20.1  5 "Lab PC1 to VLAN 20 default gateway"
  run_ping "CONN-5" "connectivity" lab-pc1 192.168.20.12 5 "Intra-VLAN 20 (lab-pc1 to lab-pc2)"
  run_ping "CONN-6" "connectivity" lab-pc1 192.168.99.10 5 "Inter-VLAN 20->99 (lab-pc1 to server)"

  echo "--- Real ARP Neighbour Tables (ip neigh show) ---"
  echo "[lab-pc1]"; ip -n lab-pc1 neigh show
  echo "[hos-pc]"; ip -n hos-pc neigh show
  echo "[campus-r1]"; ip -n campus-r1 neigh show
} > "$OUT/02_connectivity_and_arp.txt"

# --- LOG 3: Fault Isolation (host cable down, lab switch down) ---
{
  echo "=== CSA0710 B4.2 WSL2 Real Kernel Validation: Fault Isolation ==="
  date -Iseconds
  echo
  echo "--- Fault A: Disconnect LAB-PC1 cable (ip -n lab-sw link set l-pc1 down) ---"
  ip -n lab-sw link set l-pc1 down
  sleep 1
  run_ping "FLT-1a" "fault_isolation" lab-pc1 192.168.99.10 3 "LAB-PC1 cable down (expect fail)"
  run_ping "FLT-1b" "fault_isolation" lab-pc2 192.168.99.10 3 "LAB-PC2 unaffected (expect pass)"
  run_ping "FLT-1c" "fault_isolation" hos-pc  192.168.99.10 3 "HOS-PC unaffected (expect pass)"
  ip -n lab-sw link set l-pc1 up
  sleep 1

  echo "--- Fault B: Power off LAB-SW (ip -n lab-sw link set br-lab down) ---"
  ip -n lab-sw link set br-lab down
  sleep 1
  run_ping "FLT-2a" "fault_isolation" lab-pc1 192.168.99.10 3 "LAB-SW down - LAB-PC1 (expect fail)"
  run_ping "FLT-2b" "fault_isolation" lab-pc2 192.168.99.10 3 "LAB-SW down - LAB-PC2 (expect fail)"
  run_ping "FLT-2c" "fault_isolation" hos-pc  192.168.99.10 3 "LAB-SW down - HOS-PC (expect pass)"
  ip -n lab-sw link set br-lab up
  sleep 2
} > "$OUT/03_fault_isolation.txt"

# --- LOG 4: Real IEEE 802.1D STP Primary Engineering Link Failover ---
{
  echo "=== CSA0710 B4.2 WSL2 Real Kernel Validation: STP Link Failover ==="
  date -Iseconds
  echo "Before shutdown:"
  echo "  eng-sw e-c1: $(stp_name "$(ip netns exec eng-sw cat /sys/class/net/e-c1/brport/state)")"
  echo "  eng-sw e-c2: $(stp_name "$(ip netns exec eng-sw cat /sys/class/net/e-c2/brport/state)")"
  echo

  # Run 80 pings at 1-second interval while shutting down primary link at t=5s
  PING_TMP="$(mktemp)"
  ip netns exec lab-pc1 ping -D -c 80 -i 1 -W 1 192.168.99.10 > "$PING_TMP" 2>&1 &
  PING_PID=$!

  sleep 5
  DOWN_TS="$(date +%s.%3N)"
  echo "Shutting down primary Engineering link (core-sw c-eng1) at epoch $DOWN_TS"
  ip -n core-sw link set c-eng1 down

  # Sample STP state on backup port e-c2 until forwarding
  RECOV_TS=""
  for s in $(seq 1 60); do
    sleep 1
    st2=$(ip netns exec eng-sw cat /sys/class/net/e-c2/brport/state 2>/dev/null || echo 0)
    now=$(date +%s.%3N)
    echo "  +${s}s: eng-sw e-c2 = $(stp_name "$st2")"
    if [[ "$st2" == "3" && -z "$RECOV_TS" ]]; then
      RECOV_TS="$now"
      break
    fi
  done

  wait "$PING_PID" || true
  echo
  echo "--- Continuous Ping Output (lab-pc1 -> server 192.168.99.10) ---"
  cat "$PING_TMP"
  echo
  sent=$(awk '/packets transmitted/ {print $1}' "$PING_TMP")
  recv=$(awk '/packets transmitted/ {print $4}' "$PING_TMP")
  loss=$(grep -oE '[0-9.]+% packet loss' "$PING_TMP" | cut -d'%' -f1 || echo "100")
  avg=$(awk -F'/' '/^rtt|^round-trip/ {print $5}' "$PING_TMP")
  lost_cnt=$((sent - recv))
  if [[ -n "$RECOV_TS" ]]; then
    stp_dur=$(awk -v a="$DOWN_TS" -v b="$RECOV_TS" 'BEGIN {printf "%.2f", b - a}')
  else
    stp_dur="NA"
  fi
  echo "Summary: lost=$lost_cnt of $sent packets ($loss% loss); STP e-c2 forwarding time = ${stp_dur}s"
  echo "STP-1,failover,lab-pc1 -> 192.168.99.10 (c-eng1 down),${sent:-80},${recv:-0},${loss:-100},${avg:-NA},IEEE 802.1D failover; lost=${lost_cnt}; e-c2 forwarding=${stp_dur}s" >> "$CSV"
  rm -f "$PING_TMP"
} > "$OUT/04_stp_failover.txt"

echo "Done! Results saved in $OUT"
cat "$CSV"
