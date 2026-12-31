"""CSA0710 B2: topology and link-failure model (graph reachability).
Not Packet Tracer: it models which hosts can reach each other, not frames,
ARP, spanning tree, timing or throughput. Run: python topology_sim.py
"""
import ipaddress

def reachable(links, src, dst, down_links=(), down_nodes=()):
    if src in down_nodes or dst in down_nodes:
        return False
    seen, todo = {src}, [src]
    while todo:
        node = todo.pop()
        for i, (a, b, _) in enumerate(links):
            if i in down_links or node not in (a, b):
                continue
            nxt = b if node == a else a
            if nxt not in seen and nxt not in down_nodes:
                seen.add(nxt)
                todo.append(nxt)
    return dst in seen

def test(name, links, pairs, **fail):
    print(f"\n  Test: {name}")
    for s, d in pairs:
        state = "reachable" if reachable(links, s, d, **fail) else "UNREACHABLE"
        print(f"    {s:8} -> {d:8} {state}")

def show(title, links):
    nodes = sorted({n for a, b, _ in links for n in (a, b)})
    print(f"\n=== {title} ===\n  Devices: {len(nodes)}   Links: {len(links)}")
    for i, (a, b, media) in enumerate(links):
        print(f"    [{i}] {a} -- {b} ({media})")

# 1. Hierarchical campus (tree with a redundant Engineering uplink)
campus = [("ROUTER", "CORE", "copper"), ("CORE", "SERVER", "copper"),
          ("CORE", "ENG-SW", "fibre primary"), ("CORE", "ENG-SW", "fibre backup"),
          ("CORE", "ADMIN-SW", "fibre"), ("CORE", "LIB-SW", "fibre"),
          ("CORE", "DLC-SW", "fibre"), ("CORE", "HOST-SW", "fibre"),
          ("ENG-SW", "LAB-SW", "copper"), ("LAB-SW", "LAB-PC1", "copper"),
          ("LAB-SW", "LAB-PC2", "copper"), ("ADMIN-SW", "ADM-PC", "copper"),
          ("LIB-SW", "LIB-PC", "copper"), ("DLC-SW", "DLC-PC", "copper"),
          ("HOST-SW", "HOS-PC", "copper")]
show("Campus tree", campus)
print("\n  Addressing (a /24 per block):")
for host, net in [("SERVER", 99), ("ADM-PC", 10), ("LAB-PC1", 20), ("LAB-PC2", 20),
                  ("LIB-PC", 30), ("DLC-PC", 40), ("HOS-PC", 50)]:
    last = {"SERVER": 10, "LAB-PC2": 12}.get(host, 11)
    ip = ipaddress.ip_interface(f"192.168.{net}.{last}/24")
    print(f"    {host:8} {ip}  gateway 192.168.{net}.1")
pairs = [("LAB-PC1", "SERVER"), ("LAB-PC2", "SERVER"), ("HOS-PC", "SERVER"),
         ("LAB-PC1", "LAB-PC2")]
test("normal operation", campus, pairs)
test("host cable LAB-PC1 fails", campus, pairs, down_links={9})
test("lab switch fails", campus, pairs, down_nodes={"LAB-SW"})
test("primary Engineering fibre fails", campus, pairs, down_links={2})
test("both Engineering fibres fail", campus, pairs, down_links={2, 3})
test("core switch fails", campus, pairs, down_nodes={"CORE"})

hosts = ["PC1", "PC2", "PC3", "PC4"]
pairs = [("PC1", "PC3"), ("PC2", "PC4")]

# 2. Star
star = [("SWITCH", h, "copper") for h in hosts]
show("Star", star)
test("normal operation", star, pairs)
test("PC1 cable fails", star, pairs, down_links={0})
test("central switch fails", star, pairs, down_nodes={"SWITCH"})

# 3. Bus: four taps on one shared backbone
bus = [("TAP1", "TAP2", "backbone"), ("TAP2", "TAP3", "backbone"),
       ("TAP3", "TAP4", "backbone")]
bus += [(f"TAP{i}", f"PC{i}", "drop") for i in range(1, 5)]
show("Bus (a real break also causes signal reflections)", bus)
test("normal operation", bus, pairs)
test("backbone breaks between TAP2 and TAP3", bus, pairs, down_links={1})

# 4. Ring of three switches
ring = [("SW1", "SW2", "copper"), ("SW2", "SW3", "copper"), ("SW3", "SW1", "copper"),
        ("SW1", "PC1", "copper"), ("SW2", "PC2", "copper"), ("SW3", "PC3", "copper")]
show("Ring", ring)
pairs = [("PC1", "PC2"), ("PC2", "PC3")]
test("normal operation", ring, pairs)
test("one ring link fails", ring, pairs, down_links={0})
test("two ring links fail", ring, pairs, down_links={0, 1})
