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
                └──► [ Reverse Proxy: NPM ]      ──► Evaluates L7 Host Header (*.home.lab) & Injects $trace_id
                                │
                                ▼
                       [ Authelia ]              ──► Authentication + 2FA Gatekeeper
                                │
                                ▼ (only if authenticated + Remote-User header)
                       [ Target Backends ] (e.g., Navidrome Media Engine)
```

### Key Isolation Mechanics
1. **Perimeter Minimization**: The internet edge firewall drops all inbound protocol payloads except for authenticated WireGuard UDP packets hitting port `51820`.
2. **Name Resolution Interception**: Once attached to the tunnel subnet (or configured via local DNS), client traffic routes name evaluation through **Blocky**. This intercepts tracking domains and resolves `*.home.lab` locally while proxying external lookups upstream via strict DNS-over-HTTPS (DoH).
3. **Layer 7 Routing & Single Sign-On Consolidation**: Downstream application containers map local boundaries exclusively to internal Docker networks with zero direct host ports exposed. Access to individual services is managed by **Nginx Proxy Manager**, which evaluates host headers (e.g., `music.home.lab:8443`), attaches an `X-Request-ID` (`$trace_id`) correlation header, enforces 2FA through **Authelia**, and passes authenticated `Remote-User` identity headers to backends.
4. **Control Plane & Docker Socket Isolation (`wollomatic/socket-proxy`)**: Infrastructure consumers requiring container awareness (such as **Grafana Alloy** and the planned **Traefik v3** ingress) are prohibited from mounting `/var/run/docker.sock` directly—even with `:ro` permissions, which fail to restrict POSIX `send()` calls over Unix domain sockets. Instead, read-only metadata discovery routes over an isolated `socket-proxy` bridge network (`internal: true`) to `wollomatic/socket-proxy:2375`, which enforces client DNS/IP allowlisting (`-allowfrom=alloy`) and strict `GET`-only regular expression filtering (blocking `/archive`, `/exec`, `/logs`, and all write verbs).

---

## 💾 Storage Boundaries & Core State Consistency

To enforce container statelessness and guarantee zero configuration drift, storage volumes follow strict boundary constraints:

* **Persistent Volatile State (`/Volume1/DockerAppsData`)**: Read-Write (`rw`) mounts allocated strictly for local runtime SQLite databases, Redis session snapshots, cryptographic peer keys, and Prometheus/Grafana state.
* **Ephemeral Telemetry Buffer (`/loki` `tmpfs`)**: A `256M` in-memory `tmpfs` mount allocated to Grafana Loki with a 12-hour compactor retention window so live container logs never cause disk I/O wear or bloat on `/Volume1`.
* **Immutable Media State (`/Volume1/homes/carthy_k/songs`)**: Mounted strictly with **Read-Only (`:ro`) permissions** to the media subsystem. This ensures that application software exploits cannot corrupt, rewrite, or wipe raw media libraries on the physical filesystem arrays.
* **Read-Only Container Log Tail (`/Volume1/@apps/DockerEngine/DockerData/containers`)**: Mounted strictly **Read-Only (`:ro`)** from TerraMaster TOS's custom Docker data root into **Grafana Alloy**. Paired with `wollomatic/socket-proxy` for metadata discovery, Alloy tails container JSON `stdout`/`stderr` files directly from disk via `loki.source.file`, avoiding long-lived HTTP log streaming over the Docker Engine API.

---

## 🗺️ Low-Level Packet Journey Mapping

```mermaid
sequenceDiagram
    autonumber
    actor iPhone as 📱 iPhone Client<br/>(10.8.0.2 over 5G)
    participant Router as 🌐 Edge Router<br/>(WAN :51820/udp)
    participant WG as 🔒 wg-easy<br/>(Host :51820/udp)
    participant Blocky as 🛡️ Blocky DNS<br/>(Host :53/udp)
    participant NPM as 🔀 Nginx Proxy Manager<br/>(Host :8443 / proxy net)
    participant Auth as 🪪 Authelia<br/>(proxy + internal net)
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
        Note over iPhone,NPM: Stage 4: Layer 7 TLS Routing & Trace ID Assignment
        iPhone->>NPM: HTTPS GET https://home.lab
        NPM->>NPM: Match L7 Host rule & assign X-Request-ID ($trace_id)
    end

    rect rgb(59, 7, 100)
        Note over NPM,Redis: Stage 5: ForwardAuth Verification & Micro-Segmented Session Lookup
        NPM->>Auth: Sub-request: GET http://authelia:9091/api/authz/auth-request (X-Request-ID)
        Auth->>Redis: Lookup session cookie over authelia-internal (:6379)
        Redis-->>Auth: Session valid + 2FA verified
        Auth-->>NPM: 200 OK (Headers: Remote-User, Remote-Groups)
    end

    rect rgb(69, 26, 3)
        Note over NPM,Navi: Stage 6: Internal Proxy Pass, SSO & Read-Only Media Delivery
        NPM->>Navi: Proxy over "proxy" bridge → http://navidrome:4533 (Remote-User, X-Request-ID)
        Navi->>Navi: Validate ND_EXTAUTH_TRUSTEDSOURCES & read :ro /music volume
        Navi-->>NPM: Audio stream response
        NPM-->>iPhone: Encrypted HTTPS response (+ X-Request-ID) via WireGuard
    end
