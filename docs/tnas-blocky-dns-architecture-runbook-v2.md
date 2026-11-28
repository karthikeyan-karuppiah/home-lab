# Network Architecture & DNS Runbook: TNAS Blocky + WireGuard

## 1. System Overview
This document outlines a self-hosted DNS ad-blocking, privacy resolution, and remote VPN architecture hosted on a **TerraMaster NAS (TNAS)**. **Blocky** serves as the central DNS resolver using encrypted DNS-over-HTTPS (DoH) upstreams, providing network-wide ad and tracker filtering for both local LAN devices and remote WireGuard VPN clients.

### Core Architectural Concepts
Understanding how traffic flows between the public internet, your home network, and Docker containers is essential for maintaining security:

* **Perimeter Gateway (WAN vs. LAN):** Your home router acts as the boundary between the public internet (**WAN**) and your private home network (**LAN**). By default, routers drop all unsolicited incoming WAN connections.
* **Encrypted Remote Ingress (`UDP 51820`):** Only WireGuard VPN (`port 51820/UDP`) is forwarded at the router level. Remote devices authenticate with cryptographic keys over this encrypted tunnel and query Blocky internally through the Docker bridge network (`172.20.0.1`).
* **Local LAN Resolution (`TCP/UDP 53`):** Local devices inside your home network communicate directly with the TNAS host (`192.168.1.110`) on standard DNS port `53`. Because port `53` is **never** forwarded on the router, Blocky remains completely inaccessible to the public internet while serving local devices at full LAN speed.

### Network Topology
```text
[ Public Internet (WAN) ]
       │
       ▼  (Router Port Forward: UDP 51820 ONLY — Port 53 BLOCKED)
[ Home Gateway / Router (192.168.86.1) ]
       │
       ├──► [ Local LAN Clients (Ubuntu, Windows, Mobile) ]
       │           │
       │           └──► DNS Queries (TCP/UDP 53) ──► [ TNAS Host (192.168.1.110) ]
       │                                                       │
       └──► [ Remote WireGuard VPN Clients ]                   ▼
                   │                                  [ Docker Engine ]
                   └──► Encrypted Tunnel (51820) ──► [ WireGuard ] ──► [ Blocky DNS ]
                                                      (172.20.0.1)
```

---

## 2. Security Boundaries & Firewall Matrix
Access is enforced across two independent layers—the router perimeter and the TerraMaster TOS host firewall—to prevent open DNS resolver vulnerabilities (such as DNS amplification DDoS attacks).

| Security Layer | Source Scope | Port & Protocol | Policy | Architectural Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **Router (WAN → LAN)** | Public Internet (`0.0.0.0/0`) | `51820 / UDP` | **Allow** | Permits authenticated WireGuard VPN tunnels into the home network. |
| **Router (WAN → LAN)** | Public Internet (`0.0.0.0/0`) | `53 / TCP & UDP` | **Deny** | Blocks external DNS queries; prevents open-resolver exploitation. |
| **TNAS Firewall** | Local LAN / Workstation IPs | `53 / TCP & UDP` | **Allow** | Permits trusted home network devices to query Blocky directly. |
| **TNAS Firewall** | Docker Bridge (`172.16.0.0/12`) | `53 / TCP & UDP` | **Allow** | Permits WireGuard and internal containers (`172.20.0.1`) to reach Blocky. |

---

## 3. TNAS Host Firewall Configuration
In **TerraMaster TOS > Control Panel > Security > Firewall**, configure rules to ensure Blocky is reachable from your local network and Docker bridge while denying unauthorized sources:

1. **Allow Local LAN Clients:**
   * **Ports:** Custom → `53` (and optionally `4000` for internal HTTP telemetry/metrics)
   * **Protocol:** `All` (both `TCP` and `UDP` are required for standard and large DNS responses)
   * **Source IP:** Select **Single IP address** (with a static IP or DHCP reservation) or your local LAN subnet
   * **Action:** `Allow`
2. **Allow Docker / WireGuard Internal Traffic:**
   * Ensure the Docker bridge subnet (`172.16.0.0` / `255.240.0.0`) is permitted on port `53` so remote WireGuard clients routed through `172.20.0.1` continue resolving without interruption.

---

## 4. Blocky Configuration Reference (`config.yml`)
To prevent DNS leaks to your ISP and ensure ad-blocking applies to both LAN and VPN clients, configure `config.yml` with encrypted upstream resolvers and a `default` blocking group:

