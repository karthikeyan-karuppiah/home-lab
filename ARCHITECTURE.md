# System Architecture Deep-Dive

This document details the underlying networking paradigms, operational boundaries, data synchronization flows, and low-level packet journey mappings governing the Home Infrastructure Lab ecosystem.

---

## 🥪 Ingress Architecture & The "Security Sandwich"

The lab architecture is structured as a zero-trust network bubble isolated from public routing tables. Network access follows a deterministic entry hierarchy:

```text
[ External / LAN Client ]
                │
         (Public Internet / Wi-Fi)
                │
                ▼
   [ Gateway: Port 51820/UDP ] ──► (Perimeter Boundary)
                │
                ▼
       [ WireGuard Ingress ]   ──► Decrypts & Terminates External Flow
                │
        (Isolated Subnet)
                │
                ├──► [ Local DNS Proxy: Blocky ] ──► Ad-blocking / DNS-over-HTTPS
                └──► [ Reverse Proxy: Traefik ]  ──► Enforces TLS 1.3 (*.home.lab) & Injects X-Request-ID
                                │
                                ├──► [ Authelia ]    ──► ForwardAuth + 2FA Gatekeeper
                                │        │
                                │        ▼ (only if authenticated + Remote-User header)
                                │    [ Target Backends ] (e.g., Navidrome, Grafana, Prometheus)
                                │
                                └──► [ ntfy Server ] ──► Native Token/Basic ACLs & Persistent WSS Push Stream
```

### Key Isolation Mechanics
1. **Perimeter Minimization**: The internet edge firewall drops all inbound protocol payloads except for authenticated WireGuard UDP packets hitting port `51820`.
2. **Name Resolution Interception**: Once attached to the tunnel subnet (or configured via local DNS), client traffic routes name evaluation through **Blocky**. This intercepts tracking domains and resolves `*.home.lab` locally while proxying external lookups upstream via strict DNS-over-HTTPS (DoH).
3. **Layer 7 Declarative Routing & Single Sign-On Consolidation (`Traefik v3`, `ADR-004`)**: Downstream application containers map local boundaries exclusively to internal Docker networks with zero direct host ports exposed. Access to individual services is managed declaratively via container labels by **Traefik v3** (running rootless as `65534:65534` with a `read_only: true` rootfs). Traefik enforces TLS 1.3 (`modern@file`), preserves or generates a 32-character `X-Request-ID` correlation header via an offline local Go plugin (`request-id@file`), applies baseline browser security headers (`secure-headers@file`), enforces 2FA through **Authelia** (`authelia@file`), and passes authenticated `Remote-User` identity headers to backends.
4. **Control Plane & Docker Socket Isolation (`wollomatic/socket-proxy`, `ADR-007`)**: Infrastructure consumers requiring container awareness (such as **Traefik v3** for label discovery and **Grafana Alloy** for log metadata) are prohibited from mounting `/var/run/docker.sock` directly—even with `:ro` permissions, which fail to restrict POSIX `send()` calls over Unix domain sockets. Instead, read-only metadata discovery routes over an isolated `socket-proxy-net` bridge network (`internal: true`) to `wollomatic/socket-proxy:2375`, which enforces client DNS/IP allowlisting and strict `GET`-only regular expression filtering (blocking `/archive`, `/exec`, `/logs`, and all write verbs).
5. **Outbound Alerting & Mobile Push Isolation (`ntfy` + `grafana-ntfy`)**: Automated infrastructure alerts avoid external SMTP relays and public push brokers. When a Prometheus or Loki alert rule fires, Grafana dispatches an internal HTTP webhook over the `proxy` bridge to **`grafana-ntfy`**, which parses the Alertmanager JSON payload and forwards a formatted message over an isolated `ntfy-internal` bridge to **`ntfy`** using a restricted, `write-only` service account (`grafana-bot`). Mobile clients subscribe over persistent WebSocket streams (`WSS`) via WireGuard and Traefik (`ntfy.home.lab:8443`, omitting `authelia@file` on its router labels in favor of `ntfy`'s native `deny-all` user ACLs).

---

## 💾 Storage Boundaries & Core State Consistency

To enforce container statelessness and guarantee zero configuration drift, storage volumes follow strict boundary constraints:

* **Persistent Volatile State (`/Volume1/DockerAppsData`)**: Read-Write (`rw`) mounts allocated strictly for local runtime SQLite databases (`ntfy` auth & message cache, Authelia), Redis session snapshots, cryptographic peer keys, and Prometheus/Grafana state.
* **Immutable Edge Ingress & TLS Certificates**: Traefik mounts Let's Encrypt certificates (`/Volume1/DockerAppsData/nginx-proxy/letsencrypt`), pre-bundled local plugins (`./plugins-local`), and hot-reloadable dynamic rules (`./config`) strictly **Read-Only (`:ro`)**, using an ephemeral `64M` `tmpfs` (`noexec,nosuid,nodev`) for `/tmp`.
* **Ephemeral Telemetry Buffer (`/loki` `tmpfs`)**: A `256M` in-memory `tmpfs` mount allocated to Grafana Loki with a 12-hour compactor retention window so live container logs never cause disk I/O wear or bloat on `/Volume1`.
* **Immutable Media State (`/Volume1/homes/carthy_k/songs`)**: Mounted strictly with **Read-Only (`:ro`) permissions** to the media subsystem. This ensures that application software exploits cannot corrupt, rewrite, or wipe raw media libraries on the physical filesystem arrays.
* **Read-Only Container Log Tail (`/Volume1/@apps/DockerEngine/DockerData/containers`)**: Mounted strictly **Read-Only (`:ro`)** from TerraMaster TOS's custom Docker data root into **Grafana Alloy**. Paired with `wollomatic/socket-proxy` for metadata discovery, Alloy tails container JSON `stdout`/`stderr` files (including Traefik's structured JSON access logs) directly from disk via `loki.source.file`, avoiding long-lived HTTP log streaming over the Docker Engine API.

