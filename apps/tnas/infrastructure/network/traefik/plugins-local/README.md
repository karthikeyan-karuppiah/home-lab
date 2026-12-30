# Local `request-id` Middleware Plugin for Traefik v3

## Overview
Think of **`X-Request-ID`** as a **package tracking number** stamped onto every single browser click the instant it enters your TerraMaster NAS.

When you open an app like Grafana (`https://karthikeyan-home-lab.com`), that single click triggers multiple containers in less than a second (Traefik -> Authelia -> Grafana). Without a shared tracking ID, your logs look like a pile of anonymous receipts with no way to connect which Traefik log line belongs to which Authelia or Grafana error.

This local Traefik middleware replicates Nginx's `$trace_id` / `$request_id` correlation behavior for Traefik v3:
1. **Preserves Existing IDs (`override: false`):** Keeps an incoming `X-Request-ID` header if sent by an upstream proxy or trusted client.
2. **Generates UUIDv4 Fallback:** Creates a cryptographically random 36-character UUIDv4 (`crypto/rand`) when no `X-Request-ID` header is present.
3. **Propagates End-to-End (`addToResponse: true`):** Injects `X-Request-ID` onto the upstream request (for Authelia, backend apps, and Traefik JSON access logs) and pre-writes it onto the HTTP response headers—ensuring correlation IDs are returned even when ForwardAuth short-circuits with a `302` redirect.

---

## How Traefik Executes This Plugin via Yaegi (short for Yet Another Elegant Go Interpreter)

Normally, Go is a ahead-of-time compiled language—a running Go binary cannot dynamically load external `.go` files at runtime without recompiling the entire binary or loading fragile C-shared `.so` libraries.

Traefik solves this by embedding **[Yaegi](https://github.com/traefik/yaegi)**—an official, pure-Go interpreter developed by the **[Traefik](https://traefik.io/blog/yaegi-v2-traefik-plugins-that-behave-like-compiled-go)** team—directly inside the `traefik` binary:

1. **In-Memory Compilation at Boot:** When Traefik starts with `--experimental.localPlugins.request-id`, Yaegi reads `.traefik.yml`, `go.mod`, and `requestid.go` from the read-only `/plugins-local` mount, parses the Abstract Syntax Tree (AST), and compiles the middleware into executable bytecode **entirely in RAM**.
2. **Zero Disk Writes (`read_only: true` Compatible):** Because Yaegi interprets Go source code in memory without invoking `go build` or writing temporary artifacts to `/tmp` or `/usr`, it works natively inside a hardened `read_only: true`, `cap_drop: [ALL]` container with no Go compiler toolchain installed.
3. **Standard-Library Sandboxing:** Yaegi exposes a curated, sandboxed subset of Go's standard library (`context`, `crypto/rand`, `fmt`, `net/http`) to plugins while blocking dangerous packages (such as `os/exec`, `syscall`, or `unsafe`), isolating plugin execution from the host container runtime.
4. **Why Built-In Middlewares Differ:** Native Traefik middlewares (`headers:`, `forwardAuth:`, `chain:`) are compiled directly into the Traefik binary, so they require only YAML parameters in `config/dynamic.yml`. Only custom logic missing from Traefik's core—like `request-id` UUID generation with `override: false`—uses `plugin:` and Yaegi.

---

## Why a Zero-Dependency Local Plugin Was Chosen
* **Offline & Air-Gapped Boot:** Bundling under `./plugins-local` eliminates outbound network calls to Traefik's Plugin Catalog (`plugins.traefik.io`) during container startup.
* **Zero External Dependencies:** Uses only Go's standard library (`context`, `crypto/rand`, `fmt`, `net/http`), eliminating supply-chain risk and avoiding `vendor/` bloat.
* **Header Pre-Write Ordering:** Calling `rw.Header().Set()` *before* `m.next.ServeHTTP()` guarantees the `X-Request-ID` response header is captured before downstream middlewares (such as `authelia@file` ForwardAuth) flush headers.

---

## End-to-End Request & Middleware Sequence

```mermaid
sequenceDiagram
    autonumber
    actor Client as Browser / Client
    participant Web as Traefik :8080 (web)
    participant WebSec as Traefik :8443 (websecure)
    participant ReqID as request-id@file (Yaegi Plugin)
    participant Authelia as authelia@file (ForwardAuth)
    participant SecHdr as secure-headers*@file (Router)
    participant Backend as Backend App (Grafana / Dashboard)

    Client->>Web: HTTP GET http://karthikeyan-home-lab.com
    Web-->>Client: 301 Moved Permanently (Location: https://...)

    Client->>WebSec: HTTPS GET (TLS 1.3 + PQ Hybrid + sniStrict)
    WebSec->>ReqID: Invoke Global EntryPoint Middleware (request-id@file)
    alt X-Request-ID missing
        ReqID->>ReqID: Generate UUIDv4 via crypto/rand
    else X-Request-ID present
        ReqID->>ReqID: Preserve existing ID (override: false)
    end
    ReqID->>ReqID: Pre-set X-Request-ID on HTTP ResponseWriter
    ReqID->>Authelia: Forward request with X-Request-ID to Router Middlewares

    Authelia->>Auth: GET http://authelia:9091/api/authz/forward-auth
    alt Unauthenticated Session
        Auth-->>SecHdr: 302 Redirect to Authelia Portal
        SecHdr-->>Client: 302 Found + X-Request-ID + Router Framing/CSP Headers
    else Authenticated Session (200 OK)
        Auth->>Backend: Forward request + X-Request-ID + Remote-User/Groups headers
        Backend-->>SecHdr: 200 OK Response
        SecHdr-->>Client: 200 OK + X-Request-ID + HSTS & Security Headers
    end
```

---

## How the 3 Configuration Files Fit Together

Your `request-id` setup spans three files inside `apps/tnas/infrastructure/network/traefik/`:

### 1. `docker-compose.yml` (Registers & Attaches Globally)
* **Mounts the local folder read-only:** `./plugins-local:/plugins-local:ro`
* **Registers the module offline:** `--experimental.localPlugins.request-id.moduleName=https://github.com` *(match your `go.mod` module path)*
* **Attaches it on `websecure`:** `--entryPoints.websecure.http.middlewares=request-id@file` *(ensuring every HTTPS route gets a tracking ID without entrypoint response unwinding overwriting router-specific `X-Frame-Options: DENY` headers).*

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

### 3. `plugins-local/src/...` (Plugin Source)
* **`.traefik.yml`:** Plugin manifest (`displayName`, `type: middleware`, `import`, `summary`) required by Traefik's Yaegi interpreter.
* **`go.mod`:** Declares the Go module path matching `--experimental.localPlugins.request-id.moduleName`.
* **`requestid.go`:** Implements `ServeHTTP` to read, generate, and pre-write the `X-Request-ID` header.

---

## How to Verify It in Action

### 1. Check Response Headers via `curl`
```bash
curl -kI -H "X-Request-ID: trace-verify-001" https://karthikeyan-home-lab.com
```
Look for `x-request-id` alongside your security headers:
```http
HTTP/2 200
strict-transport-security: max-age=31536000; includeSubDomains; preload
x-frame-options: DENY
x-request-id: trace-verify-001
```

### 2. Correlate Logs in Grafana / Loki
Because `docker-compose.yml` sets `--accesslog.fields.headers.names.X-Request-ID=keep`, every access log entry scraped by Grafana Alloy includes `request_X-Request-Id` so you can trace any single request across Traefik, Authelia, and backend services.
