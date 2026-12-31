# NPM to Traefik App Migration Checklist

**Component:** `apps/tnas/infrastructure/network/traefik`  
**Related Docs:** [Edge Ingress Hardening](../security/traefik-edge-hardening.md), [ADR-004 (Reverse Proxy)](../adr/004-traefik-over-nginx-proxy-manager.md)

Use this runbook whenever migrating a service from Nginx Proxy Manager (NPM) to Traefik (`v3.8.3`).

---

## Quick Migration & Pre-Cutover Checklist

- [ ] Attach container to the `proxy` Docker network (and pin `traefik.docker.network=proxy` if multi-network).
- [ ] Configure `Host()` rule using `*.karthikeyan-home-lab.com` and attach to `websecure`.
- [ ] Assign a single middleware chain (`authelia-chain@file` or `authelia-strict-chain@file`)—or standalone `secure-headers-*@file` if the app uses mobile apps / built-in auth.
- [ ] Test WebSockets and large file uploads in a real browser after switching.
- [ ] Verify `acme.json` permissions (`65534:65534`, `chmod 600`), unset `ACME_CA_SERVER`, and pre-warm the production wildcard cert before repointing DNS/port-forwards.
- [ ] Verify the route passes CI checks (`C1`–`C8`) without warnings.

---

## 1. Router-Level Framing Headers (`DENY` vs. `SAMEORIGIN`)

### What are Framing Headers (`DENY` vs. `SAMEORIGIN`)?

When a browser loads your website, a security header called `X-Frame-Options` tells the browser whether your app is allowed to be embedded inside an `<iframe>` (a window-within-a-window) on another website. This prevents **clickjacking**, a trick where a malicious site hides your app invisibly over a fake button to trick you into clicking things.

You have two Traefik middlewares defined in your file provider (`@file`) to handle this:

* **`secure-headers-strict@file` (`DENY`)**: Tells the browser, *"Never allow this app to be loaded inside an iframe anywhere, not even on its own domain."* Use this for sensitive or admin apps (like Authelia, Traefik Dashboard, Vaultwarden, or Prometheus).
* **`secure-headers@file` (`SAMEORIGIN`)**: Tells the browser, *"Allow this app to embed itself inside an iframe, as long as it's on the exact same domain."* Apps like **Grafana**, **Uptime Kuma**, **Immich**, or **Home Assistant** use internal iframes to render dashboards, status badges, or previews. Using `DENY` on them causes parts of their interface to show up blank or broken.

---

### Where We Removed the Global Setting

In `apps/tnas/infrastructure/network/traefik/docker-compose.yml` (under the `websecure` entrypoint flags), we originally tested chaining both middlewares globally:

```yaml
# Before (caused CI check C2 to fail):
- "--entryPoints.websecure.http.middlewares=request-id@file,secure-headers@file"

# After (current state):
- "--entryPoints.websecure.http.middlewares=request-id@file"
```

---

### Why We Removed It (The Middleware "Onion" Unwinding Order)

Traefik executes middlewares like nested layers of an onion—**Entrypoint middlewares wrap Router middlewares on the outside**:

1. **Incoming Request (Outside -> Inside):**
   `Client` -> `Entrypoint (request-id@file, secure-headers@file)` -> `Router (secure-headers-strict@file)` -> `Backend (Authelia)`
2. **Outgoing Response (Inside -> Outside):**
   `Backend (Authelia)` -> `Router (sets X-Frame-Options: DENY)` -> `Entrypoint (overwrites with X-Frame-Options: SAMEORIGIN)` -> `Client`

Because entrypoint middlewares are the outermost wrapper, they run **last** on the outgoing response. When `secure-headers@file` (`SAMEORIGIN`) was attached to `websecure`, it ran after Authelia's router middleware (`secure-headers-strict@file`) and silently overwrote `DENY` with `SAMEORIGIN`—causing **CI check `C2`** (*Missing `X-Frame-Options: DENY` from `secure-headers-strict` middleware!*) to fail.