---

## 🗺️ Low-Level Packet Journey Mapping

### 1. Inbound Client Request & SSO Session Journey (`iPhone` → `Authelia` → `Navidrome`)

```mermaid
sequenceDiagram
    autonumber
    actor iPhone as 📱 iPhone Client<br/>(10.8.0.2 over 5G)
    participant Router as 🌐 Edge Router<br/>(WAN :51820/udp)
    participant WG as 🔒 wg-easy<br/>(Host :51820/udp)
    participant Blocky as 🛡️ Blocky DNS<br/>(Host :53/udp)
    participant Traefik as 🔀 Traefik v3<br/>(Host :8443 / proxy net)
    participant Auth as 🪪 Authelia<br/>(authelia-internal :9091)
    participant Redis as 🗄️ Authelia Redis<br/>(authelia-internal :6379)
    participant Navi as 🎵 Navidrome<br/>(proxy net :4533)

    rect rgb(30, 41, 59)
        Note over iPhone,WG: Stage 1 & 2: Split-Tunnel Routing & WireGuard Decryption
        iPhone->>iPhone: Route check: 192.168.1.0/24 matches AllowedIPs
        iPhone->>Router: Encrypted UDP packet (Noise protocol)
        Router->>WG: Forward UDP :51820 → 192.168.1.110:51820
        WG-->>iPhone: Handshake verified & WG_DEFAULT_DNS injected
    end

    rect rgb(30, 27, 75)
        Note over iPhone,Blocky: Stage 3: Domain Resolution Hijacking (Layer 3/4)
        iPhone->>Blocky: DNS A-Record Query: "music.home.lab" (:53/udp)
        Blocky-->>iPhone: Returns NAS IP: 192.168.1.110 (No port awareness)
    end

    rect rgb(6, 78, 59)
        Note over iPhone,Traefik: Stage 4: Layer 7 TLS 1.3 Routing & Middleware Chain
        iPhone->>Traefik: HTTPS GET https://music.home.lab:8443
        Traefik->>Traefik: Enforce TLS 1.3 (sniStrict) & run request-id@file + secure-headers@file
    end

    rect rgb(59, 7, 100)
        Note over Traefik,Redis: Stage 5: ForwardAuth Verification & Micro-Segmented Session Lookup
        Traefik->>Auth: Sub-request: GET http://authelia:9091/api/authz/forward-auth (X-Request-ID)
        Auth->>Redis: Lookup session cookie over authelia-internal (:6379)
        Redis-->>Auth: Session valid + 2FA verified
        Auth-->>Traefik: 200 OK (Headers: Remote-User, Remote-Groups, Remote-Email, Remote-Name)
    end

    rect rgb(69, 26, 3)
        Note over Traefik,Navi: Stage 6: Internal Proxy Pass, SSO & Read-Only Media Delivery
        Traefik->>Navi: Proxy over "proxy" bridge → http://navidrome:4533 (Remote-User, X-Request-ID)
        Navi->>Navi: Validate ND_EXTAUTH_TRUSTEDSOURCES & read :ro /music volume
        Navi-->>Traefik: Audio stream response
        Traefik-->>iPhone: Encrypted HTTPS response (+ X-Request-ID & security headers) via WireGuard
    end
```

