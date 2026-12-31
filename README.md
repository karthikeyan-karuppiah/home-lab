# Home Infrastructure Lab

[![Continuous Integration](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/ci.yaml/badge.svg)](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/ci.yaml)
[![Release Management](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/release.yaml/badge.svg)](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/release.yaml)
[![PR Title Linter](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/pr-lint.yml/badge.svg)](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/pr-lint.yml)
[![Renovate](https://img.shields.io/badge/renovate-enabled-brightgreen?logo=renovatebot)](https://renovatebot.com)

A **GitOps-driven** infrastructure monorepo for a private home lab running on an Intel-powered **TerraMaster F4-424 Pro** NAS.

Everything is declared as code, secrets are encrypted in Git with SOPS + age, and the live system is continuously reconciled by [Doco-CD](https://github.com/kimdre/doco-cd).

### What you get
- **Zero-trust perimeter** — only WireGuard (UDP 51820) is exposed to the internet
- **True GitOps** — push to `main` → Doco-CD reconciles the stack
- **Supply-chain security** — Trivy, Gitleaks, compose-lint, digest pinning, Release Please
- **Observability** — Prometheus + Grafana + Loki with end-to-end `X-Request-ID` tracing
- **Clear decision history** — Architecture Decision Records for every major choice

### Documentation Map

| Document | Description |
|----------|-------------|
| **[ARCHITECTURE.md](ARCHITECTURE.md)** | Full system design, security sandwich, and packet journey |
| **[docs/adr/](docs/adr/)** | Architecture Decision Records (why each choice was made) |
| **[docs/cicd.md](docs/cicd.md)** | CI/CD pipelines, scanning, and release process |
| **[SECURITY.md](SECURITY.md)** | Threat model & vulnerability reporting |
| **Service Catalog** | Running services (see below) |

---

### 🌐 Zero-Trust Network & Traffic Flow
```mermaid
flowchart TB
    classDef external fill:#1e293b,stroke:#94a3b8,color:#f8fafc,stroke-width:2px
    classDef perimeter fill:#0f172a,stroke:#38bdf8,color:#f8fafc,stroke-width:2px
    classDef security  fill:#1e1b4b,stroke:#818cf8,color:#f8fafc,stroke-width:2px
    classDef core      fill:#064e3b,stroke:#34d399,color:#f8fafc,stroke-width:2px
    classDef obs       fill:#451a03,stroke:#fbbf24,color:#f8fafc,stroke-width:2px
    classDef storage   fill:#27272a,stroke:#a1a1aa,color:#f8fafc,stroke-width:2px

    Client["📱 Client<br/>LAN / Remote"]:::external
    Internet(("🌐 Public Internet<br/>UDP 51820 only")):::external

    subgraph TNAS ["🖥️ TerraMaster F4-424 Pro — 192.168.1.110"]
        direction TB

        %% 1. Entry
        subgraph L1 ["1️⃣ Entry Layer"]
            direction LR
            WG["WireGuard (wg-easy)<br/>:51820"]:::perimeter
            DNS["Blocky DNS<br/>:53"]:::security
        end

        %% 2. Edge + Auth (Traefik v3 + Authelia + Redis)
        subgraph L2 ["2️⃣ Edge & Auth Layer (proxy & authelia-internal)"]
            direction LR
            Traefik["Traefik v3<br/>:8080 / :8443 / :8082"]:::perimeter
            Auth["Authelia<br/>:9091"]:::security
            Redis["Authelia Redis<br/>:6379"]:::security
        end

        %% 3. Application
        subgraph L3 ["3️⃣ Application Layer"]
            Navi["Navidrome<br/>:4533"]:::core
        end

        %% 4. Observability + Alerting Plane
        subgraph OBS ["📊 Observability & Alerting Plane"]
            direction LR
            Watcher["Docker Event Watcher"]:::obs
            Alloy["Grafana Alloy"]:::obs
            Loki["Loki (12h)"]:::obs
            BB["Blackbox Exporter<br/>:9115"]:::obs
            Prom["Prometheus"]:::obs
            Graf["Grafana"]:::obs
            Bridge["grafana-ntfy"]:::obs
            Ntfy["ntfy"]:::obs
        end

        %% 5. Control Plane (Socket Proxy lives closer to its consumers)
        subgraph CTRL ["⚙️ Control Plane"]
            direction LR
            SockProxy["Socket Proxy<br/>:2375 (GET only)"]:::security
            Doco["Doco-CD<br/>GitOps"]:::core
            Restic["Restic Backup"]:::storage
        end

        Vol[("🗄️ /Volume1/DockerAppsData")]:::storage
        Sock[("🔌 /var/run/docker.sock")]:::storage
    end

    Offsite[("☁️ Off-site Storage")]:::storage

    %% Main traffic & WSS Push return path
    Client --> Internet --> WG
    WG <--> DNS
    WG --> Traefik
    Traefik <-->|"ForwardAuth"| Auth
    Auth <--> Redis
    Traefik --> Navi
    Traefik --> Graf
    Traefik --> Ntfy
    Traefik <-->|"WSS Push"| Ntfy

    %% Discovery, Observability, Synthetic Probing & Alerting
    Traefik -->|"Labels (:2375)"| SockProxy
    Alloy -->|":ro File Tail"| DockerLogs
    Alloy -->|"Metadata (:2375)"| SockProxy
    Alloy --> Loki
    Loki -->|"Logs & Dead-Man's Switch"| Graf
    Prom -->|"Scrape :8082/metrics"| Traefik
    Prom -->|"Scrape :4000/metrics"| DNS
    Prom <-->|"Probe :9115"| BB
    BB -.->|"Synthetic HTTP (200)"| Auth & Navi & Loki & Ntfy & Alloy
    BB -.->|"Synthetic DNS (:53)"| DNS
    Prom -->|"probe_success == 0"| Graf
    Graf -->|"Webhook (:8080)"| Bridge
    Bridge -->|"Push (ntfy-internal)"| Ntfy
    SockProxy --> Sock
    Watcher -->|":2375 Events"| SockProxy
    Watcher -->|":ro File Tail"| Alloy

    %% Control
    Doco --> Sock
    Vol --- WG & Traefik & Auth & Navi & Ntfy
    Vol --> Restic --> Offsite
```
---

### Key Design Decisions

| Decision | Rationale |
|----------|-----------|
| Docker Compose + Doco-CD | Preserve native TOS storage/RAID while still having real pull-based GitOps |
| SOPS + age | Zero-dependency encrypted secrets with easy bare-metal recovery |
| WireGuard-only edge | No public HTTP surface; better mobile battery life than Tailscale |
| Socket Proxy (`ADR-007`) | No raw `docker.sock` mounts (even read-only) for Traefik, Alloy, or Event Watcher |
| Traefik v3 (`ADR-004`) | Declarative label-based routing, TLS 1.3 enforcement, native Prometheus metrics, and `X-Request-ID` correlation |

→ Full ADRs with context and trade-offs: **[docs/adr/](docs/adr/)**

---


<!-- BEGIN_SERVICE_CATALOG -->

## 🛠 Service Catalog & Specifications

All services below are declaratively managed via Docker Compose and continuously reconciled by **Doco-CD**. Container versions are tracked and bumped automatically by **Renovate**.

<details>
<summary>Click to view full service catalog</summary>

### Edge Ingress, Routing & Identity

| Service | Image & Tag | Internal URL | Description |
| :--- | :--- | :--- | :--- |
| **authelia** | `authelia/authelia:4.39` | [https://auth.karthikeyan-home-lab.com:8443](https://auth.karthikeyan-home-lab.com:8443) | Centralized SSO and Two-Factor Authentication (TOTP / Passkeys) ForwardAuth provider |
| **redis** | `redis:7-alpine` | Internal only | Micro-segmented session store on isolated authelia-internal network |
| **socket-proxy** | `wollomatic/socket-proxy:1.10.0` | Internal only | Zero-dependency regex-filtered Docker API proxy isolating socket access |
| **traefik** | `docker.io/traefik:v3.4.0` | [https://traefik.home.lab:8443](https://traefik.home.lab:8443) | Declarative reverse proxy, TLS 1.3 termination, Prometheus metrics, and X-Request-ID tracer |
| **wg-easy** | `ghcr.io/wg-easy/wg-easy:15` | [https://wg.karthikeyan-home-lab.com:8443](https://wg.karthikeyan-home-lab.com:8443) | Split-tunnel WireGuard VPN edge perimeter with DuckDNS dynamic routing |

### GitOps & CI/CD Automation

| Service | Image & Tag | Internal URL | Description |
| :--- | :--- | :--- | :--- |
| **renovate** | `renovate/renovate:44.239.1` | Internal only | Scheduled daily dependency update bot tracking Docker image tags and GitHub Actions |

### Network & Media Core

| Service | Image & Tag | Internal URL | Description |
| :--- | :--- | :--- | :--- |
| **blocky** | `ghcr.io/0xerr0r/blocky:v0.36.0` | Internal only | Lightweight local DNS proxy (*.karthikeyan-home-lab.com) and ad/telemetry sinkhole over DoH |
| **navidrome** | `deluan/navidrome:0.64.2` | [https://music.karthikeyan-home-lab.com:8443](https://music.karthikeyan-home-lab.com:8443) | Subsonic/Madsonic compliant private music streaming server with Authelia SSO |

### Observability & Telemetry Plane

| Service | Image & Tag | Internal URL | Description |
| :--- | :--- | :--- | :--- |
| **alloy** | `grafana/alloy:v1.5.1` | Internal only | OpenTelemetry/Loki collector tailing structured container JSON logs via wollomatic/socket-proxy discovery |
| **blackbox-exporter** | `prom/blackbox-exporter:latest` | Internal only | Synthetic HTTP and Blocky DNS endpoint prober feeding Prometheus & Grafana alerts |
| **docker-event-watcher** | `docker.io/docker:27-cli` | Internal only | Read-only Docker Engine runtime audit streamer (exec & container lifecycle events -> Loki) |
| **grafana** | `grafana/grafana-oss` | [https://grafana.karthikeyan-home-lab.com:8443](https://grafana.karthikeyan-home-lab.com:8443) | Unified visualization plane for Prometheus metrics, mobile alerts, and Loki X-Request-ID traces |
| **grafana-ntfy** | `academo/grafana-ntfy:0.9.1` | Internal only | Webhook middleware translating Grafana JSON alerts into formatted ntfy notifications (topic: grafana-alerts) |
| **loki** | `grafana/loki:3.3.2` | Internal only | Ephemeral 12-hour RAM-backed (256M tmpfs) log aggregation engine for zero disk wear |
| **ntfy** | `binwiederhier/ntfy:v2.38.4` | [https://ntfy.karthikeyan-home-lab.com](https://ntfy.karthikeyan-home-lab.com) | Self-hosted authenticated push notification server reachable over WireGuard |
| **prometheus** | `prom/prometheus` | [https://prometheus.karthikeyan-home-lab.com:8443](https://prometheus.karthikeyan-home-lab.com:8443) | Time-series metrics engine evaluating infrastructure health and SLO burn rates |

</details>

<!-- END_SERVICE_CATALOG -->

<!-- BEGIN_PORT_MATRIX -->

## 📊 Network Topology & Port Matrix

The host kernel enforces strict port boundaries. Only the WireGuard ingress port (`51820/udp`) is exposed to the public internet—all other services sit behind the VPN tunnel or on internal bridge networks.

<details>
<summary>Click to expand live port mappings & healthchecks</summary>

| Subsystem Component | Container Port | Host Port | Network Layer | Boundary / Purpose |
| :--- | :--- | :--- | :--- | :--- |
| **Grafana Alloy** | `12345/tcp` | — | Layer 7 (HTTP) | Internal only (Container & Traefik JSON Log Collector) |
| **Authelia** | `9091/tcp` | — | Layer 7 (HTTP) | Internal only (reached via Traefik ForwardAuth) |
| **Blackbox Exporter** | `9115/tcp` | — | Layer 7 (HTTP) | Internal Synthetic Probe Endpoint |
| **Blocky DNS Proxy** | `53/udp` | `53` | Layer 4 (UDP/TCP) | Internal Network Resolution Ingress |
| **Blocky DNS Proxy** | `53/tcp` | `53` | Layer 4 (UDP/TCP) | Internal Network Resolution Ingress |
| **Blocky DNS Proxy** | `4000/tcp` | — | Layer 7 (HTTP) | Health Check / Telemetry Endpoint |
| **Grafana UI** | `3000/tcp` | — | Layer 7 (HTTP) | Unified Dashboards, Alerts & Log Explorer |
| **Grafana-ntfy Bridge** | `8080/tcp` | — | Layer 7 (HTTP) | Internal only (receives Grafana alert webhooks) |
| **Grafana Loki** | `3100/tcp` | — | Layer 7 (HTTP) | Internal only (12h RAM-backed Log Store) |
| **Navidrome Engine** | `4533/tcp` | — | Layer 7 (HTTP) | Internal only (protected by Traefik + Authelia SSO) |
| **ntfy Push Server** | `80/tcp` | — | Layer 7 (HTTP) | Internal Push Server (routed via Traefik) |
| **Prometheus Metrics** | `9090/tcp` | — | Layer 7 (HTTP) | Internal Time-Series Metrics & SLO Engine |
| **Authelia Redis** | `6379/tcp` | — | Layer 7 (TCP) | Internal only (authelia-internal isolated network) |
| **Docker Socket Proxy** | `2375/tcp` | — | Layer 7 (HTTP) | Internal only (Filtered Docker Engine API) |
| **Traefik v3** | `8080/tcp` | `8080` | Layer 7 (HTTP) | Local Hostname Routing & HTTPS Redirect |
| **Traefik v3** | `8443/tcp` | `8443` | Layer 7 (HTTPS) | Mapped for Local SSL Security Layers (TLS 1.3) |
| **Traefik v3** | `8082/tcp` | — | Layer 7 (HTTP) | Internal Prometheus Metrics & Ping Endpoint (`monitoring-net`) |
| **WireGuard VPN** | `51820/udp` | `51820` | Layer 4 (UDP) | Mapped Gateway Cryptographic Entry |
| **WireGuard VPN** | `51821/tcp` | — | Layer 7 (HTTP) | Internal Peer Management Portal |

</details>

<!-- END_PORT_MATRIX -->

<!-- BEGIN_SECURITY_MATRIX -->

## 🔒 Container Security Posture

Every service is linted against OWASP and CIS Docker Benchmark rules (`compose-lint`) prior to merge. The table below reflects live privilege, capability-drop, and read-only root filesystem settings.

<details>
<summary>Click to view runtime hardening & capability flags</summary>

| Service | User | Read-Only Root | Privileged | Cap Drop | Security Opts |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **alloy** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **authelia** | `default` | No | No | `ALL` | `no-new-privileges:true` |
| **blackbox-exporter** | `65534:65534` | Yes | No | `ALL` | `no-new-privileges:true` |
| **blocky** | `default` | Yes | No | `ALL` | `no-new-privileges:true` |
| **docker-event-watcher** | `65534:65534` | Yes | No | `ALL` | `no-new-privileges:true` |
| **grafana** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **grafana-ntfy** | `default` | Yes | No | `ALL` | `no-new-privileges:true` |
| **loki** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **navidrome** | `default` | Yes | No | `ALL` | `no-new-privileges:true` |
| **ntfy** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **prometheus** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **redis** | `999:999` | Yes | No | `ALL` | `no-new-privileges:true` |
| **renovate** | `0:0` | No | No | None | None |
| **socket-proxy** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **traefik** | `65534:65534` | Yes | No | `ALL` | `no-new-privileges:true` |
| **wg-easy** | `default` | Yes | No | `ALL` | `no-new-privileges:true` |

</details>

<!-- END_SECURITY_MATRIX -->

<!-- BEGIN_STORAGE_MATRIX -->

## 📂 Storage & Ephemeral RAM Strategy

Persistent state is isolated under `/Volume1/DockerAppsData/`, media assets are mounted read-only (`:ro`), and high-churn logs are buffered in ephemeral RAM (`tmpfs`) to prevent NAS disk wear.

<details>
<summary>Click to view persistent mounts & tmpfs buffers</summary>

| Service | Mount Type | Source | Container Target | Mode |
| :--- | :--- | :--- | :--- | :--- |
| **alloy** | `bind` | `/Volume1/@apps/DockerEngine/DockerData/containers` | `/var/lib/docker/containers` | `ro` (Read-Only) |
| **alloy** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **authelia** | `bind` | `/Volume1/DockerAppsData/authelia/config` | `/config` | `rw` (Read-Write) |
| **blackbox-exporter** | `tmpfs` | `RAM` | `/tmp:rw,noexec,nosuid,nodev,size=16m` | `rw` (Ephemeral) |
| **blocky** | `bind` | `./config.yml` | `/app/config.yml` | `ro` (Read-Only) |
| **blocky** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **blocky** | `tmpfs` | `RAM` | `/run` | `rw` (Ephemeral) |
| **docker-event-watcher** | `tmpfs` | `RAM` | `/tmp:rw,noexec,nosuid,nodev,size=16m` | `rw` (Ephemeral) |
| **grafana** | `bind` | `/Volume1/DockerAppsData/grafana` | `/var/lib/grafana` | `rw` (Read-Write) |
| **grafana** | `bind` | `./dashboards` | `/var/lib/grafana/dashboards` | `ro` (Read-Only) |
| **grafana** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **grafana** | `tmpfs` | `RAM` | `/run` | `rw` (Ephemeral) |
| **grafana-ntfy** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **loki** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **loki** | `tmpfs` | `RAM` | `/loki:size=256M` | `rw` (Ephemeral) |
| **navidrome** | `bind` | `/Volume1/DockerAppsData/navidrome/data` | `/data` | `rw` (Read-Write) |
| **navidrome** | `bind` | `/Volume1/homes/carthy_k/songs` | `/music` | `ro` (Read-Only) |
| **navidrome** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **ntfy** | `bind` | `/Volume1/DockerAppsData/ntfy/cache` | `/var/cache/ntfy` | `rw` (Read-Write) |
| **ntfy** | `bind` | `/Volume1/DockerAppsData/ntfy/data` | `/var/lib/ntfy` | `rw` (Read-Write) |
| **ntfy** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **prometheus** | `bind` | `./prometheus.yml` | `/etc/prometheus/prometheus.yml` | `ro` (Read-Only) |
| **prometheus** | `bind` | `/Volume1/DockerAppsData/prometheus/data` | `/prometheus` | `rw` (Read-Write) |
| **prometheus** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **redis** | `bind` | `/Volume1/DockerAppsData/authelia/redis` | `/data` | `rw` (Read-Write) |
| **redis** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **renovate** | `bind` | `/Volume1/homes/<username>/renovate/cache` | `/usr/src/app/tmp` | `rw` (Read-Write) |
| **socket-proxy** | `bind` | `/var/run/docker.sock` | `/var/run/docker.sock` | `ro` (Read-Only) |
| **traefik** | `bind` | `/Volume1/DockerAppsData/nginx-proxy/letsencrypt` | `/etc/letsencrypt` | `ro` (Read-Only) |
| **traefik** | `bind` | `./plugins-local` | `/plugins-local` | `ro` (Read-Only) |
| **traefik** | `bind` | `./config` | `/etc/traefik/dynamic` | `ro` (Read-Only) |
| **traefik** | `tmpfs` | `RAM` | `/tmp:rw,noexec,nosuid,nodev,size=64m` | `rw` (Ephemeral) |
| **wg-easy** | `bind` | `/Volume1/DockerAppsData/Wireguard` | `/etc/wireguard` | `rw` (Read-Write) |
| **wg-easy** | `bind` | `/lib/modules` | `/lib/modules` | `ro` (Read-Only) |
| **wg-easy** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **wg-easy** | `tmpfs` | `RAM` | `/run` | `rw` (Ephemeral) |

</details>

<!-- END_STORAGE_MATRIX -->
---

### Security Highlights

- Only **one** public port: WireGuard UDP 51820
- All application UIs sit behind Authelia ForwardAuth (`ADR-005`)
- No container mounts the real Docker socket (Traefik, Alloy, and Event Watcher all use `socket-proxy` per `ADR-007`)
- Rootless (`65534:65534`), read-only rootfs edge ingress via Traefik v3 (`ADR-004`)
- Secrets encrypted at rest in Git (SOPS + age)
- Every PR is scanned for secrets, CVEs, and CIS Docker issues
- Real-time Docker runtime audit alerting (`exec_start` and non-Compose container detection via Loki + Grafana)

See **[SECURITY.md](SECURITY.md)** for the full threat model and reporting process.

---

### Contributing

This is currently a personal infrastructure repository. If you want to reuse patterns or suggest improvements, feel free to open an issue or discussion.

Please follow [Conventional Commits](https://www.conventionalcommits.org/) so the automated release process continues to work.
