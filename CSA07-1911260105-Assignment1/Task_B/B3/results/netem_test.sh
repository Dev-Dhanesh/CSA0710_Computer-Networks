#!/usr/bin/env bash
# B3.3: isolated delay/loss test using two network namespaces.
# Nothing on the real network is touched.  Run: sudo bash netem_test.sh (WSL2)
# Needs: iproute2 (ip, tc), iperf3, ethtool
set -euo pipefail
OUT=results_b33
mkdir -p "$OUT"

cleanup() { ip netns del cli 2>/dev/null || true; ip netns del srv 2>/dev/null || true; }
trap cleanup EXIT
cleanup

ip netns add cli
ip netns add srv
ip link add vcli netns cli type veth peer name vsrv netns srv
ip -n cli addr add 10.99.0.1/24 dev vcli
ip -n srv addr add 10.99.0.2/24 dev vsrv
ip -n cli link set vcli up
ip -n srv link set vsrv up
# Turn off offloads so netem acts on normal-sized packets
ip netns exec cli ethtool -K vcli tso off gso off gro off >/dev/null
ip netns exec srv ethtool -K vsrv tso off gso off gro off >/dev/null

ip netns exec srv iperf3 -s -D
sleep 1

echo "delay_ms,loss_pct,rtt_avg_ms,ping_loss_pct,tcp_mbps" > "$OUT/summary.csv"
for d in 20 80 150; do
  for l in 0 1 3; do
    # Delay and loss applied ONE WAY, on the client's outgoing side
    ip netns exec cli tc qdisc replace dev vcli root netem delay ${d}ms loss ${l}% limit 100000
    log="$OUT/d${d}_l${l}.txt"
    {
      echo "### delay=${d}ms loss=${l}%"
      ip netns exec cli tc qdisc show dev vcli
      ip netns exec cli ping -c 100 -i 0.2 10.99.0.2 || true
      ip netns exec cli iperf3 -c 10.99.0.2 -t 20 -f m || true
    } | tee "$log"
    rtt=$(awk -F'/' '/^rtt|^round-trip/ {print $5}' "$log")
    ploss=$(grep -o '[0-9.]*% packet loss' "$log" | cut -d'%' -f1)
    tput=$(awk '/receiver/ {print $(NF-2)}' "$log")
    echo "$d,$l,$rtt,$ploss,$tput" >> "$OUT/summary.csv"
  done
done
echo; cat "$OUT/summary.csv"