```text
[ iOS Client (Mobile Data) ]
  │ (Targeting: https://music.home.lab:8443)
  ▼
[ Stage 1: Client Edge Partitioning ] ──► Matches AllowedIPs (192.168.1.0/24, 10.8.0.0/24)
  │
  ▼ (Encrypted UDP Transit: Port 51820)
[ Stage 2: Gateway Ingress & Decryption ] ──► Captured by wg-easy Container
  │
  ▼ (Internal Injected DNS Resolution Request)
[ Stage 3: Domain Resolution Hijacking ] ──► Captured by Blocky on Port 53/UDP
  │                                           ↳ Resolves music.home.lab to 192.168.1.110
  ▼ (HTTPS Payload Delivery on :8443)
[ Stage 4: Layer 7 TLS 1.3 & Middlewares ] ──► Captured by Traefik v3 (UID 65534 / Read-Only)
  │                                           ↳ Assigns/preserves X-Request-ID & injects security headers
  ▼ (ForwardAuth Sub-Request over authelia-internal)
[ Stage 5: Identity Verification ]       ──► Authelia validates session via authelia-internal Redis
  │                                           ↳ Returns 200 OK or redirects to auth.home.lab:8443
  ▼ (Only if Authelia approves)
[ Stage 6: Target Workload Execution ]   ──► Processed by Navidrome Engine (SSO via Remote-User)
                                              ↳ Pulls media assets via Read-Only (:ro) volumes
```
---

### 2. Outbound Alert Evaluation & Mobile Push Journey (`Grafana` → `ntfy` → `iPhone`)

```mermaid
sequenceDiagram
    autonumber
    participant Prom as 📈 Prometheus / Loki<br/>(Telemetry Plane)
    participant Graf as 📊 Grafana<br/>(Alertmanager :3000)
    participant Bridge as 🔄 grafana-ntfy<br/>(proxy + ntfy-internal)
    participant NTFY as 🔔 ntfy Server<br/>(ntfy-internal :80)
    participant Traefik as 🔀 Traefik v3<br/>(Host :8443 / proxy net)
    participant WG as 🔒 wg-easy<br/>(Host :51820/udp)
    actor iPhone as 📱 iPhone Client<br/>(ntfy App over 5G)

    rect rgb(30, 41, 59)
        Note over iPhone,NTFY: Stage 1: Persistent WebSocket Subscription (Zero-Trust VPN)
        iPhone->>WG: Establish WireGuard tunnel & resolve ntfy.home.lab via Blocky (:53)
        iPhone->>Traefik: WSS Subscribe https://ntfy.home.lab:8443
        Traefik->>NTFY: Proxy WebSocket stream over "proxy" bridge (Authelia bypassed)
        NTFY-->>iPhone: 101 Switching Protocols (Live push listener active)
    end

    rect rgb(30, 27, 75)
        Note over Prom,Bridge: Stage 2: Alert Rule Evaluation & Webhook Dispatch
        Prom->>Graf: Metric/log query breaches configured alert threshold
        Graf->>Bridge: HTTP POST http://grafana-ntfy:8080 (Alertmanager JSON payload)
        Bridge->>Bridge: Strip raw JSON, extract summary & format firing/resolved emojis
    end

    rect rgb(59, 7, 100)
        Note over Bridge,NTFY: Stage 3: Least-Privilege ACL Check & SQLite Caching
        Bridge->>NTFY: HTTP POST http://ntfy/grafana-alerts (Basic Auth: grafana-bot)
        NTFY->>NTFY: Validate write-only ACL & persist message to cache.db
        NTFY-->>Bridge: 200 OK
        Bridge-->>Graf: 200 OK
    end

    rect rgb(6, 78, 59)
        Note over NTFY,iPhone: Stage 4: Real-Time Push Delivery over WireGuard
        NTFY-->>Traefik: Emit formatted push frame over open WebSocket
        Traefik-->>WG: Forward encrypted TLS payload
        WG-->>iPhone: Deliver UDP :51820 packet → Native iOS push notification
    end
```

