# Traefik v3 Edge Ingress, Routing & Security Architecture Guide (ADR-004)

**Infrastructure Stack:** TerraMaster NAS (`192.168.1.110`) • WireGuard (`wg-easy`) • Blocky DNS • Traefik `v3.4.0` (`8080`/`8443`/`8082`) • Docker Socket Proxy (`ADR-007`) • Authelia `v4.39` (`authelia:9091`) • Prometheus Metrics • Doco-CD + SOPS GitOps

---

## 1. End-to-End Request, Middleware & Routing Flow

When you access a protected homelab service such as Navidrome (`https://music.karthikeyan-home-lab.com:8443`) or the Traefik Dashboard (`https://traefik.home.lab:8443`) from your phone over WireGuard VPN, every packet traverses a strict sequence of entrypoints, dynamic middlewares, ForwardAuth checks, and isolated Docker networks:

```mermaid
sequenceDiagram
    autonumber
    actor User as iPhone / Android Browser
    participant WG as WireGuard + Blocky DNS<br/>(192.168.1.110:53)
    participant T_HTTP as Traefik HTTP Entrypoint<br/>(web :8080)
    participant T_HTTPS as Traefik HTTPS Entrypoint<br/>(websecure :8443 / TLS 1.3)
    participant MW as Middleware Chain<br/>(request-id -> secure-headers -> authelia)
    participant Auth as Authelia<br/>(authelia:9091)
    participant Backend as Backend Service<br/>(Navidrome :4533 / api@internal)

    Note over User,WG: Phase 1 - VPN & Split-Horizon DNS Resolution
    User->>WG: Connect VPN & resolve *.karthikeyan-home-lab.com
    WG-->>User: Returns 192.168.1.110

    Note over User,T_HTTP: Phase 2 - HTTP to HTTPS Permanent Upgrade (Optional)
    User->>T_HTTP: GET http://music.karthikeyan-home-lab.com:8080
    T_HTTP-->>User: 301 Permanent Redirect -> https://...:8443

    Note over User,MW: Phase 3 - TLS 1.3 Handshake & Global Entrypoint Middlewares
    User->>T_HTTPS: GET https://music.karthikeyan-home-lab.com:8443 (Cookie: authelia_session)
    Note right of T_HTTPS: Enforces TLS 1.3 + sniStrict: true<br/>using NPM Let's Encrypt wildcard cert
    T_HTTPS->>MW: Execute entrypoint middleware chain
    MW->>MW: 1. request-id@file: Preserve or generate 32-char X-Request-ID
    MW->>MW: 2. secure-headers@file: Inject HSTS, SAMEORIGIN, nosniff, Permissions-Policy

    Note over MW,Auth: Phase 4 - Router-Level ForwardAuth Subrequest (ADR-005)
    MW->>Auth: GET http://authelia:9091/api/authz/forward-auth<br/>(Forwards Cookie, X-Request-ID, X-Forwarded-*)
    alt Invalid or Missing Session
        Auth-->>MW: 401 / 302 Redirect -> https://auth.karthikeyan-home-lab.com:8443/?rd=...
        MW-->>User: 302 Redirect + X-Request-ID + Security Headers
    else Valid 2FA Session in Redis
        Auth-->>MW: 200 OK + Remote-User / Remote-Groups / Remote-Email / Remote-Name
        MW->>Backend: Proxy request over 'proxy' network with identity & X-Request-ID headers
        Backend-->>T_HTTPS: Application response
        T_HTTPS-->>User: 200 OK + X-Request-ID + Security Headers
    end
```

### Step-by-Step Lifecycle

1. **VPN & Split-Horizon DNS Resolution:** WireGuard routes mobile or remote traffic to your TerraMaster NAS (`192.168.1.110`) and configures **Blocky DNS** as the resolver, mapping `*.karthikeyan-home-lab.com` and `*.home.lab` to `192.168.1.110`.
2. **HTTP → HTTPS Upgrade (`web :8080`):** Any cleartext HTTP request hitting port `8080` is immediately intercepted by the `web` entrypoint and upgraded via a permanent `HTTP 301` redirect to `websecure` (`:8443`).
3. **TLS 1.3 Termination (`websecure :8443`):**
   * Traefik enforces `modern@file` TLS options (`minVersion: VersionTLS13`, `sniStrict: true`). Any client attempting TLS 1.2 or connecting without a matching SNI hostname is dropped at the handshake layer.
   * Certificates are mounted strictly read-only (`:ro`) from your existing Let's Encrypt store (`/Volume1/DockerAppsData/nginx-proxy/letsencrypt/live/npm-1`).
