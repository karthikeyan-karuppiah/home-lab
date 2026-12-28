# Local `request-id` Middleware Plugin for Traefik v3

## Overview
Think of **`X-Request-ID`** as a **package tracking number** stamped onto every single browser click the instant it enters your TerraMaster NAS.

When you open an app like Grafana (`https://karthikeyan-home-lab.com`), that single click triggers multiple containers in less than a second (Traefik → Authelia → Grafana). Without a shared tracking ID, your logs look like a pile of anonymous receipts with no way to connect which Traefik log line belongs to which Authelia or Grafana error.

This local Traefik middleware replicates Nginx's `$trace_id` / `$request_id` correlation behavior for Traefik v3:
1. **Preserves Existing IDs (`override: false`):** Keeps an incoming `X-Request-ID` header if sent by an upstream proxy or trusted client.
2. **Generates UUIDv4 Fallback:** Creates a cryptographically random 36-character UUIDv4 (`crypto/rand`) when no `X-Request-ID` header is present.
3. **Propagates End-to-End (`addToResponse: true`):** Injects `X-Request-ID` onto the upstream request (for Authelia, backend apps, and Traefik JSON access logs) and pre-writes it onto the HTTP response headers—ensuring correlation IDs are returned even when ForwardAuth short-circuits with a `302` redirect.

---

## Why a Zero-Dependency Local Plugin Was Chosen
* **Read-Only Root Filesystem (`read_only: true`):** Traefik runs with an immutable root filesystem and no outbound plugin downloads at boot. Bundling under `./plugins-local` allows Traefik's Yaegi Go interpreter to load the middleware completely offline.
* **No External Dependencies:** Uses only Go's standard library (`context`, `crypto/rand`, `fmt`, `net/http`), eliminating supply-chain risk and avoiding `vendor/` bloat.
* **Header Pre-Write Ordering:** Calling `rw.Header().Set()` *before* `m.next.ServeHTTP()` guarantees the `X-Request-ID` response header is captured before downstream middlewares (such as `authelia@file` ForwardAuth) flush headers.

---

## End-to-End Request & Middleware Sequence

```mermaid
sequenceDiagram
    autonumber
    actor Client as Browser / Client
    participant Web as Traefik :8080 (web)
    participant WebSec as Traefik :8443 (websecure)
    participant ReqID as request-id@file (Local Plugin)
    participant SecHdr as secure-headers@file
    participant Authelia as authelia@file (ForwardAuth)
    participant Backend as Backend App (Grafana / Dashboard)

    Client->>Web: HTTP GET http://karthikeyan-home-lab.com
    Web-->>Client: 301 Moved Permanently (Location: https://...)

    Client->>WebSec: HTTPS GET (TLS 1.3 modern@file)
    WebSec->>ReqID: Invoke Global EntryPoint Middleware #1
    alt X-Request-ID missing
        ReqID->>ReqID: Generate UUIDv4 via crypto/rand
    else X-Request-ID present
        ReqID->>ReqID: Preserve existing ID (override: false)
    end
    ReqID->>ReqID: Pre-set X-Request-ID on HTTP ResponseWriter
    ReqID->>SecHdr: Forward request with X-Request-ID

    SecHdr->>SecHdr: Queue HSTS, X-Content-Type-Options, Referrer-Policy
    SecHdr->>Authelia: Forward request to Router Middleware (authelia@file)

    Authelia->>Auth: GET http://authelia:9091/api/authz/forward-auth
    alt Unauthenticated Session
        Auth-->>Client: 302 Found (Redirect to Authelia Portal + X-Request-ID + Security Headers)
    else Authenticated Session (200 OK)
        Auth->>Backend: Forward request + X-Request-ID + Remote-User/Groups headers
        Backend-->>WebSec: 200 OK Response
        WebSec-->>Client: 200 OK + X-Request-ID + Security Headers
    end
```

---

## How the 3 Configuration Files Fit Together

Your `request-id` setup spans three files inside `apps/tnas/infrastructure/network/traefik/`:

### 1. `docker-compose.yml` (Registers & Attaches Globally)
* **Mounts the local folder read-only:** `./plugins-local:/plugins-local:ro`
* **Registers the module offline:** `--experimental.localPlugins.request-id.moduleName=https://github.com`
* **Attaches it first on `websecure`:** `--entryPoints.websecure.http.middlewares=request-id@file,secure-headers@file` *(ensuring every HTTPS route gets a tracking ID automatically).*

### 2. `config/dynamic.yml` (Configures Middleware Behavior)
```yaml
http:
  middlewares:
    request-id:
      plugin:
        request-id:
          headerName: "X-Request-ID"  # Header name written on requests & responses
          override: false             # Keep existing ID if client/proxy already sent one
          addToResponse: true         # Return the ID in HTTP response headers to browser
```

### 3. `plugins-local/src/https://github.com` (Plugin Source)
* **`.traefik.yml`:** Plugin manifest required by Traefik's Yaegi interpreter.
* **`go.mod`:** Declares module `https://github.com`.
* **`requestid.go`:** Implements `ServeHTTP` to read, generate, and pre-write the `X-Request-ID` header.

---

## How to Verify It in Action

### 1. Check Response Headers via `curl`
```bash
curl -kI https://karthikeyan-home-lab.com
```
Look for `x-request-id` alongside your security headers:
```http
HTTP/2 302
location: https://karthikeyan-home-lab.com...
strict-transport-security: max-age=63072000; includeSubDomains; preload
x-request-id: 7c9e6679-7425-40de-944b-e07fc1f90ae7
```

### 2. Correlate Logs in Grafana / Loki
Because `docker-compose.yml` sets `--accesslog.fields.headers.names.X-Request-ID=keep`, every access log entry scraped by Grafana Alloy includes `request_X-Request-Id` so you can trace any single request across Traefik, Authelia, and backend services.