```yaml
ports:
  dns: 53
  http: 4000

upstreams:
  groups:
    default:
      # Encrypted DNS-over-HTTPS (DoH) upstreams
      - https://cloudflare-dns.com
      - https://quad9.net
  strategy: parallel_best

blocking:
  denylists:
    ads:
      - https://githubusercontent.com
      - https://oisd.nl
  clientGroupsBlock:
    # Apply ad-blocking to all clients (both LAN 192.168.x.x and WireGuard 172.20.0.1)
    default:
      - ads
  blockType: zeroIp
  blockTTL: 1m

caching:
  minTime: 5m
  maxTime: 30m
  prefetching: true
```

---

## 5. Client Device Configuration

> **Important Anti-Leak Rule:** Never list a secondary public DNS server (such as `9.9.9.9` or `1.1.1.1`) alongside `192.168.1.110`. Operating systems query listed DNS servers concurrently or fail over rapidly, allowing ads and trackers to bypass Blocky.

### Ubuntu Desktop (NetworkManager / `systemd-resolved`)
1. Open **Settings > Wi-Fi** (or **Network**) and click the **gear icon** (`⚙️`) next to your active connection.
2. Navigate to the **IPv4** tab:
   * **IPv4 Method:** `Automatic (DHCP)`
   * **DNS:** Toggle **Automatic** to **Off** (critical to prevent your router `192.168.86.1` from remaining active)
   * **DNS Server Field:** `192.168.1.110`
3. *(Optional)* On the **IPv6** tab, disable **Automatic** DNS or disable IPv6 if your router advertises an IPv6 DNS server.
4. Click **Apply**, then toggle the network interface **Off** and **On**.

### Windows 10 / 11
1. Open **Settings > Network & internet > Wi-Fi** (or **Ethernet**) > **Hardware properties**.
2. Click **Edit** next to **DNS server assignment** and select **Manual**.
3. Enable **IPv4**, enter `192.168.1.110` as the **Preferred DNS**, leave **Alternate DNS** blank, and click **Save**.

### iOS & Android (Local Wi-Fi)
1. **iOS:** Open **Settings > Wi-Fi**, tap the `(i)` icon next to your network, tap **Configure DNS > Manual**, remove existing entries, and add `192.168.1.110`.
2. **Android:** Open **Settings > Network & internet > Internet**, tap the gear icon next to your Wi-Fi network, edit **IP settings** to **Static** (or configure Private DNS off), and set **DNS 1** to `192.168.1.110`.

---

## 6. Verification & Operational Runbook

Run the following diagnostic commands on your Ubuntu workstation to confirm exclusive DNS routing and active sinkhole filtering:

1. **Flush local resolver cache and verify exclusive DNS assignment:**
   ```bash
   sudo resolvectl flush-caches
   resolvectl dns
   ```
   *Expected Output:*
   ```text
   Link 3 (wlp1s0): 192.168.1.110
   ```
   *(Verify that `192.168.86.1` is no longer listed alongside `192.168.1.110`.)*

2. **Verify standard upstream resolution:**
   ```bash
   dig google.com +short
   ```
   *Expected Output:* Valid external IPv4 addresses resolved via Blocky (`NOERROR`).

3. **Verify sinkhole ad-blocking:**
   ```bash
   dig doubleclick.net +short
   ```
   *Expected Output:* `0.0.0.0` (confirming active blocklist enforcement).

---

## 7. Troubleshooting Reference

| Symptom | Root Cause | Resolution |
| :--- | :--- | :--- |
| `host unreachable` on `dig` | Wrong TNAS IP address or mismatched network subnet. | Confirm actual TNAS LAN IP (`192.168.1.110`) in TerraMaster TOS Network settings. |
| `connection timed out` on `dig` | TNAS firewall is blocking port `53`, or Docker port `53` is unmapped. | Add an `Allow` rule for port `53` (`TCP/UDP`) in TOS Firewall for your client IP/subnet. |
| Ads still load despite Blocky IP set | `Automatic` DNS toggle is still `On`, leaving router DNS (`192.168.86.1`) active. | Set **Automatic** DNS to **Off** in IPv4/IPv6 settings, toggle Wi-Fi Off/On, and run `sudo resolvectl flush-caches`. |
| `dig @192.168.1.110 doubleclick.net` returns real IPs | Blocky `config.yml` lacks a `default` client group under `clientGroupsBlock`. | Add `default:` under `blocking.clientGroupsBlock` in `config.yml` and restart Blocky. |