```text
[ Prometheus / Loki Telemetry ]
  │ (Metric/Log Rule Threshold Breached)
  ▼
[ Stage 1: Alert Evaluation ]            ──► Grafana Alertmanager triggers Webhook Contact Point
  │
  ▼ (Internal HTTP POST :8080 over "proxy" bridge)
[ Stage 2: Payload Translation ]         ──► grafana-ntfy parses JSON & formats alert text/emojis
  │
  ▼ (Internal HTTP POST :80 over "ntfy-internal" bridge)
[ Stage 3: ACL Check & SQLite Queue ]    ──► ntfy authenticates grafana-bot (write-only) & caches alert
  │
  ▼ (Active WebSocket Frame via Traefik :8443 → WireGuard :51820/udp)
[ Stage 4: Mobile Push Delivery ]        ──► Delivered to subscribed iPhone client over VPN tunnel
```

---

### Stage 1: Client-Side Edge Partitioning (Split-Tunneling)
When a remote client initiates a network session over a cellular or external Wi-Fi interface, the local operating system kernel evaluates the destination address against active routing tables prior to packet serialization:
* **Public Internet Routing**: Requests targeting external public domains (e.g., `google.com`) bypass the virtual network interface completely. They route natively via the client's local ISP gateway, conserving home broadband upstream bandwidth.
* **Cryptographic Tunnel Routing**: Requests targeting the home lab network space match the active WireGuard interface configuration parameters: `AllowedIPs = 192.168.1.0/24, 10.8.0.0/24`. The client kernel intercepts the payload, encrypts the network packets using high-performance Noise protocol keys, and encapsulates them into a secure UDP stream directed at the dynamic DNS perimeter endpoint (`<your-subdomain>.duckdns.org:51820`).

### Stage 2: Gateway Ingress & Kernel Packet Handoff (`wg-easy`)
The encapsulated UDP packet arrives at the residential edge gateway firewall, initiating the hardware handoff sequence:
1. **Perimeter Layer Filtering**: The perimeter router discards all unauthenticated inbound traffic, exposing only a single forwarded port boundary: **`51820/udp`**. Inbound payloads hitting this port are forwarded directly to the physical NAS IP interface (`192.168.1.110`).
2. **Containerized Ingress Capture**: Inside the Docker runtime layer, the `wg-easy` container monitors the host's physical network interface card (NIC) binding via mapped daemon parameters: `51820:51820/udp`.
3. **Kernel-Level Packet Forwarding**: `wg-easy` validates the client's public key cryptographic signature and decrypts the underlying payload. The host Linux kernel, hardened via the runtime configuration flag `net.ipv4.ip_forward=1`, bridges the decoupled network spaces and safely switches the packet onto internal virtual Docker networks.

### Stage 3: Domain Resolution Hijacking (`blocky`)
To communicate with the target web application, the client browser must translate the domain `music.home.lab` into a routable IPv4 address:
1. **Local DNS Interception**: Remote WireGuard peers automatically query `10.8.0.1` (`WG_DEFAULT_DNS`), while local Wi-Fi clients query `192.168.1.110:53` (or local `/etc/hosts` overrides).
2. **Split-Horizon Rewrite & Sinkhole**: **Blocky** intercepts `*.home.lab` queries and immediately returns the internal TerraMaster NAS IP (`192.168.1.110`) without ever leaking internal hostnames to external DNS resolvers. All non-local queries are filtered against ad/tracker blocklists and forwarded upstream over encrypted DNS-over-HTTPS (Quad9 / Cloudflare).

### Stage 4: Layer 7 TLS 1.3 Routing & Middleware Chain (`traefik`)
Once the client resolves `192.168.1.110`, it initiates an HTTPS connection to port **`8443`** (any HTTP traffic on port `8080` is permanently redirected via `301` to `8443`):
1. **TLS 1.3 Termination & Host Evaluation**: **Traefik v3** terminates TLS using the read-only mounted certificate for `*.home.lab` (`/etc/letsencrypt/live/npm-1`), enforcing `minVersion: VersionTLS13` and `sniStrict: true` (`modern@file`), and matches the incoming `Host: music.home.lab` router label discovered via `socket-proxy`.
2. **Global Entrypoint Middlewares (`request-id@file` → `secure-headers@file`)**:
   * **Correlation ID Assignment**: The offline local `request-id` plugin preserves any client-supplied `X-Request-ID` header (useful for manual `curl` or DevTools debugging) or generates a unique 32-character UUID without outbound network calls, echoing it back in response headers.
   * **Security Header Injection**: Injects `Strict-Transport-Security` (1 year, `includeSubDomains`, `preload`), `X-Frame-Options: SAMEORIGIN`, `X-Content-Type-Options: nosniff`, `Referrer-Policy`, and `Permissions-Policy`.
