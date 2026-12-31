# CSA0710 Assignment 1

- **Name:** Dhanesh P A
- **Register Number:** 1911260105
- **Course:** CSA0710 – Computer Networks (Assignment 1, CO1)
- **Date:** 31 December 2026
- **GitHub Repository:** https://github.com/Dev-Dhanesh/CSA0710_Computer-Networks

## Environment (real measured versions)

- **OS:** Microsoft Windows 11 Home Single Language 10.0.26300 (Build 26300)
- **Python:** Python 3.15.2 (`py`, executable: `C:\Users\Dhanesh\AppData\Local\Python\pythoncore-3.15-64\python.exe`)
- **WSL2 (used for B3.3 only):** Ubuntu 26.04.1 LTS (kernel `6.18.33.2-microsoft-standard-WSL2`), `iperf 3.20` (`cJSON 1.7.15`), `iproute2` (`ip`, `tc` with `sch_netem`), `ethtool`
- **Cisco Packet Tracer:** 9.2.0 installed (`C:\Program Files\Cisco Packet Tracer 9.2.0`), **not used** — Task B2 and B4.2 used the Python graph-reachability script `topology_sim.py` instead
- **Wireshark:** Not installed (capture not performed)
- **Microsoft Word:** Installed (`WINWORD.EXE`), used to export the report `.docx` to PDF

## Folder Structure

```text
Assignment1/
  Task_A/A4/code/        subnet_check.py
  Task_A/A4/results/     output.txt, output_modified.txt
  Task_B/B1/code/        ping_summary.py
  Task_B/B1/results/     interface.txt, path_*.txt, ping_summary_output.txt, ping_summary_modified.txt
  Task_B/B2/code/        topology_sim.py
  Task_B/B2/results/     topology_results.txt
  Task_B/B3/results/     netem_test.sh, wifi_and_link_initial.txt, wifi_near_2026-12-31_0710.txt, results_b33/
  Task_B/B4/code/        validate_campus_netns.sh
  Task_B/B4/results/     01_addressing_and_vlan.txt, 02_connectivity_and_arp.txt, 03_fault_isolation.txt, 04_stp_failover.txt, validation_summary.csv, validation.md
  Report/                CSA0710_Assignment1_1911260105_Updated.docx, CSA0710_Assignment1_1911260105.pdf (original copy kept as CSA0710_Assignment1_1911260105.docx because Word held it open in Protected View)
  README.md
```

## How to Run

Run from inside `Assignment1/` in PowerShell (use `py`, since `python` on this system maps to the Microsoft Store alias):

- **Task A4 (`subnet_check.py`):**
  ```powershell
  py Task_A\A4\code\subnet_check.py | Out-File -Encoding utf8 Task_A\A4\results\output.txt
  (Get-Content Task_A\A4\code\subnet_check.py -Raw).Replace('"192.168.10.50", 24', '"192.168.11.50", 24') | py - | Out-File -Encoding utf8 Task_A\A4\results\output_modified.txt
  ```
- **Task B1 (`ping_summary.py`):**
  ```powershell
  py Task_B\B1\code\ping_summary.py | Out-File -Encoding utf8 Task_B\B1\results\ping_summary_output.txt
  (Get-Content Task_B\B1\code\ping_summary.py -Raw).Replace('4.8, None, 6.0', '4.8, 5.0, 6.0') | py - | Out-File -Encoding utf8 Task_B\B1\results\ping_summary_modified.txt
  ```
- **Task B2 (`topology_sim.py` — graph reachability, NOT Packet Tracer):**
  ```powershell
  py Task_B\B2\code\topology_sim.py | Out-File -Encoding utf8 Task_B\B2\results\topology_results.txt
  ```
- **Task B3.3 (`netem_test.sh` in WSL2 Ubuntu-26.04):**
  ```bash
  cd '/mnt/c/Users/Dhanesh/Saveetha/CSA0710-Computer Networks/CSA07-1911260105-Assignment1/Assignment1/Task_B/B3/results'
  sed -i 's/\r$//' netem_test.sh
  sudo bash netem_test.sh
  ```