4. **Global Entrypoint Middleware Chain:** Before evaluating individual service routers, `websecure` executes two middlewares on every HTTPS request:
   * **`request-id@file` (Local Go Plugin):** Inspects incoming headers for `X-Request-ID`. If present, it preserves the existing correlation ID; if absent, it generates a fresh 32-character UUID without making outbound network calls. It attaches `X-Request-ID` to both upstream requests and client responses for end-to-end log correlation (`$trace_id` parity).
   * **`secure-headers@file`:** Injects browser hardening headers (`Strict-Transport-Security` for 1 year with `includeSubDomains` and `preload`, `X-Frame-Options: SAMEORIGIN`, `X-Content-Type-Options: nosniff`, `Referrer-Policy`, and a restrictive `Permissions-Policy`).
5. **Router Evaluation & Authelia ForwardAuth (`authelia@file`):**
   * Traefik discovers backend containers dynamically via the **Docker Socket Proxy** (`tcp://socket-proxy:2375`) using `exposedByDefault=false` (requiring explicit `traefik.enable=true` labels).
   * Protected routers attach `authelia@file`, which sends an internal subrequest over `authelia-internal` to `http://authelia:9091/api/authz/forward-auth`.
   * On `200 OK`, Authelia returns verified identity headers (`Remote-User`, `Remote-Groups`, `Remote-Email`, `Remote-Name`), and Traefik forwards the request to the target container over the `proxy` network.

---

## 2. Container Security & Micro-Segmentation Architecture

Traefik is deployed with defense-in-depth hardening (`apps/tnas/infrastructure/network/traefik/docker-compose.yml`) so a compromise of the edge proxy cannot escalate to the TerraMaster host or unrelated containers:

| Security Control | Configuration | Architectural Purpose |
| :--- | :--- | :--- |
| **Rootless Execution** | `user: "65534:65534"` (`nobody`) | Eliminates root privileges inside the container; ports `8080`/`8443` avoid `NET_BIND_SERVICE`. |
| **Immutable Rootfs** | `read_only: true` + `tmpfs: /tmp` (`noexec,nosuid,nodev`) | Prevents attackers from writing malicious binaries or modifying container files at runtime. |
| **Capability & Escalation Drop** | `cap_drop: [ALL]` + `no-new-privileges:true` | Strips all Linux kernel capabilities and blocks `setuid`/`setgid` privilege escalation. |
| **Docker Socket Isolation** | `tcp://socket-proxy:2375` (`ADR-007`) | Prevents raw `/var/run/docker.sock` mounting; restricts Traefik to read-only container metadata. |
| **Offline Local Plugin** | `./plugins-local:/plugins-local:ro` | Bundles the `request-id` Go plugin locally so Traefik never downloads code from GitHub at boot. |
| **Resource Quotas** | `limits: 256M RAM / 0.50 CPU` | Protects the NAS host from memory exhaustion or runaway CPU loops under traffic spikes. |

### Network Micro-Segmentation Matrix

Traefik acts as a controlled bridge across four distinct Docker networks, ensuring backend applications cannot reach the Docker Socket Proxy, Authelia's Redis store, or internal metrics endpoints:

```mermaid
graph LR
    Client["WireGuard Client<br/>(192.168.1.110:8443)"] --> Traefik["Traefik v3.4.0<br/>(UID 65534 / Read-Only)"]

    subgraph Isolated Docker Networks
        Traefik ---|proxy| Apps["Backend Apps<br/>(Navidrome, Dashboards)"]
        Traefik ---|authelia-internal| Authelia["Authelia v4.39<br/>(authelia:9091)"]
        Traefik ---|socket-proxy-net| SocketProxy["Docker Socket Proxy<br/>(socket-proxy:2375)"]
        Traefik ---|monitoring-net| Prometheus["Prometheus Scraper<br/>(:8082 /metrics & /ping)"]
    end

    Authelia ---|authelia-internal| Redis["Redis 7 Session Store<br/>(authelia-redis:6379)"]
```