3. **Structured JSON Access Logging & Redaction**: Every request is written to `/dev/stdout` in single-line JSON (`--accesslog.format=json`). Sensitive headers (`Authorization`, `Cookie`) are dropped by default (`defaultmode=drop`), while `X-Request-ID` and `User-Agent` are retained (`keep`) for automatic ingestion by Grafana Alloy.

### Stage 5: ForwardAuth Verification & Micro-Segmented Session Lookup (`authelia` + `redis`)
Before proxying traffic to any protected application, Traefik executes the router's `authelia@file` middleware:
1. **Internal Auth Sub-Request**: Traefik sends an internal HTTP `GET` to `http://authelia:9091/api/authz/forward-auth` over the isolated **`authelia-internal`** network, forwarding `X-Forwarded-*`, `Cookie`, and `X-Request-ID`.
2. **Micro-Segmented Session Validation**: Authelia inspects the `authelia_session` cookie and queries `authelia-redis:6379` across **`authelia-internal`** (`internal: true`)—ensuring session tokens are never reachable from the shared `proxy` network.
3. **Policy Enforcement**:
   * **Unauthenticated (`HTTP 401` / `302`)**: Authelia rejects the check and triggers a redirect to `https://auth.home.lab:8443/?rd=<target_url>`, prompting for username, Argon2id password, and 2FA (TOTP or WebAuthn Passkey).
   * **Authenticated (`HTTP 200`)**: Authelia returns `200 OK` populated with `Remote-User`, `Remote-Groups`, `Remote-Name`, and `Remote-Email` response headers.

### Stage 6: Internal Proxy Pass, Single Sign-On & Read-Only Media Delivery (`navidrome`)
With authorization confirmed, Traefik completes the final internal hop:
1. **Zero-Direct-Exposure Backend Routing**: Traefik forwards the request over the `proxy` bridge network to `http://navidrome:4533`. Because Navidrome exposes zero host ports on the NAS, direct LAN/VPN traffic cannot bypass Authelia.
2. **Header-Based Single Sign-On**: Navidrome verifies that the incoming request originates from a trusted RFC1918 Docker bridge subnet (`ND_EXTAUTH_TRUSTEDSOURCES`) and automatically authenticates the matching user account from the `Remote-User` header (`ND_EXTAUTH_USERHEADER`).
3. **Read-Only Media Streaming**: Navidrome reads audio files from `/Volume1/homes/carthy_k/songs` mounted as `:ro` inside a `read_only: true` root filesystem container and streams the response back through Traefik and WireGuard with `X-Request-ID` and security headers attached.

---

## 🔭 Observability & End-to-End Request Tracing

To troubleshoot multi-hop requests across the ingress, identity, and application layers without causing continuous write wear on NAS storage arrays, the observability stack runs a hybrid metrics-and-ephemeral-logs pipeline:

* **Time-Series Metrics (`prometheus` → `grafana`)**: Scrapes service health, Traefik's internal `:8082/metrics` endpoint (over `monitoring-net`), and Blocky's `:4000/metrics` endpoint into persistent TSDB storage on `/Volume1/DockerAppsData/prometheus/data` to evaluate multi-window SLO burn rates and trigger mobile alerts.
* **Zero-Disk-Wear Log Aggregation (`socket-proxy` → `alloy` → `loki` → `grafana`)**:
  1. **Regex-Filtered Container Discovery**: **Grafana Alloy** queries `http://socket-proxy:2375` (`wollomatic/socket-proxy`) over the internal-only `socket-proxy-net` bridge network—eliminating direct `/var/run/docker.sock` mounts while restricting API access to `HEAD /_ping` and read-only `GET` discovery endpoints (`containers/json`, `networks`, `events`, `version`).
  2. **Direct File Tailing & JSON Unwrapping**: Using container IDs resolved via `discovery.docker`, Alloy tails JSON `stdout`/`stderr` files directly from TerraMaster's `/Volume1/@apps/DockerEngine/DockerData/containers` (`:ro`) via `loki.source.file` (`tail_from_end = true`) and unwraps Docker's log envelope with `stage.docker {}`.
  3. **Age Filtering (`<12h`)**: A `loki.process` drop stage discards any historical container log entries older than 12 hours before transmission, preventing `HTTP 400` out-of-order/old-sample rejections during container restarts.
  4. **Ephemeral RAM Storage**: **Grafana Loki** stores indexed log chunks inside a `256M` `tmpfs` RAM mount (`/loki`) with a 12-hour compactor retention policy (`retention_period: 12h`), keeping total memory overhead under ~500 MB while ensuring zero disk writes.
  5. **3-Hop Correlation**: Querying `{container=~"traefik|authelia|navidrome"} |= "<X-Request-ID>"` in Grafana Explore reconstructs the exact timeline of any request across Traefik, Authelia, and Navidrome.