```mermaid
sequenceDiagram
    autonumber
    participant Browser
    participant WebSecure as Entrypoint: websecure<br/>(Outermost Onion Layer)
    participant Router as App Router: Authelia<br/>(Inner Onion Layer)
    participant App as Backend Container

    Note over Browser,App: ❌ BEFORE (secure-headers@file on websecure)
    Browser->>WebSecure: HTTPS Request
    WebSecure->>Router: Forward Request
    Router->>App: Proxy to App
    App-->>Router: App Response
    Router-->>WebSecure: 1. Sets X-Frame-Options: DENY
    WebSecure-->>Browser: 2. Unwinds & Overwrites with SAMEORIGIN (CI C2 Fails!)

    Note over Browser,App: ✅ AFTER (Only request-id@file on websecure)
    Browser->>WebSecure: HTTPS Request
    WebSecure->>Router: Forward Request
    Router->>App: Proxy to App
    App-->>Router: App Response
    Router-->>WebSecure: 1. Sets X-Frame-Options: DENY
    WebSecure-->>Browser: 2. Adds X-Request-ID only (DENY stays intact!)
```

---

## 2. Reusable 1-Label Middleware Chains (`config/dynamic.yml`)

Instead of manually typing two middlewares (`secure-headers-*` + `authelia`) on every migrated container, we bundle them into **two reusable "combo" chains** in `apps/tnas/infrastructure/network/traefik/config/dynamic.yml`:

```yaml
http:
  middlewares:
    # Standard apps (SAMEORIGIN + 2FA)
    authelia-chain:
      chain:
        middlewares:
          - secure-headers@file
          - authelia@file

    # High-security / Admin apps (DENY + 2FA)
    authelia-strict-chain:
      chain:
        middlewares:
          - secure-headers-strict@file
          - authelia@file
```

### Why the Order Inside `chain.middlewares` Matters

Traefik enters a chain left-to-right and exits right-to-left. Placing `secure-headers*@file` **before** `authelia@file` ensures that even when an unauthenticated user is blocked and `authelia@file` immediately short-circuits with a `302 Redirect`, the redirect response still unwinds outward through `secure-headers*@file` and gets full framing protection (required by **CI check `C3`**):

```mermaid
sequenceDiagram
    autonumber
    participant Browser
    participant Headers as 1st in Chain:<br/>secure-headers-strict@file
    participant Auth as 2nd in Chain:<br/>authelia@file
    participant App as Protected App

    Browser->>Headers: Unauthenticated Request
    Headers->>Auth: Forward Request
    Note over Auth,App: User not logged in! Auth short-circuits (never reaches App)
    Auth-->>Headers: Returns 302 Redirect to Login
    Headers-->>Browser: Stamps X-Frame-Options: DENY onto 302 Redirect!
```
---

## 3. Decision Guide & Copy-Paste Docker Labels

When migrating a service from NPM, pick **one** option based on whether the app uses internal iframes and whether it needs Authelia 2FA:

```mermaid
flowchart LR
    Start(["Migrating App from NPM"]) --> Auth{"Needs Authelia<br/>2FA Protection?"}
    Auth -->|"Yes (Most Apps)"| Frame1{"Embeds internal<br/>iframes?"}
    Frame1 -->|"No (Admin / Sensitive)"| StrictChain["Use authelia-strict-chain@file<br/>(DENY + Authelia)"]
    Frame1 -->|"Yes (Grafana, Uptime Kuma)"| StdChain["Use authelia-chain@file<br/>(SAMEORIGIN + Authelia)"]

    Auth -->|"No (Built-in Auth / Mobile Apps)"| Frame2{"Embeds internal<br/>iframes?"}
    Frame2 -->|"No (e.g., Vaultwarden)"| StrictOnly["Use secure-headers-strict@file<br/>(DENY only)"]
    Frame2 -->|"Yes (e.g., Immich, Home Assistant)"| StdOnly["Use secure-headers@file<br/>(SAMEORIGIN only)"]
```

