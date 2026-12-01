markdown
# Home Infrastructure Lab

[![Continuous Integration](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/ci.yaml/badge.svg)](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/ci.yaml)
[![Release Management](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/release.yaml/badge.svg)](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/release.yaml)
[![PR Title Linter](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/pr-lint.yml/badge.svg)](https://github.com/karthikeyan-karuppiah/home-lab/actions/workflows/pr-lint.yml)
[![Renovate](https://img.shields.io/badge/renovate-enabled-brightgreen?logo=renovatebot)](https://renovatebot.com)

A declarative, GitOps-driven infrastructure monorepo for managing private network utilities, secure edge ingress, and media orchestration services deployed on an **Intel-powered TerraMaster F4-424 Pro** NAS cluster.

---

## 🏗️ System Architecture & GitOps Workflow

This repository implements an infrastructure-as-code (IaC) methodology to enforce an isolated **Split-Tunnel "Security Sandwich"** network topology.

* **Continuous Delivery**: Handled natively by **Doco-CD**, acting as an on-premise GitOps controller that continuously reconciles state updates from the `main` branch.
* **Network Hardening**: Exposes a single cryptographic edge ingress point via WireGuard. All underlying infrastructure portals, databases, and application UIs are completely insulated from the public web.
* **End-to-End Request Tracing**: Nginx Proxy Manager generates or preserves an `X-Request-ID` (`$trace_id`) at edge ingress and propagates it across Authelia and backend applications into an ephemeral 12-hour RAM-backed Loki log store.

🔎 For a comprehensive packet journey mapping and security breakdown, see the [System Architecture Document](ARCHITECTURE.md).

---

### 🌐 Zero-Trust Network & Traffic Flow

```mermaid
flowchart TB
    classDef external fill:#1e293b,stroke:#94a3b8,color:#f8fafc,stroke-width:2px
    classDef perimeter fill:#0f172a,stroke:#38bdf8,color:#f8fafc,stroke-width:2px
    classDef security fill:#1e1b4b,stroke:#818cf8,color:#f8fafc,stroke-width:2px
    classDef core fill:#064e3b,stroke:#34d399,color:#f8fafc,stroke-width:2px
    classDef obs fill:#451a03,stroke:#fbbf24,color:#f8fafc,stroke-width:2px
    classDef storage fill:#27272a,stroke:#a1a1aa,color:#f8fafc,stroke-width:2px

    Client["📱 Remote / LAN Client<br/>(AllowedIPs: 192.168.1.0/24, 10.8.0.0/24)"]:::external
    WAN(("🌐 Public Internet<br/>(Only 51820/udp Exposed)")):::external

    subgraph TNAS ["🖥️ TerraMaster F4-424 Pro (TOS) — 192.168.1.110"]
        direction TB

        subgraph HostLayer ["Layer 1: Host Network Perimeter & DNS"]
            direction LR
            WG["1️⃣ WireGuard (wg-easy)<br/>UDP :51820 | Injects DNS 10.8.0.1"]:::perimeter
            DNS["2️⃣ Blocky DNS<br/>UDP/TCP :53 | Resolves *.home.lab → .110"]:::security
        end

        subgraph ProxyLayer ["Layer 2: Shared 'proxy' Bridge Network"]
            direction TB
            NPM["3️⃣ Nginx Proxy Manager<br/>L7 Host Routing & $trace_id (:8080 / :8443)"]:::perimeter
            Auth["4️⃣ Authelia IdP<br/>ForwardAuth / SSO / 2FA (:9091)"]:::security
            Navi["🎵 Navidrome Media Core<br/>Internal :4533 | Remote-User SSO (:ro Media)"]:::core
        end

        subgraph IsolatedLayer ["Layer 3: Micro-Segmented 'authelia-internal'"]
            Redis["🗄️ Authelia Redis<br/>Internal :6379 (Zero Proxy Access)"]:::security
        end

        subgraph Observability ["Observability & SRE Plane"]
            Prom["📈 Prometheus<br/>(Metrics & SLO Rules :9090)"]:::obs
            Alloy["🪵 Grafana Alloy<br/>(Docker Socket Log Collector)"]:::obs
            Loki["📜 Grafana Loki<br/>(12h Ephemeral RAM Store :3100)"]:::obs
            Graf["📊 Grafana<br/>(Dashboards, Alerts & Log Trace :3000)"]:::obs
        end

        subgraph ControlPlane ["GitOps & Backup Plane"]
            Doco["🔄 Doco-CD<br/>(Pull-Based GitOps Agent)"]:::core
            Restic["💾 Restic Backup<br/>(Daily Encrypted Snapshots)"]:::storage
            Vol[("🗄️ /Volume1/DockerAppsData<br/>(WG, NPM, Authelia, Navidrome State)")]:::storage
        end
    end

    B2[("☁️ Off-Site Object Storage<br/>(Encrypted 3-2-1 Backup)")]:::storage

    %% Packet & Control Flows
    Client -->|"Encrypted Tunnel (51820/udp)"| WAN
    WAN -->|"Authenticated Handshake"| WG
    WG <-->|"1. DNS Lookup (*.home.lab → .110)"| DNS
    WG -->|"2. HTTP/S Request (:8080 / :8443)"| NPM
    NPM <-->|"3. ForwardAuth + X-Request-ID (:9091)"| Auth
    Auth <-->|"Session Lookup (:6379)"| Redis
    NPM -->|"4. Authorized Traffic + Remote-User"| Navi
    NPM -->|"4. Authorized Traffic"| Graf

    %% Observability & Storage Flows
    DNS -.->|"Scrape :4000/metrics"| Prom
    Prom -->|"Evaluate SLO Burn Rate"| Graf
    NPM -.->|"JSON stdout (X-Request-ID)"| Alloy
    Auth -.->|"JSON stdout (X-Request-ID)"| Alloy
    Navi -.->|"JSON stdout (X-Request-ID)"| Alloy
    Alloy -->|"Push Filtered Logs (<12h)"| Loki
    Loki -->|"LogQL Trace Queries (:3100)"| Graf
    Vol --- WG
    Vol --- NPM
    Vol --- Auth
    Vol --- Navi
    Vol -->|":ro Mount"| Restic
    Restic -->|"Client-Side AES-256"| B2
```
---
### 📐 Architecture Decision Records (ADRs)

Key engineering trade-offs, empirical benchmarks, and evolutionary roadmaps are documented in [`docs/adr/`](docs/adr/README.md):

| ID | Decision | Architectural Rationale |
| :--- | :--- | :--- |
| **[ADR-001](docs/adr/001-docker-compose-and-doco-cd-over-kubernetes.md)** | Preserve TOS + Docker Compose + Doco-CD | Protects native TerraMaster RAID/storage stability while maintaining GitOps parity ahead of a planned **Talos Linux Kubernetes** migration. |
| **[ADR-002](docs/adr/002-sops-and-age-over-hashicorp-vault.md)** | Mozilla SOPS + `age` Secret Encryption | Enables zero-dependency encrypted secrets in Git with trivial bare-metal recovery and no circular bootstrap dependencies. |
| **[ADR-003](docs/adr/003-wireguard-only-zero-trust-perimeter.md)** | WireGuard-Only Zero-Trust Perimeter | Eliminates public HTTP surface and resolves iOS battery drain empirically observed with Tailscale's userspace daemon. |
| **[ADR-004](docs/adr/004-traefik-over-nginx-proxy-manager.md)** | Planned Migration: NPM $\rightarrow$ Traefik v3 | Roadmap to replace stateful UI "ClickOps" with declarative label routing, read-only `docker-socket-proxy`, and native HTTP metrics. |
| **[ADR-005](docs/adr/005-authelia-over-pocket-id.md)** | Authelia over Pocket ID | Provides reverse-proxy `ForwardAuth` for non-OIDC apps and declarative YAML policy-as-code alongside Passkey/TOTP 2FA. |

---

## 🚀 CI/CD Infrastructure & Automation Engineering

This monorepo utilizes an advanced, decoupled multi-stage execution pipeline built under strict zero-trust parameters to guarantee supply chain integrity before host cluster synchronization.

```text
  [ Pull Request Opened ]
             │
             ├──► (Pipeline 3) PR Title Linter  ──► Checks Semantic Compliance
             └──► (Pipeline 1) CI Engine        ──► Lint · Secrets · Compose Security · Image CVE/SBOM
                                       │
                              [ Merge to main ]
                                       │
                                       ▼
                         (Pipeline 1) CI Success Gate
                                       │
                        (Artifact Transit Upload)
                                       │
                                       ▼
                     (Pipeline 2) Release Management (CD)
                                       │
                                       ▼
                       Google Release Please Automation
```

### 📋 Automated Pipeline Directory

#### 1. Continuous Integration (`.github/workflows/ci.yml`)
Runs asynchronously on all target pushes and active pull requests to fail-fast on bad configuration patterns.
* **Secret Detection**: Gitleaks (full git history) and Trivy filesystem secret scanning to catch credential spills before merge.
* **Docker Compose Security**: compose-lint (OWASP / CIS Docker Benchmark) checks for privileged mode, Docker socket mounts, dangerous capabilities, unbound ports, missing resource limits, and unsafe credential handling.
* **Container Image Scanning**: Trivy scans images referenced in Compose files for CRITICAL/HIGH CVEs and generates CycloneDX SBOMs as workflow artifacts for supply-chain inventory.
* **Static Code Analysis**: Hadolint for Dockerfile best practices and Yamllint for infrastructure YAML specifications.
* **Compose Structure Validation**: `docker compose config` validates every Compose file for structural integrity before merge.
* **Cross-Boundary Data Transit**: Packages verified metadata into a secure short-retention GitHub build artifact on successful runs.

#### 2. Release Management (`.github/workflows/release.yml`)
An event-driven CD pipeline configured to trigger cleanly via `workflow_run` only when the primary CI pipeline ends successfully on the `main` branch.
* **State Verification**: Pulls and verifies the data integrity of the compiled metadata package generated upstream.
* **Semantic Engine**: Executes **Google Release Please** to parse semantic version patterns, compile automated changelogs, and cut production GitHub releases.

#### 3. PR Title Linter (`.github/workflows/pr-lint.yml`)
An isolated workflow evaluating branch metadata to enforce **Conventional Commits** (`feat:`, `fix:`, `chore:`). This prevents unparseable merge commits from polluting historical lines or crashing the downstream release generator.

---

## 🛠️ Service Catalog & Specifications

### 🔐 Edge Ingress, Routing & Identity

#### 1. WireGuard VPN (`/wg-easy`)
Provides high-performance, cryptographic remote entry paths into the lab network using a fast Split-Tunnel layout.
* **Dynamic Endpoint Routing**: Enforced via **DuckDNS** (`<your-subdomain>.duckdns.org`) to maintain connection states across dynamic ISP public IP rotations.

#### 2. Nginx Proxy Manager (`/nginx`)
Acts as the central reverse proxy and application layer router to handle hostname evaluation, SSL termination, and `X-Request-ID` (`$trace_id`) generation.
* **Capability**: Exposes clean internal proxy channels, streams JSON `stdout` access logs via `http_top.conf`, and forwards auth requests to Authelia.

#### 3. Authelia & Redis (`/authelia`)
Provides centralized Single Sign-On (SSO) and Two-Factor Authentication (TOTP / Passkeys) for all protected services.
* **Micro-Segmented Session Store**: Uses `redis:7-alpine` isolated on a dedicated `authelia-internal` (`internal: true`) network with zero exposure to the shared `proxy` network.

### 🗺️ Network & Media Core

#### 4. Blocky (`/blocky`)
An ultra-lightweight local DNS proxy and network-wide sinkhole designed for local domain mapping (`*.home.lab`) and privacy hardening.
* **Upstream Delivery**: DNS-over-HTTPS (DoH) utilizing secure endpoints via Quad9 (`dns.quad9.net`) and Cloudflare.
* **Telemetry Protection**: Intercepts tracking and advertisement scripts at the name-resolution stage.

#### 5. Navidrome (`/navidrome`)
A streaming server subsystem compliant with Subsonic/Madsonic API specifications to host private media assets.
* **Zero-Trust Auth**: Isolated on the `proxy` network with no direct host port exposed; authenticates users automatically via Authelia's `Remote-User` header (`ND_EXTAUTH_USERHEADER`).

### 📈 Observability & Telemetry Plane

#### 6. Prometheus (`/monitoring`)
A time-series metrics engine evaluating infrastructure health and multi-window Service Level Objective (SLO) burn rates.
* **Target Scraping**: Collects real-time DNS and system telemetry (including Blocky metrics on `:4000/metrics`).

#### 7. Grafana Loki (`/monitoring`)
An ephemeral log aggregation engine designed for zero-disk-wear troubleshooting across the ingress and identity layers.
* **Retention & Storage**: Enforces a strict 12-hour rolling retention window (`compactor`) backed by an in-memory `256M` `tmpfs` mount so zero logs touch NAS disks.

#### 8. Grafana Alloy (`/monitoring`)
A lightweight OpenTelemetry/Loki collector agent that discovers running Docker containers via a read-only socket mount.
* **End-to-End Request Tracing**: Drops logs older than 12 hours and ships structured JSON `stdout` streams to Loki to correlate `X-Request-ID` across **NPM → Authelia → Navidrome**.

#### 9. Grafana (`/monitoring`)
The unified visualization plane combining Prometheus metric dashboards, mobile alerting, and Loki `X-Request-ID` log exploration.

---

<!-- BEGIN_SERVICE_CATALOG -->

## 🛠 Service Catalog & Specifications

All services below are declaratively managed via Docker Compose and continuously reconciled by **Doco-CD**. Container versions are tracked and bumped automatically by **Renovate**.

### Edge Ingress, Routing & Identity

| Service | Image & Tag | Internal URL | Description |
| :--- | :--- | :--- | :--- |
| **nginx-proxy-manager** | `jc21/nginx-proxy-manager:latest` | [https://home.lab](https://home.lab) | Central reverse proxy, SSL termination, and X-Request-ID ($trace_id) generator |
| **redis** | `redis:7-alpine` | [https://home.lab](https://home.lab) | Centralized SSO and Two-Factor Authentication (TOTP / Passkeys) ForwardAuth provider |
| **wg-easy** | `ghcr.io/wg-easy/wg-easy` | [https://home.lab](https://home.lab) | Split-tunnel WireGuard VPN edge perimeter with DuckDNS dynamic routing |

### General Services

| Service | Image & Tag | Internal URL | Description |
| :--- | :--- | :--- | :--- |
| **alloy** | `grafana/alloy:v1.5.1` | Internal only | Managed container service |
| **authelia** | `authelia/authelia:4.39` | Internal only | Managed container service |
| **blocky** | `ghcr.io/0xerr0r/blocky:v0.36.0` | Internal only | Managed container service |
| **grafana** | `grafana/grafana-oss:latest` | Internal only | Managed container service |
| **loki** | `grafana/loki:3.3.2` | Internal only | Managed container service |
| **navidrome** | `deluan/navidrome:0.64.2` | Internal only | Managed container service |
| **prometheus** | `prom/prometheus:latest` | Internal only | Managed container service |
| **renovate** | `renovate/renovate:44.239.1` | Internal only | Managed container service |

<!-- END_SERVICE_CATALOG -->

<!-- BEGIN_PORT_MATRIX -->

## 📊 Network Topology & Port Matrix

The host kernel enforces strict port boundaries. Only the WireGuard ingress port (`51820/udp`) is exposed to the public internet—all other services sit behind the VPN tunnel or on internal bridge networks.

<details>
<summary>Click to expand live port mappings & healthchecks</summary>

| Service | Ports | Healthcheck |
| :--- | :--- | :--- |
| **alloy** | Internal only | None |
| **authelia** | Internal only | `CMD wget --no-verbose --tries=1 --spider http://localhost:9091/api/health`<br>*(int: 15s, to: 5s, ret: 10, start: 40s)* |
| **blocky** | `53:53/udp`<br>`53:53/tcp` | None |
| **grafana** | Internal only | None |
| **loki** | Internal only | None |
| **navidrome** | Internal only | None |
| **nginx-proxy-manager** | `8080:80/tcp`<br>`8443:443/tcp` | None |
| **prometheus** | Internal only | None |
| **redis** | Internal only | `CMD redis-cli ping`<br>*(int: 10s, to: 3s, ret: 5, start: 10s)* |
| **renovate** | Internal only | None |
| **wg-easy** | `51820:51820/udp` | None |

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
| **authelia** | `default` | No | No | None | `no-new-privileges:true` |
| **blocky** | `default` | Yes | No | `ALL` | `no-new-privileges:true` |
| **grafana** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **loki** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **navidrome** | `default` | Yes | No | `ALL` | `no-new-privileges:true` |
| **nginx-proxy-manager** | `default` | No | No | None | None |
| **prometheus** | `0:0` | Yes | No | `ALL` | `no-new-privileges:true` |
| **redis** | `default` | No | No | None | `no-new-privileges:true` |
| **renovate** | `0:0` | No | No | None | None |
| **wg-easy** | `default` | No | No | None | None |

</details>

<!-- END_SECURITY_MATRIX -->

<!-- BEGIN_STORAGE_MATRIX -->

## 📂 Storage & Ephemeral RAM Strategy

Persistent state is isolated under `/Volume1/DockerAppsData/`, media assets are mounted read-only (`:ro`), and high-churn logs are buffered in ephemeral RAM (`tmpfs`) to prevent NAS disk wear.

<details>
<summary>Click to view persistent mounts & tmpfs buffers</summary>

| Service | Mount Type | Source | Container Target | Mode |
| :--- | :--- | :--- | :--- | :--- |
| **alloy** | `bind` | `/var/run/docker.sock` | `/var/run/docker.sock` | `ro` (Read-Only) |
| **alloy** | `bind` | `/var/lib/docker/containers` | `/var/lib/docker/containers` | `ro` (Read-Only) |
| **alloy** | `bind` | `/Volume1/DockerAppsData/nginx-proxy/data/logs` | `/var/log/npm` | `ro` (Read-Only) |
| **alloy** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **authelia** | `bind` | `/Volume1/DockerAppsData/authelia/config` | `/config` | `rw` (Read-Write) |
| **blocky** | `bind` | `./config.yml` | `/app/config.yml` | `ro` (Read-Only) |
| **blocky** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **blocky** | `tmpfs` | `RAM` | `/run` | `rw` (Ephemeral) |
| **grafana** | `bind` | `/Volume1/DockerAppsData/grafana` | `/var/lib/grafana` | `rw` (Read-Write) |
| **grafana** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **grafana** | `tmpfs` | `RAM` | `/run` | `rw` (Ephemeral) |
| **loki** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **loki** | `tmpfs` | `RAM` | `/loki:size=256M` | `rw` (Ephemeral) |
| **navidrome** | `bind` | `/Volume1/DockerAppsData/navidrome/data` | `/data` | `rw` (Read-Write) |
| **navidrome** | `bind` | `/Volume1/homes/carthy_k/songs` | `/music` | `ro` (Read-Only) |
| **navidrome** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **nginx-proxy-manager** | `bind` | `/Volume1/DockerAppsData/nginx-proxy/data` | `/data` | `rw` (Read-Write) |
| **nginx-proxy-manager** | `bind` | `/Volume1/DockerAppsData/nginx-proxy/letsencrypt` | `/etc/letsencrypt` | `rw` (Read-Write) |
| **prometheus** | `bind` | `./prometheus.yml` | `/etc/prometheus/prometheus.yml` | `ro` (Read-Only) |
| **prometheus** | `bind` | `/Volume1/DockerAppsData/prometheus/data` | `/prometheus` | `rw` (Read-Write) |
| **prometheus** | `tmpfs` | `RAM` | `/tmp` | `rw` (Ephemeral) |
| **redis** | `bind` | `/Volume1/DockerAppsData/authelia/redis` | `/data` | `rw` (Read-Write) |
| **renovate** | `bind` | `/Volume1/homes/<username>/renovate/cache` | `/usr/src/app/tmp` | `rw` (Read-Write) |
| **wg-easy** | `bind` | `/Volume1/DockerAppsData/Wireguard` | `/etc/wireguard` | `rw` (Read-Write) |

</details>

<!-- END_STORAGE_MATRIX -->
