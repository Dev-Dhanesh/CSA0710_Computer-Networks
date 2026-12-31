# Task B4 – Design Validation (`validation.md`)

**Student:** Dhanesh P A | **Register Number:** 1911260105 | **Course:** CSA0710  
**Validation Date:** 31 December 2026

Task B4.2 was validated with **real Linux kernel networking** in an isolated WSL2 `Ubuntu 26.04.1 LTS` (`Linux 6.18.33.2-microsoft-standard-WSL2`) network-namespace lab, plus cross-checked against Task B2's Python graph-reachability script (`topology_sim.py`).

> **Important:** **Cisco Packet Tracer was NOT used.** All B4.2 pings, ARP tables, 802.1Q VLAN tags, bridge forwarding, and IEEE 802.1D STP failover timings below were genuinely executed by the Linux kernel inside isolated network namespaces (`Task_B/B4/code/validate_campus_netns.sh`). Nothing on the physical host network was modified.

## Saved Artifacts in `Task_B/B4/`

- **Script:** `code/validate_campus_netns.sh`
- **VLAN / IP / Routing / STP snapshot:** `results/01_addressing_and_vlan.txt`
- **Inter-VLAN & intra-VLAN ICMP pings + ARP tables:** `results/02_connectivity_and_arp.txt`
- **Fault isolation (`lab-pc1` cable down, `lab-sw` down):** `results/03_fault_isolation.txt`
- **IEEE 802.1D STP primary-link failover (`80` pings):** `results/04_stp_failover.txt`
- **Machine-readable summary:** `results/validation_summary.csv`

---

## 1. End-to-End Connectivity (Real Kernel 802.1Q Inter-VLAN Routing & ICMP)

- **Method:** Built `campus-r1` (`net.ipv4.ip_forward=1`, 802.1Q subinterfaces `r1-tr.10/20/30/40/50/99`), VLAN-filtering bridge `br-core` on `core-sw`, `eng-sw`, `lab-sw`, and 7 end-host namespaces (`server`, `adm-pc`, `lab-pc1`, `lab-pc2`, `lib-pc`, `dlc-pc`, `hos-pc`). Executed real `ip netns exec <host> ping -c 5 -W 1 <dst>` and inspected `ip neigh show`.
- **Expected result:** Replies received across all VLANs via `campus-r1` (`ttl=63` for routed traffic, `ttl=64` for local subnet).
- **Observed result (`results/02_connectivity_and_arp.txt`, `validation_summary.csv`):**
  - `hos-pc` (VLAN 50) → `server` (`192.168.99.10`, VLAN 99): **5/5 received, 0% loss, avg 0.197 ms** (`ttl=63`)
  - `adm-pc` (VLAN 10) → `server`: **5/5 received, 0% loss, avg 0.168 ms** (`ttl=63`)
  - `lib-pc` (VLAN 30) → `server`: **5/5 received, 0% loss, avg 0.166 ms** (`ttl=63`)
  - `dlc-pc` (VLAN 40) → `server`: **5/5 received, 0% loss, avg 0.359 ms** (`ttl=63`)
  - `lab-pc1` (VLAN 20) → `server`: **5/5 received, 0% loss, avg 0.410 ms** (`ttl=63`)
  - `lab-pc1` → `lab-pc2` (intra-VLAN 20): **5/5 received, 0% loss, avg 0.418 ms** (`ttl=64`)
  - Real ARP resolution confirmed in `ip neigh show` (`campus-r1` resolved MAC addresses for all six host subnets).
- **Limitation:** Virtual `veth` links inside one WSL2 kernel have sub-millisecond latency and do not reproduce physical cabling, EMI, optical power budget, Wi-Fi radio propagation, or campus traffic load.

## 2. Addressing and Gateway (Real 802.1Q Subinterfaces, Static `/24` & Gateway Ping)

- **Method:** Verified `ip -br addr`, `ip route`, and `bridge -n core-sw vlan show` (`results/01_addressing_and_vlan.txt`), pinged default gateway `192.168.20.1` from `lab-pc1` (`results/02_connectivity_and_arp.txt`), and cross-checked subnet logic via `Task_A/A4/code/subnet_check.py`.
- **Expected result:** Each VLAN uses its A4.1 `/24` subnet and `.1` gateway; `lab-pc1` receives replies from `192.168.20.1`.
- **Observed result:**
  - `campus-r1` subinterfaces `r1-tr.10/20/30/40/50/99` active with `192.168.{10,20,30,40,50,99}.1/24`; `core-sw` trunk `c-r1` tagged on VLANs `10, 20, 30, 40, 50, 99` and access ports untagged with matching PVIDs.
  - All 7 hosts configured with matching `/24` addresses and default routes via `.1`.
  - `lab-pc1` → `192.168.20.1`: **5/5 received, 0% loss, avg 0.201 ms** (`ttl=64`).
  - Related A4 script (`subnet_check.py`): `True, False, True` (modified: `False, False, True`).