| App Category | Examples | Docker Middleware Label | What It Applies |
| :--- | :--- | :--- | :--- |
| **Protected + Embeddable Apps** (Default) | Grafana, Uptime Kuma | `authelia-chain@file` | `SAMEORIGIN` framing + Authelia 2FA |
| **Protected + Sensitive Admin Apps** | Traefik Dashboard, Prometheus | `authelia-strict-chain@file` | `DENY` framing + Authelia 2FA |
| **Self-Authenticated Sensitive Apps** | Vaultwarden, Authelia | `secure-headers-strict@file` | `DENY` framing only (no ForwardAuth) |
| **Self-Authenticated Embeddable Apps** | Home Assistant, Immich | `secure-headers@file` | `SAMEORIGIN` framing only (no ForwardAuth) |

### Copy-Paste `docker-compose.yml` Label Example

```yaml
    labels:
      - "traefik.enable=true"
      - "traefik.docker.network=proxy"
      - "traefik.http.routers.myapp.rule=Host(`https://karthikeyan-home-lab.com`)"
      - "traefik.http.routers.myapp.entrypoints=websecure"
      - "traefik.http.routers.myapp.tls=true"
      # Pick ONE middleware/chain below:
      - "traefik.http.routers.myapp.middlewares=authelia-chain@file"
      # - "traefik.http.routers.myapp.middlewares=authelia-strict-chain@file"
      - "traefik.http.services.myapp.loadbalancer.server.port=8080"
```

> **Tip:** If you attach `authelia-strict-chain@file` to a newly migrated app and notice blank boxes or browser console errors mentioning `X-Frame-Options`, switch the label to `authelia-chain@file`.

---

## 4. Per-App WebSockets & Large Uploads (NPM Toggles vs. Traefik Defaults)

### How NPM and Traefik Differ

In Nginx Proxy Manager (NPM), you had to manually configure two common settings per Proxy Host. In Traefik (`v3.8.3`), both are handled automatically out of the box—with a few app-specific edge cases:

1. **WebSockets Support (Live Updates):**
   * **NPM:** Required turning on the **"Websockets Support"** toggle switch so live dashboards (Home Assistant, Uptime Kuma, Vaultwarden) wouldn't freeze.
   * **Traefik:** **Works automatically** with zero labels required.
   * **The Catch:** Strict apps like **Home Assistant** or **Nextcloud** reject WebSocket or login requests unless they trust the proxy sending `X-Forwarded-Proto: https`. If they block connections, add Traefik's Docker `proxy` subnet to the app's own `trusted_proxies` setting.

2. **Large File Uploads (`client_max_body_size`):**
   * **NPM:** Blocked uploads larger than **1 MB** unless you manually added `client_max_body_size 0;` in the Advanced tab.
   * **Traefik:** **Allows unlimited upload sizes by default** (streams uploads directly without a size cap).
   * **The Catch:** For huge uploads (like 4K videos in **Immich** or backups in **Nextcloud**), slow connections can hit proxy timeouts or buffering limits—failing at 99% with `502 Bad Gateway` or `504 Gateway Timeout`.

---

### Post-Migration Browser Verification Workflow

Do not add buffering or WebSocket overrides upfront. Follow a **"Migrate -> Test in Browser -> Tune Only If Needed"** loop:

```mermaid
flowchart LR
    Start(["App Switched to Traefik"]) --> Browser["Test in Real Browser"]
    Browser --> WS{"Do live updates /<br/>WebSockets work?"}
    WS -->|"No (400 / Disconnected)"| Trust["Add Traefik 'proxy' subnet<br/>to app's trusted_proxies"]
    WS -->|"Yes"| Upload{"Do large uploads<br/>(>500 MB) finish?"}
    Trust --> Upload
    Upload -->|"No (502 / 504 Timeout)"| Tune["Add custom buffering /<br/>timeout serversTransport"]
    Upload -->|"Yes"| Done(["✅ Migration Verified"])
    Tune --> Done