| Network Name | Mode | Attached Services | Security Boundary |
| :--- | :--- | :--- | :--- |
| **`proxy`** | Managed (`bridge`) | Traefik, Backend Apps | Standard ingress routing network (`traefik.docker.network=proxy`). |
| **`authelia-internal`** | `external: true` | Traefik, Authelia, Redis | Isolates ForwardAuth subrequests and session lookups from general apps. |
| **`socket-proxy-net`** | `external: true` | Traefik, Socket Proxy | Restricts Docker API container discovery strictly to Traefik. |
| **`monitoring-net`** | `external: true` | Traefik, Prometheus | Exposes internal `:8082` `/metrics` and `/ping` without publishing host ports. |

---

## 3. Configuration Structure & GitOps Layout

All Traefik configuration files live declaratively in Git and deploy via **Doco-CD**:

```text
apps/tnas/infrastructure/network/traefik/
├── docker-compose.yml          # Hardened container definition, entrypoints, CLI flags & networks
├── config/
│   └── dynamic.yml             # Hot-reloaded middlewares (request-id, authelia, headers) & TLS 1.3
└── plugins-local/
    └── src/
        └── github.com/
            └── <owner>/<repo>/ # Pre-bundled X-Request-ID Go plugin & .traefik.yml manifest
```

### Key Configuration Mechanisms

1. **Hot-Reloadable File Provider (`--providers.file.watch=true`):**
   * The `./config` directory is mounted read-only at `/etc/traefik/dynamic:ro` (rather than mounting a single file or Docker `config:`). Mounting the parent directory ensures `fsnotify` detects atomic file replacements during GitOps syncs and hot-reloads middlewares or TLS certificates without restarting Traefik.
2. **Structured JSON Access Logging & PII Redaction:**
   * `--accesslog.fields.headers.defaultmode=drop` strips sensitive headers (`Authorization`, `Cookie`) from JSON logs by default.
   * Only `X-Request-ID` and `User-Agent` are explicitly retained (`keep`), allowing you to trace a single request across Traefik, Authelia, and backend logs using its correlation ID without leaking session tokens.
3. **Internal Observability & Healthcheck (`:8082`):**
   * Prometheus metrics (`--metrics.prometheus=true` with entrypoint and service labels) and the CLI healthcheck endpoint (`--ping=true --ping.entryPoint=metrics`) share an unpublished internal entrypoint on port `8082`, accessible only over `monitoring-net` or via `docker exec`.

---

## 4. Onboarding a New Service Behind Traefik + Authelia

To expose a new container on your TerraMaster NAS with automatic TLS 1.3, `X-Request-ID` tracing, security headers, and Authelia 2FA protection, attach it to the `proxy` network and add these labels:

```yaml
services:
  my-app:
    image: example/my-app:latest
    networks:
      - proxy
    labels:
      # 1. Opt-in to Traefik discovery (exposedByDefault=false)
      - "traefik.enable=true"
      - "traefik.docker.network=proxy"

      # 2. Route matching & HTTPS entrypoint (inherits request-id & secure-headers)
      - "traefik.http.routers.my-app.rule=Host(`app.karthikeyan-home-lab.com`)"
      - "traefik.http.routers.my-app.entrypoints=websecure"

      # 3. Enforce Authelia ForwardAuth SSO (ADR-005)
      - "traefik.http.routers.my-app.middlewares=authelia@file"

      # 4. Target container internal port
      - "traefik.http.services.my-app.loadbalancer.server.port=8080"

      # 5. Optional: Homelab inventory metadata
      - "docs.group=Media & Applications"
      - "docs.name=My App"
      - "docs.url=https://app.karthikeyan-home-lab.com:8443"

networks:
  proxy:
    external: true
```

> **Note for Strict Admin Panels:** If an application never needs to render inside an iframe, chain the strict header override on that router:
> `traefik.http.routers.my-app.middlewares=secure-headers-strict@file,authelia@file`