```

```text
[ iOS Client (Mobile Data) ]
  │ (Targeting: https://home.lab)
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
[ Stage 4: Layer 7 Host Header Routing ] ──► Captured by Nginx Proxy Manager
  │                                           ↳ Assigns/preserves X-Request-ID (\$trace_id)
  ▼ (Forward Authentication Request)
[ Stage 5: Identity Verification ]       ──► Authelia validates session via authelia-internal Redis
  │                                           ↳ Returns 200 OK or redirects to auth.home.lab:8443
  ▼ (Only if Authelia approves)
[ Stage 6: Target Workload Execution ]   ──► Processed by Navidrome Engine (SSO via Remote-User)
                                              ↳ Pulls media assets via Read-Only (:ro) volumes
```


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

### Stage 4: Layer 7 TLS Routing & Request Tracing (`nginx-proxy-manager`)
Once the client resolves `192.168.1.110`, it initiates an HTTPS connection to port **`8443`**:
1. **TLS Termination & Host Evaluation**: **Nginx Proxy Manager** terminates TLS using the local certificate for `*.home.lab` and matches the incoming `Host: music.home.lab` header.
2. **Correlation ID Assignment (`$trace_id`)**: Via the Git-tracked `/data/nginx/custom/http_top.conf` map directive, NPM preserves any client-supplied `X-Request-ID` header (useful for manual `curl` or DevTools debugging) or generates a unique 32-character hexadecimal `$request_id`.
3. **Structured JSON Access Logging**: Every request is written to `/dev/stdout` in single-line JSON (`log_format json_trace`) containing `request_id`, `host`, `uri`, `status`, `upstream_status`, and `request_time` for automatic ingestion by Grafana Alloy.

### Stage 5: ForwardAuth Verification & Micro-Segmented Session Lookup (`authelia` + `redis`)
Before proxying traffic to any protected application, NPM pauses the request and queries Authelia's authorization endpoint:
1. **Internal Auth Sub-Request**: NPM sends an internal HTTP `GET` to `http://authelia:9091/api/authz/auth-request` over the shared `proxy` bridge network, forwarding `X-Original-URL`, `X-Forwarded-*`, and `X-Request-ID`.
2. **Micro-Segmented Session Validation**: Authelia inspects the `authelia_session` cookie and queries `authelia-redis:6379` across the isolated **`authelia-internal`** (`internal: true`) network—ensuring session tokens are never reachable from the shared `proxy` network.
3. **Policy Enforcement**:
   * **Unauthenticated (`HTTP 401`)**: NPM intercepts the `401` and issues an `HTTP 302` redirect to `https://home.lab<target_url>`, prompting for username, Argon2id password, and 2FA (TOTP or WebAuthn Passkey).
   * **Authenticated (`HTTP 200`)**: Authelia returns `200 OK` populated with `Remote-User`, `Remote-Groups`, `Remote-Name`, and `Remote-Email` response headers.

### Stage 6: Internal Proxy Pass, Single Sign-On & Read-Only Media Delivery (`navidrome`)
With authorization confirmed, NPM completes the final internal hop:
1. **Zero-Direct-Exposure Backend Routing**: NPM forwards the request over the `proxy` bridge network to `http://navidrome:4533`. Because Navidrome exposes zero host ports on the NAS, direct LAN/VPN traffic cannot bypass Authelia.
2. **Header-Based Single Sign-On**: Navidrome verifies that the incoming request originates from a trusted RFC1918 Docker bridge subnet (`ND_EXTAUTH_TRUSTEDSOURCES`) and automatically authenticates the matching user account from the `Remote-User` header (`ND_EXTAUTH_USERHEADER`).
3. **Read-Only Media Streaming**: Navidrome reads audio files from `/Volume1/homes/carthy_k/songs` mounted as `:ro` inside a `read_only: true` root filesystem container and streams the response back through NPM and WireGuard with `X-Request-ID` attached to the response headers.

---

## 🔭 Observability & End-to-End Request Tracing

To troubleshoot multi-hop requests across the ingress, identity, and application layers without causing continuous write wear on NAS storage arrays, the observability stack runs a hybrid metrics-and-ephemeral-logs pipeline:

* **Time-Series Metrics (`prometheus` → `grafana`)**: Scrapes service health and DNS telemetry (such as Blocky's `:4000/metrics` endpoint) into persistent TSDB storage on `/Volume1/DockerAppsData/prometheus/data` to evaluate multi-window SLO burn rates and trigger mobile alerts.
* **Zero-Disk-Wear Log Aggregation (`socket-proxy` → `alloy` → `loki` → `grafana`)**:
  1. **Regex-Filtered Container Discovery**: **Grafana Alloy** queries `http://socket-proxy:2375` (`wollomatic/socket-proxy`) over the internal-only `socket-proxy` bridge network—eliminating direct `/var/run/docker.sock` mounts while restricting API access to `HEAD /_ping` and read-only `GET` discovery endpoints (`containers/json`, `networks`, `events`, `version`).
  2. **Direct File Tailing & JSON Unwrapping**: Using container IDs resolved via `discovery.docker`, Alloy tails JSON `stdout`/`stderr` files directly from TerraMaster's `/Volume1/@apps/DockerEngine/DockerData/containers` (`:ro`) via `loki.source.file` (`tail_from_end = true`) and unwraps Docker's log envelope with `stage.docker {}`.
  3. **Age Filtering (`<12h`)**: A `loki.process` drop stage discards any historical container log entries older than 12 hours before transmission, preventing `HTTP 400` out-of-order/old-sample rejections during container restarts.
  4. **Ephemeral RAM Storage**: **Grafana Loki** stores indexed log chunks inside a `256M` `tmpfs` RAM mount (`/loki`) with a 12-hour compactor retention policy (`retention_period: 12h`), keeping total memory overhead under ~500 MB while ensuring zero disk writes.
  5. **3-Hop Correlation**: Querying `{container=~"nginx-proxy-manager|authelia|navidrome"} |= "<X-Request-ID>"` in Grafana Explore reconstructs the exact timeline of any request across NPM, Authelia, and Navidrome.