```

| Symptom in Browser | Likely Cause | Fix |
| :--- | :--- | :--- |
| Live status doesn't update without manual refresh (`F12` -> Network -> `WS` fails) | App ignores `X-Forwarded-Proto: https` from an untrusted proxy IP | Add Traefik's Docker `proxy` network CIDR to the app's `trusted_proxies` config (e.g., Home Assistant `configuration.yaml`). |
| Large upload (>500 MB) fails near the end with `502` or `504` | Backend timeout or memory buffering limit exceeded | Attach a `buffering` middleware (`maxRequestBodyBytes: 0`) or custom `serversTransport` timeout to that router. |

### Optional: Custom Buffering / Timeout Snippet (`config/dynamic.yml`)

Only define and attach this if an app like **Immich** or **Nextcloud** hits upload limits or timeouts during testing:

```yaml
http:
  middlewares:
    large-upload:
      buffering:
        maxRequestBodyBytes: 0       # Unlimited request size
        memRequestBodyBytes: 2097152 # Buffer up to 2MB in RAM, stream the rest to disk

  serversTransports:
    long-timeout:
      forwardingTimeouts:
        dialTimeout: "30s"
        responseHeaderTimeout: "600s" # 10 minutes for slow large-file processing
```
---

## 5. Production Let's Encrypt Cutover & Rate-Limit Safety

### Staging vs. Production Certificates (`ACME_CA_SERVER`)

* **CI Environment (Staging):** GitHub Actions runs against `https://letsencrypt.org` so automated tests can request certificates repeatedly without hitting Let's Encrypt's strict production rate limits (5 duplicate certificates per week). Staging certificates are **untrusted by real browsers**.
* **TNAS Production (`192.168.1.110`):** Before starting Traefik on your NAS, ensure `ACME_CA_SERVER` is **unset** (Traefik defaults to Production) or explicitly set to `https://letsencrypt.org`. Leaving it on Staging will trigger browser certificate warnings across every service.

---

### Zero-Downtime Cutover Sequence

Because Traefik acquires your `*.karthikeyan-home-lab.com` wildcard certificate via **Cloudflare DNS-01** (API TXT record verification), it does not need external ports `80`/`443` forwarded yet. Always pre-warm the certificate on `8080`/`8443` **while NPM is still handling live traffic**, and flip DNS/port-forwards only after the certificate is verified on disk:

```mermaid
sequenceDiagram
    autonumber
    participant Admin as You (TNAS 192.168.1.110)
    participant Traefik as Traefik (:8080 / :8443)
    participant CF as Cloudflare DNS &<br/>Let's Encrypt Prod
    participant Router as Router Port-Forwards &<br/>Local DNS (NPM :80/:443)

    Note over Admin,Router: Phase 1: Pre-Warm Certificate (NPM Still Serving Live Traffic)
    Admin->>Traefik: 1. Verify ACME_CA_SERVER is unset, start Traefik
    Traefik->>CF: 2. Solve DNS-01 TXT challenge for *.karthikeyan-home-lab.com
    CF-->>Traefik: 3. Issue Production Wildcard Cert -> saved to acme.json
    Admin->>Traefik: 4. Verify TLS 1.3 + Prod Cert on 192.168.1.110:8443

    Note over Admin,Router: Phase 2: Instant Zero-Downtime Cutover
    Admin->>Router: 5. Repoint Router (80->8080, 443->8443) & Local DNS to Traefik
    Router-->>Traefik: 6. Live traffic switches over with valid HTTPS already cached!
```

---

### Cutover Verification Commands

Run these checks against `192.168.1.110:8443` **before** repointing your router or local DNS away from NPM:

1. **Confirm Production Issuer (Not `(STAGING)`):**
   ```bash
   openssl s_client -connect 192.168.1.110:8443 -servername https://karthikeyan-home-lab.com -tls1_3 </dev/null 2>/dev/null | openssl x509 -noout -issuer -dates
   ```
   *Expected output:* `issuer=C = US, O = Let's Encrypt, CN = R10` (or `R11`/`E5`/`E6` — **never** `(STAGING)`).