---

## 🔔 Outbound Alerting & Mobile Push Delivery (`grafana-ntfy` → `ntfy`)

To eliminate external SMTP relays, third-party cloud push dependencies, and `@gmail.com` DMARC spam filtering, infrastructure alerts are delivered entirely within the WireGuard perimeter via a decoupled webhook-and-WebSocket pipeline:

### Stage 1: Alert Rule Evaluation & Webhook Dispatch (`prometheus` / `loki` → `grafana`)
1. **Metric & Log Threshold Evaluation**: **Grafana** continuously evaluates alert rules against **Prometheus** time-series queries and **Loki** log streams over the internal `monitoring_default` network.
2. **Alertmanager Webhook Trigger**: When a condition remains breached past its pending window, Grafana's internal Alertmanager dispatches an HTTP `POST` containing the full alert state JSON payload to `http://grafana-ntfy:8080` across the shared `proxy` bridge network.

### Stage 2: Payload Translation & Least-Privilege Authentication (`grafana-ntfy`)
1. **Alertmanager JSON Parsing**: **`academo/grafana-ntfy`** (running with a `read_only: true` root filesystem and `cap_drop: [ALL]`) strips nested Alertmanager metadata and extracts human-readable alert titles, status (`firing` / `resolved`), summary annotations, and status emojis.
2. **Isolated Internal Forwarding**: The bridge forwards a formatted HTTP `POST` to `http://ntfy/grafana-alerts` over the dedicated **`ntfy-internal`** bridge network—keeping internal alert publishing traffic isolated from `proxy`.
3. **RAM-Injected Service Credentials (`CL-0020`)**: At container boot, a lightweight shell wrapper extracts `NTFY_PASSWORD` from the SOPS-decrypted `/run/secrets/ntfy_password` RAM mount into process memory and `exec`s `/usr/local/bin/grafana-ntfy` as PID 1, authenticating via HTTP Basic Auth as the non-admin `grafana-bot` service account.

### Stage 3: Zero-Trust ACL Enforcement & SQLite Offline Queue (`ntfy`)
1. **Default-Deny & Topic ACL Validation**: **`binwiederhier/ntfy`** enforces `NTFY_AUTH_DEFAULT_ACCESS=deny-all` backed by `/Volume1/DockerAppsData/ntfy/data/user.db`. It verifies that `grafana-bot` holds `write-only` permission on the `grafana-alerts` topic while blocking any read or administrative actions.
2. **Persistent Offline Caching**: Accepted messages are written to `/Volume1/DockerAppsData/ntfy/cache/cache.db` (included in Restic backups), ensuring alerts triggered while mobile devices are disconnected from WireGuard are retained and delivered upon reconnection.

### Stage 4: Persistent WebSocket Stream & Encrypted Tunnel Delivery (`traefik` → `wg-easy` → `iPhone`)
1. **Authelia ForwardAuth Exception**: Mobile `ntfy` clients subscribe to `https://ntfy.home.lab:8443` over WireGuard via **Blocky DNS** (`192.168.1.110`) and **Traefik v3** (which natively proxies HTTP/1.1 WebSocket upgrades out of the box). Because native mobile push clients authenticate via HTTP Basic/Bearer headers and cannot complete interactive web SSO redirects, `authelia@file` is omitted from `ntfy`'s router middleware labels in favor of `ntfy`'s native user ACLs (`carthy_k`).
2. **Real-Time Push Frame Delivery**: Upon caching an alert, `ntfy` immediately emits the notification frame over the open WebSocket stream (`101 Switching Protocols`) through Traefik and `wg-easy` (`51820/udp`), triggering an instant native push notification on the subscribed mobile device.
