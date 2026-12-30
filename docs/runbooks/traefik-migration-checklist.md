# NPM to Traefik App Migration Checklist

**Component:** `apps/tnas/infrastructure/network/traefik`  
**Related Docs:** [Edge Ingress Hardening](../security/traefik-edge-hardening.md), [ADR-004 (Reverse Proxy)](../adr/004-traefik-over-nginx-proxy-manager.md)

Use this runbook whenever migrating a service from Nginx Proxy Manager (NPM) to Traefik (`v3.8.3`).

---

## Quick Migration Checklist

- [ ] Attach container to the `proxy` Docker network.
- [ ] Configure `Host()` rule using `*.karthikeyan-home-lab.com` and attach to `websecure`.
- [ ] Assign a single middleware chain (`authelia-chain@file` or `authelia-strict-chain@file`)—or standalone `secure-headers-*@file` if the app handles its own auth.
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
    Frame1 -->|"Yes (Grafana, Immich, Kuma)"| StdChain["Use authelia-chain@file<br/>(SAMEORIGIN + Authelia)"]

    Auth -->|"No (Built-in Auth / Public)"| Frame2{"Embeds internal<br/>iframes?"}
    Frame2 -->|"No (e.g., Vaultwarden)"| StrictOnly["Use secure-headers-strict@file<br/>(DENY only)"]
    Frame2 -->|"Yes (e.g., Home Assistant)"| StdOnly["Use secure-headers@file<br/>(SAMEORIGIN only)"]
```

| App Category | Examples | Docker Middleware Label | What It Applies |
| :--- | :--- | :--- | :--- |
| **Protected + Embeddable Apps** (Default) | Grafana, Uptime Kuma, Immich | `authelia-chain@file` | `SAMEORIGIN` framing + Authelia 2FA |
| **Protected + Sensitive Admin Apps** | Traefik Dashboard, Prometheus | `authelia-strict-chain@file` | `DENY` framing + Authelia 2FA |
| **Self-Authenticated Sensitive Apps** | Vaultwarden, Authelia | `secure-headers-strict@file` | `DENY` framing only (no ForwardAuth) |
| **Self-Authenticated Embeddable Apps** | Home Assistant | `secure-headers@file` | `SAMEORIGIN` framing only (no ForwardAuth) |

### Copy-Paste `docker-compose.yml` Label Example

```yaml
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.myapp.rule=Host(`https://karthikeyan-home-lab.com`)"
      - "traefik.http.routers.myapp.entrypoints=websecure"
      - "traefik.http.routers.myapp.tls=true"
      # Pick ONE chain below:
      - "traefik.http.routers.myapp.middlewares=authelia-chain@file"
      # - "traefik.http.routers.myapp.middlewares=authelia-strict-chain@file"
      - "traefik.http.services.myapp.loadbalancer.server.port=8080"
```

> **Tip:** If you attach `authelia-strict-chain@file` to a newly migrated app and notice blank boxes or browser console errors mentioning `X-Frame-Options`, switch the label to `authelia-chain@file`.