2. **Confirm End-to-End HTTPS & Security Headers:**
   ```bash
   curl -I --resolve https://karthikeyan-home-lab.com:192.168.1.110 https://karthikeyan-home-lab.com
   ```
   *Expected output:* `HTTP/2 200` with `x-frame-options: DENY` and `strict-transport-security`.

3. **Switch Live Traffic:**
   * Update router port-forwards: External `80` -> `192.168.1.110:8080` and External `443` -> `192.168.1.110:8443`.
   * Update local DNS rewrites (`*.karthikeyan-home-lab.com`) to point to Traefik.

---

## 6. Six Critical Pre-Cutover Traps to Verify

Before flipping your router and local DNS from NPM (`80`/`443`) to Traefik (`8080`/`8443`), double-check these six edge cases specific to your hardened TNAS setup:

### 1. Local LAN DNS Ports (`8080` / `8443` vs. `80` / `443`)
* **The Trap:** DNS only translates a domain name (`https://karthikeyan-home-lab.com`) to an IP address (`192.168.1.110`)—it **cannot** specify a port. When you type `https://karthikeyan-home-lab.com` on your home Wi-Fi, your browser connects to **`192.168.1.110:443`**, not `:8443`.
* **What to check:** Ensure you have a plan for internal LAN traffic: either enable **NAT Hairpinning / NAT Reflection** on your router so internal requests hit your `80->8080` and `443->8443` port forwards, or forward LAN `:443` to `:8443` on TNAS once NPM is stopped.

### 2. Multi-Network Containers (`traefik.docker.network=proxy`)
* **The Trap:** If a container (like Grafana, Vaultwarden, or Nextcloud) is attached to **more than one Docker network** (e.g., `proxy` *and* `observability_default` or a database network), Traefik can pick the wrong internal IP—causing intermittent `502 Bad Gateway` errors.
* **What to check:** Always add `- "traefik.docker.network=proxy"` to multi-network containers.

### 3. `acme.json` File Permissions (`600` & UID `65534`)
* **The Trap:** Traefik runs as unprivileged user `65534:65534` (`nobody`) with `read_only: true`. If the mounted `acme.json` file on your TNAS host has `644` permissions or is owned by `root`, Traefik will refuse to save certificates to it.
* **What to check:** Before starting Traefik on TNAS, run:
  ```bash
  touch acme.json && chown 65534:65534 acme.json && chmod 600 acme.json
  ```

### 4. HSTS `preload` & `includeSubDomains` Lock-In
* **The Trap:** Your `secure-headers` policy enforces `Strict-Transport-Security: max-age=31536000; includeSubDomains; preload`. Once your browser visits *any* `*.karthikeyan-home-lab.com` URL over Traefik, it caches that rule for **1 full year** and blocks plain HTTP (`http://`) on *every* subdomain.
* **What to check:** Test your cutover in a **Private / Incognito window** first, and confirm every active subdomain supports valid HTTPS before opening in your daily browser.

### 5. Mobile Apps & API Clients vs. Authelia ForwardAuth (`authelia-chain@file`)
* **The Trap:** Native mobile apps and API clients (**Immich mobile app**, **Home Assistant app**, **Vaultwarden browser extensions**, webhooks) cannot complete a browser `302` 2FA redirect and will fail to sync if put behind `authelia-chain@file`.
* **What to check:** Use standalone `secure-headers@file` or `secure-headers-strict@file` (headers only, no ForwardAuth) for apps with native mobile clients and built-in login screens.

### 6. Old TLS 1.2 Clients & IoT Devices (`VersionTLS13` Only)
* **The Trap:** Your Traefik config strictly enforces **TLS 1.3 only** (`minVersion: "VersionTLS13"`) and rejects TLS 1.2.
* **What to check:** Modern phones, browsers, and PCs all support TLS 1.3, but if older smart-home hardware (ESP8266/ESP32 sensors, legacy IP cameras) connects to Home Assistant over HTTPS, verify they support TLS 1.3 or keep them on local LAN HTTP/MQTT.