- **Task B4.2 (`validate_campus_netns.sh` in WSL2 Ubuntu-26.04 — real Linux 802.1Q/ICMP/STP lab, NOT Packet Tracer):**
  ```bash
  cd '/mnt/c/Users/Dhanesh/Saveetha/CSA0710-Computer Networks/CSA07-1911260105-Assignment1/Assignment1/Task_B/B4/code'
  sed -i 's/\r$//' validate_campus_netns.sh
  sudo bash validate_campus_netns.sh ../results
  ```

## Summary of Results

- **A4:** Normal run → `True`, `False`, `True`. Modified run (`192.168.11.50/24`) → `False`, `False`, `True`.
- **B1:**
  - `ping_summary.py`: normal → `20.0 %` loss, `5.00 ms` avg; modified → `10.0 %` loss, `5.00 ms` avg.
  - Interface (`interface.txt`): `Wi-Fi` (Realtek 8852BE-VT), `10.152.249.184/24`, gateway `10.152.249.166`, DNS `10.152.249.166`, MAC `F8-3D-C6-B8-B9-4C`, `433.3 Mbps`, half duplex (`FullDuplex: False`), 5 GHz, Ch. 149, 802.11ac, Signal `100%`, RSSI `-40 dBm`.
  - Delay & path Time 1 (31 Dec 2026, 07:10–07:12 IST, 30 pings each):
    - Gateway `10.152.249.166`: Min 1 ms, Avg 7 ms, Max 53 ms, 0% loss, 1 hop.
    - `nitt.edu` (substituted for `iitb.ac.in`, which timed out 100%; resolved via NAT64 `64:ff9b::e8b:a29c`): Min 75 ms, Avg 120 ms, Max 241 ms, 0% loss, 14 hops.
    - `ping.online.net` (NAT64 `64:ff9b::339e:115`): Min 179 ms, Avg 255 ms, Max 358 ms, 0% loss, 14 hops.
  - Time 2, `iperf3` throughput, wired Ethernet tests, and Wireshark `capture.pcapng`: **Not performed** (single session / no second computer / no Ethernet / Wireshark not installed).
- **B2:** Python graph-reachability script `topology_sim.py` executed and saved to `Task_B/B2/results/topology_results.txt` (campus tree, star, bus, ring). **Not a Packet Tracer simulation** — no `.pkt` files, ARP, PDU forwarding, STP convergence, or pings.
- **B3:**
  - B3.1 Wi-Fi near (`wifi_near_2026-12-31_0710.txt`): 5 GHz, Ch. 149, 802.11ac, 433.3 Mbps half duplex, RSSI `-38 dBm` (100%), Avg RTT `4 ms` (Min 1 ms, Max 13 ms, 0% loss). Distance not recorded; Wi-Fi far, wired Ethernet, and `iperf3` TCP tests not performed.
  - B3.2 Ethernet negotiation: 100 Mbps vs 1 Gbps and duplex mismatch **not performed** (no wired Ethernet link or switch lab).
  - B3.3 WSL2 `tc netem` + `iperf3` (`results_b33/summary.csv`): all 9 delay/loss combinations completed (`20 ms/0%`: 575 Mbps down to `150 ms/3%`: 1.14 Mbps).
- **B4:** Real WSL2 Linux kernel validation lab (`Task_B/B4/code/validate_campus_netns.sh`) built the multi-VLAN campus with 802.1Q router subinterfaces, VLAN-filtering bridge, and IEEE 802.1D STP: all inter-VLAN/intra-VLAN/gateway pings passed (0% loss, 0.166–0.418 ms), fault isolation verified (`lab-pc1` cable down & `lab-sw` down), and primary Engineering link failover recovered via backup port `e-c2` in `30.90 s` (28 of 80 pings lost, 35% loss). Results saved in `01_addressing_and_vlan.txt`–`04_stp_failover.txt`, `validation_summary.csv`, and `validation.md`.