- **Limitation:** Hosts used static `/24` addresses rather than DHCP leases; DHCP server/pool validation was not performed.

## 3. Link-Failure Resilience & Fault Isolation (Real IEEE 802.1D STP Failover)

- **Method:**
  1. Disconnected `lab-pc1` link (`ip -n lab-sw link set l-pc1 down`), then brought down `lab-sw` bridge (`br-lab down`), pinging `192.168.99.10` (`-c 3 -W 1`).
  2. With STP enabled (`core-sw` priority `4096`, `eng-sw` priority `32768`, `e-c1` cost `4`, `e-c2` cost `19`, IEEE 802.1D default `forward_delay=15s`), ran `ip netns exec lab-pc1 ping -D -c 80 -i 1 -W 1 192.168.99.10` and executed `ip -n core-sw link set c-eng1 down` after 5 s.
- **Expected result:** Single-host cable loss isolates only that host; `lab-sw` down isolates lab hosts only; primary Engineering link failure triggers STP transition of backup link `e-c2` (`blocking` → `listening` → `learning` → `forwarding`) with brief loss (~30–50 s) followed by automatic recovery.
- **Observed result (`results/03_fault_isolation.txt`, `results/04_stp_failover.txt`):**
  - **Initial STP convergence:** 30 s (`e-c1 = forwarding(3)`, `e-c2 = blocking(4)`).
  - **`lab-pc1` cable down:** `lab-pc1` **0/3 (100% loss)**; `lab-pc2` **3/3 (0% loss, 0.590 ms)**; `hos-pc` **3/3 (0% loss, 0.261 ms)**.
  - **`lab-sw` down:** `lab-pc1` **0/3 (100% loss)**; `lab-pc2` **0/3 (100% loss)**; `hos-pc` **3/3 (0% loss, 0.179 ms)**.
  - **Primary Engineering link down (`c-eng1`):**
    - `eng-sw e-c2` transitioned `blocking(4)` → `listening(1)` (+1 s to +14 s) → `learning(2)` (+15 s to +28 s) → `forwarding(3)` (+29 s; measured **30.90 s** from shutdown epoch).
    - Continuous ping (`lab-pc1` → `192.168.99.10`): **80 sent, 52 received, 28 lost (35% loss)**; 4 `Destination Host Unreachable` messages while ARP aged out; `seq=34..35` queued during transition (`2049 ms`, `1025 ms`); `seq=36..80` recovered cleanly (~0.1–0.6 ms RTT).
- **Limitation:** Single `campus-r1` and single `core-sw` remain single points of failure (no VRRP/redundant core). Classic IEEE 802.1D STP was tested rather than Rapid STP (802.1w). Results are from a virtual Linux kernel lab, **not** Cisco Packet Tracer or physical campus switches.

---

## Cross-Check Against Task B2 Graph-Reachability Script

The earlier Python script (`Task_B/B2/code/topology_sim.py`, saved in `Task_B/B2/results/topology_results.txt`) predicted the same connectivity and fault-isolation pattern (all 4 normal pairs `reachable`, `LAB-PC1` cable isolated, `LAB-SW` isolated, primary Engineering fibre survived via backup, both Engineering fibres or `CORE` broke cross-block paths).

## Items Still Not Performed

- **Cisco Packet Tracer `.pkt` files (`campus.pkt`, `topology_compare.pkt`):** Not performed (replaced by `topology_sim.py` for B2 and WSL2 Linux network-namespace lab for B4.2).
- **DHCP lease testing:** Not performed (static `/24` addressing used in the WSL2 validation lab).
- **Wireshark capture (`capture.pcapng`):** Not performed (Wireshark not installed).
- **`iperf3` physical LAN/Wi-Fi throughput (B1.3, B3.1):** Not performed (no second PC running `iperf3 -s`).
- **Wired Ethernet & B3.2 negotiation / duplex-mismatch lab:** Not performed (no Ethernet link connected).
- **B3.1 Wi-Fi far & B1.2 Time 2:** Not performed (single location / single session).