| Check | Command / Action | Prevents |
| :--- | :--- | :--- |
| **1. LAN `:443` Routing** | Verify NAT Hairpinning or LAN `:443 -> :8443` forwarding | Wi-Fi devices hitting TNAS's native web UI instead of Traefik |
| **2. Docker Network Pin** | Add `traefik.docker.network=proxy` to multi-network apps | Intermittent `502 Bad Gateway` errors |
| **3. `acme.json` Owner** | `chown 65534:65534 acme.json && chmod 600 acme.json` | Permission denied errors when saving Let's Encrypt certs |
| **4. Incognito Test First** | Test cutover in an Incognito window before normal browser | 1-year HSTS `includeSubDomains` lock-in on unmigrated subdomains |
| **5. Mobile App Routes** | Keep Immich / Home Assistant / Vaultwarden off `authelia-chain@file` | Broken mobile app sync due to 2FA `302` redirects |
| **6. Legacy IoT TLS** | Verify external IoT webhooks support TLS 1.3 | Failed TLS handshakes (`VersionTLS13` strict policy) |
---

## 7. TNAS App-by-App Migration Tracker

Based on the running stacks on TNAS (`192.168.1.110`), every exposed container currently lives on an isolated stack subnet (`172.18.x`–`172.31.x`). Each service below must join the shared `proxy` network **and** set `traefik.docker.network=proxy`.

### A. Services to Expose via Traefik (`websecure`)

| Service | Current Stack & IP | Middleware / Chain to Attach | Why This Choice & Network Notes | Status |
| :--- | :--- | :--- | :--- | :--- |
| **`authelia`** (`v4.39`) | `authelia` (`172.29.0.3`) | `secure-headers-strict@file` (`DENY`) | Core 2FA portal—must never be framed or wrapped in ForwardAuth itself. | [x] |
| **`grafana`** (`grafana-oss`) | `observability` (`172.26.0.6`) | `authelia-chain@file` (`SAMEORIGIN` + 2FA) | Uses internal iframes for panels + Authelia SSO. Must keep `observability` network to reach `loki`/`prometheus`. | [ ] |
| **`prometheus`** | `observability` (`172.26.0.4`) | `authelia-strict-chain@file` (`DENY` + 2FA) | Admin metrics UI with no built-in login. Must keep `observability` network to scrape exporters. | [ ] |
| **`wg-easy`** (`v15`) | `wireguard` (`172.28.0.2`) | `authelia-strict-chain@file` (`DENY` + 2FA) | Protects WireGuard web UI with 2FA. **Keep `51820:51820/udp` published directly on host.** | [ ] |
| **`navidrome`** (`0.64.2`) | `navidrome` (`172.28.0.4`) | `secure-headers-strict@file` (`DENY` only) | Uses native mobile Subsonic apps that break behind Authelia `302` redirects. | [ ] |
| **`ntfy`** (`v2.38.4`) | `ntfy` (`172.31.0.3`) | `secure-headers-strict@file` (`DENY` only) | Mobile push clients & `grafana-ntfy` (`172.31.0.2`) break behind browser 2FA redirects. | [ ] |
| **`doco-cd`** (`0.86.0`) *(Optional)* | `dococd` (`172.18.0.2:9120`) | `secure-headers-strict@file` (`DENY` only) | Expose on port `9120` **only if** GitHub sends external webhooks; keep internal if using Git polling. | [ ] |

---

### B. Internal-Only Containers (Keep Off `proxy` Network)

* **Infrastructure & Proxy:** `socket-proxy` (`172.30.0.3`), `authelia-redis` (`172.29.0.2`), `nginx-proxy-manager` (`172.28.0.6`, currently occupying `8080:80` and `8443:443`—stop before starting Traefik on those ports).
* **Observability & Alerting Backends:** `alloy` (`172.26.0.5`), `loki` (`172.26.0.2`), `blackbox-exporter` (`172.26.0.3`), `grafana-ntfy` (`172.31.0.2`), `docker-event-watcher` (`172.28.0.5`).
* **DNS & Scheduled Jobs:** `blocky` (`172.20.0.2`, keep `53:53` published directly on host), `renovate` (`exited - code 0`).
