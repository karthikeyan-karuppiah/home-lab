# Edge Ingress Hardening & Zero-Trust Verification Case Study (Traefik v3.8.3)

**Status:** Verified & Enforced in CI  
**Component:** `apps/tnas/infrastructure/network/traefik`  
**Related ADRs:** ADR-004 (Reverse Proxy & Observability), ADR-007 (Docker Socket Proxy Isolation)  

---

## 1. Executive Summary

This case study documents how the home-lab edge ingress proxy (`traefik:v3.8.3`) was hardened to enforce fail-closed cryptography, zero-trust forward authentication, HTTP smuggling defenses, and deterministic CI verification (`C1`–`C8`).

Rather than relying on default proxy behavior or manual checks, every security invariant is codified in static CLI flags (`docker-compose.yml`), dynamic file definitions (`config/dynamic.yml`), and automated GitHub Actions probes (`.github/workflows/smoke-test.yaml`).

---

## 2. Threat Model & Attack Vectors Mitigated

1. **Harvest Now, Decrypt Later (HNDL) & Downgrade Attacks:** Prevented by restricting TLS exclusively to `VersionTLS13` and requiring post-quantum hybrid key exchanges (`X25519MLKEM768`, `SecP256r1MLKEM768`, `SecP384r1MLKEM1024`).
2. **SNI Fallback & Certificate Leakage:** Prevented by overriding Traefik's built-in `default` TLS profile with `sniStrict: true` and enabling `--core.strictTLSOptions=true` so conflicting host rules fail closed.
3. **Header-Aliasing Spoofing:** Backends (WSGI, CGI, PHP, Nginx) normalize non-alphanumeric header characters to underscores (`X_Auth_User` and `X.Auth.User` become `HTTP_X_AUTH_USER`), whereas Go canonicalizes only dashes. Enforcing `aliasHeadersStrategy=reject` across all entrypoints blocks aliased headers with `400 Bad Request`.
4. **Authentication Bypass & Memory Exhaustion:** Protected routes pass through Authelia ForwardAuth (`authelia@file`) with `maxResponseBodySize: 1048576` (1 MB cap) and strict cookie/authorization header redaction in JSON access logs.
5. **Path Traversal & Internal API Exposure:** Dot-segment traversal (`/public/../dashboard/`, `/%2e%2e/dashboard/`) and internal API endpoints (`/api/rawdata`) are intercepted before reaching internal services.
6. **Container Breakout & Credential Exposure:** Traefik runs pinned by SHA-256 digest as unprivileged UID `65534:65534` (`nobody`), `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges: true`, isolated networks, and Docker Secrets for the Cloudflare DNS-01 token.

---

## 3. Container & Network Isolation Architecture

- **Immutable Runtime:** Root filesystem is mounted read-only with an in-memory `noexec,nosuid,nodev` `/tmp` (64 MB) and strict CPU (`0.50`) and memory (`256M`) limits.
- **In-Memory Yaegi Plugin Sandboxing:** Custom correlation ID logic (`request-id@file`) runs via Traefik's embedded **Yaegi** Go interpreter (`--experimental.localPlugins.request-id`), which parses and executes `.go` source files from `/plugins-local` directly in RAM—requiring zero compiler toolchains or disk writes on the `read_only: true` root filesystem.
- **Explicit LAN Binding:** Ports `8080` (HTTP) and `8443` (HTTPS) bind strictly to `192.168.1.110` instead of `0.0.0.0`.
- **Internal Control Plane:** Port `8082` (`metrics` entrypoint) serves Prometheus metrics and `/ping` healthchecks exclusively on internal Docker networks without host port publication.
- **Segmented Networks:** Traffic is partitioned across four bridge networks: `proxy` (backend apps), `authelia_authelia-internal` (auth checks), `socket-proxy` (filtered Docker metadata over `tcp://socket-proxy:2375`), and `observability_default` (metrics scraping).
---

## 4. Cryptographic & HTTP Edge Controls

### 4.1 Static Entrypoint & Core Hardening (`docker-compose.yml`)

| Flag | Value | Security Purpose |
| :--- | :--- | :--- |
| `--core.strictTLSOptions` | `true` | Fails closed (disables conflicting routers) instead of falling back to default TLS options. |
| `--entryPoints.web.http.aliasHeadersStrategy` | `reject` | Drops HTTP/1.1 requests with aliased headers (`X_Auth_User`, `X.Auth.User`) with `400`. |
| `--entryPoints.websecure.http.aliasHeadersStrategy` | `reject` | Blocks header-aliasing smuggling on HTTPS connections before routing. |
| `--entryPoints.metrics.http.aliasHeadersStrategy` | `reject` | Enforces identical header canonicalization rules on the internal metrics/ping plane. |
| `--entryPoints.websecure.http.middlewares` | `request-id@file` | Injects or preserves `X-Request-ID` correlation UUIDs globally without overriding per-router headers. |
| `--accesslog.fields.headers.defaultmode` | `drop` | Redacts `Authorization`, `Cookie`, and `Set-Cookie` values from structured JSON access logs. |

### 4.2 Dynamic TLS & Middleware Policies (`config/dynamic.yml`)

```yaml
http:
  middlewares:
    authelia:
      forwardAuth:
        address: "http://authelia:9091/api/authz/forward-auth"
        maxResponseBodySize: 1048576
        trustForwardHeader: true

tls:
  options:
    default:
      minVersion: "VersionTLS13"
      sniStrict: true
      curvePreferences:
        - "X25519MLKEM768"
        - "SecP256r1MLKEM768"
        - "SecP384r1MLKEM1024"
    modern:
      minVersion: "VersionTLS13"
      sniStrict: true
      curvePreferences:
        - "X25519MLKEM768"
        - "SecP256r1MLKEM768"
        - "SecP384r1MLKEM1024"
```

---

## 5. Empirical Engineering Findings from CI Testing

Iterative verification against live Traefik v3.8.3 containers uncovered three subtle reverse-proxy behaviors that are documented here to prevent future regressions:

1. **Middleware Response Unwinding Order (`SAMEORIGIN` vs. `DENY`):**
   - *Symptom:* Attaching `secure-headers@file` (`X-Frame-Options: SAMEORIGIN`) to `--entryPoints.websecure.http.middlewares` caused `https://karthikeyan-home-lab.com` (which explicitly declared `secure-headers-strict@file` with `DENY`) to emit `SAMEORIGIN`.
   - *Root Cause:* Entrypoint middlewares wrap router middlewares as an outer onion layer. On the response path, inner router middlewares execute first (`DENY`), and outer entrypoint middlewares execute **last** (`SAMEORIGIN`), overwriting the stricter router policy.
   - *Resolution:* Keep only `request-id@file` at the `websecure` entrypoint and attach `secure-headers@file` or `secure-headers-strict@file` explicitly per router.

2. **`tls.options.default` Fallback on Unmatched SNI:**
   - *Symptom:* Even with `--entryPoints.websecure.http.tls.options=modern@file`, `openssl s_client -servername example.com` completed a TLS handshake using Traefik's built-in self-signed certificate.
   - *Root Cause:* Entrypoint TLS options apply to matched router hostnames (`*.karthikeyan-home-lab.com`). Connections presenting an unmatched SNI fall back to Traefik's internal `default` TLS profile (`sniStrict: false`).
   - *Resolution:* Explicitly define `tls.options.default` in `config/dynamic.yml` with `minVersion: "VersionTLS13"`, `sniStrict: true`, and post-quantum `curvePreferences`.

3. **HSTS Emission on ForwardAuth Short-Circuits:**
   - *Symptom:* `Strict-Transport-Security` was absent on `302` responses returned directly by `authelia@file` for unauthenticated `/dashboard/` requests, even when `stsSeconds: 31536000` was configured.
   - *Root Cause:* Traefik's `Headers` middleware (`unrolled/secure`) skips `stsSeconds` injection when an upstream middleware short-circuits the request before reaching a backend service, and strips manual `Strict-Transport-Security` entries from `customResponseHeaders`.
   - *Resolution:* Verify HSTS (`max-age=31536000; includeSubDomains; preload`) against a direct `200 OK` HTTPS endpoint (`https://karthikeyan-home-lab.com`), while asserting `302` redirection + `X-Frame-Options: DENY` on ForwardAuth-protected routes.

---

## 6. Automated CI Security Verification Matrix (`C1`–`C8`)

Every commit triggers `.github/workflows/smoke-test.yaml`, which spins up the real Traefik v3.8.3 and Authelia stack and executes eight deterministic security assertions (`C1`–`C8`):

| Check ID | What It Tests | Why It Matters | How It Is Verified in CI |
| :--- | :--- | :--- | :--- |
| **`C1`** | **Permanent HTTPS Redirection** | Prevents plaintext credential or session cookie transmission over unencrypted HTTP (`:8080`). | `curl -s -o /dev/null -w "%{http_code}" http://192.168.1.110:8080` must return `301`. |
| **`C2`** | **Baseline HTTPS Security Headers & HSTS** | Enforces 1-year HSTS (`includeSubDomains; preload`), MIME-sniffing protection (`nosniff`), and clickjacking defense (`X-Frame-Options: DENY`) on direct HTTPS responses. | `curl -sk -D - https://auth.<domain>:8443/api/health` is parsed to verify `HTTP/2 200`, `strict-transport-security`, `x-frame-options: DENY`, and `x-request-id`. |
| **`C3`** | **Protected Control-Plane Authentication** | Ensures Traefik's internal dashboard (`api@internal`) is never exposed without 2FA and cannot be framed in an iframe. | `curl -sk -D - https://traefik.<domain>:8443/dashboard/` must return `302` redirecting to `auth.<domain>` with `x-frame-options: DENY`. |
| **`C4`** | **End-to-End `X-Request-ID` Trace Preservation** | Preserves upstream correlation IDs across reverse-proxy hops (`override: false`) so distributed logs can be traced without breaking client request IDs. | Sends `-H "X-Request-ID: ci-case-study-trace-0001"` to `auth.<domain>` and asserts the exact value is echoed back. |
| **`C5`** | **Header-Aliasing Spoofing Defense** | Blocks HTTP header smuggling where attackers send `X_Auth_User`, `X.Auth.User`, or `Remote_User` to bypass Go's dash-only canonicalization and spoof identity headers on CGI/WSGI/Nginx backends. | Sends three malformed/aliased headers (`X_Auth_User`, `X.Auth.User`, `Remote_User`) and asserts Traefik rejects each with `400 Bad Request`. |
| **`C6`** | **Multi-Service ForwardAuth Enforcement** | Prevents accidental exposure of internal observability or admin UIs when router labels are modified. | Loops across `traefik`, `grafana`, and `prometheus` subdomains without a session cookie and asserts every root request returns `302` (or `401`/`403`). |
| **`C7`** | **Strict TLS 1.3 & SNI Handshake Enforcement** | Eliminates TLS 1.2 downgrade attacks and prevents certificate leakage or fallback to self-signed certs on unknown hostnames. | Uses `openssl s_client -tls1_2` and `openssl s_client -servername example.com -tls1_3`; both handshakes must fail closed. |
| **`C8`** | **Path Traversal & Internal API Lockdown** | Ensures dot-segment normalization (`/public/../dashboard/`, `/%2e%2e/dashboard/`) and internal API routes (`/api/rawdata`) cannot bypass ForwardAuth middleware. | Sends raw unnormalized paths with `curl --path-as-is` to `traefik.<domain>` and asserts none return `200 OK` (`302` enforced). |

---

## 7. Operational Maintenance & Regression Checklist

When adding new services or upgrading Traefik minor versions:

1. **Pin Container Digests:** Always pin `docker.io/traefik:<tag>@sha256:<digest>` so image pulls are immutable and reproducible.
2. **Router-Level Security Headers:** Attach `secure-headers-strict@file` (`X-Frame-Options: DENY`) to all administrative/auth routers and `secure-headers@file` (`SAMEORIGIN`) only to applications requiring same-origin iframe embedding (e.g., Grafana). Never attach `secure-headers@file` at the entrypoint level.
3. **Verify Startup Logs:** Confirm zero warnings for `aliasHeadersStrategy`, `maxResponseBodySize`, or `TLS options "default"` after configuration reloads.
4. **Gate Merges on `C1`–`C8`:** Require the `.github/workflows/smoke-test.yaml` suite to pass green before deploying changes to the TNAS host.
---

## 8. End-to-End Request & Trust Boundary Architecture

```mermaid
flowchart TD
    Client["Client (LAN / WireGuard)"] -->|"HTTP :8080"| WebEP["Entrypoint: web (:8080)<br/>aliasHeadersStrategy=reject"]
    WebEP -->|"301 Permanent Redirect"| WebSecureEP

    Client -->|"HTTPS :8443<br/>TLS 1.3 + PQ Hybrid + SNI Strict"| WebSecureEP["Entrypoint: websecure (:8443)<br/>aliasHeadersStrategy=reject<br/>middleware: request-id@file"]

    WebSecureEP -->|"Invalid SNI / TLS 1.2 / Aliased Header"| Drop["Reject (TLS Alert / 400 Bad Request)"]
    WebSecureEP -->|"Valid Host (*.karthikeyan-home-lab.com)"| Router{"Router Match"}

    Router -->|"Public Auth Endpoint"| AuthDirect["Authelia (/api/health, login)<br/>secure-headers-strict@file (DENY)"]
    Router -->|"Protected Service (Traefik, Grafana, Prometheus)"| ForwardAuth["Middleware: authelia@file<br/>maxResponseBodySize: 1MB"]

    ForwardAuth -->|"Unauthenticated"| Redirect302["302 Redirect -> https://karthikeyan-home-lab.com"]
    ForwardAuth -->|"200 OK + Remote-User/Groups"| Backend["Backend Container (Isolated 'proxy' network)<br/>Router Security Headers Applied"]

    DockerMeta["Docker Engine"] -.->|"Filtered Read-Only API"| SocketProxy["docker-socket-proxy<br/>(Isolated 'socket-proxy' network)"]
    SocketProxy -.->|"tcp://socket-proxy:2375"| WebSecureEP
```

---

## 9. Compliance & Standards Alignment Matrix

| Security Control | Implementation | Industry Standard / RFC Mapping |
| :--- | :--- | :--- |
| **Non-Root Immutable Container** | `user: "65534:65534"`, `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges: true` | CIS Docker Benchmark 4.1, 5.10, 5.12, 5.25 |
| **Docker Socket Isolation** | `tcp://socket-proxy:2375` (ADR-007) instead of mounting `/var/run/docker.sock` | CIS Docker Benchmark 5.31 / OWASP Container Security |
| **Post-Quantum TLS 1.3 & Strict SNI** | `VersionTLS13`, `sniStrict: true`, `X25519MLKEM768`, `--core.strictTLSOptions=true` | NIST CNSA 2.0 / OWASP ASVS v4.0 V9.1 (Communications) |
| **Header Smuggling Prevention** | `--entryPoints.<name>.http.aliasHeadersStrategy=reject` | RFC 9112 (HTTP/1.1) / CWE-444 (HTTP Request Smuggling) |
| **ForwardAuth Body Cap & Log Redaction** | `maxResponseBodySize: 1048576`, `accesslog.fields.headers.defaultmode=drop` | OWASP ASVS V3.5 (Session Management) / CWE-532 (Log Exposure) |
| **Strict Browser Framing & HSTS** | `max-age=31536000; includeSubDomains; preload`, `X-Frame-Options: DENY` | OWASP Secure Headers Project / RFC 6797 (HSTS) |

---

## 10. Deliberate Architectural Trade-Offs & Residual Risks

1. **Internal ServersTransport Post-Quantum Warning (`default@internal`):**
   - *Observation:* Traefik v3.8.3 logs an informational warning for `default@internal` because internal loopback/Docker-bridge connections do not enforce post-quantum key exchange.
   - *Decision:* Accepted. External ingress (`default` and `modern@file` TLS options) enforces TLS 1.3 + ML-KEM hybrid key exchange across untrusted networks, whereas internal container-to-container traffic traverses isolated local Docker bridge networks.
2. **RFC 3986 Encoded Characters (`allowEncodedSlash: true`):**
   - *Observation:* Traefik logs a startup notice recommending `false` for encoded path characters only when backends are not RFC 3986 compliant.
   - *Decision:* Kept at Traefik's v3.8 default (`true`) while explicitly validating traversal normalization (`/public/../dashboard/`, `/%2e%2e/dashboard/`) in CI check `C8`, avoiding false-positive rejections on legitimate API paths containing encoded parameters.
3. **HSTS `preload` Commitment:**
   - *Trade-Off:* Enabling `includeSubDomains; preload` enforces HTTPS across all subdomains for 1 year. Any future internal service exposed under `*.karthikeyan-home-lab.com` must terminate TLS on `websecure`; plain HTTP-only subdomains are intentionally unsupported.
---

## 11. Incident Response & Safe Rollback Playbook

If a newly onboarded backend or legacy client encounters edge rejections:

1. **TLS Handshake Failures (`C7`):** Inspect Traefik startup logs for `strictTLSOptions` conflicts (`router disabled`). Verify the service's `Host()` rule matches `*.karthikeyan-home-lab.com` and does not specify conflicting `tls.options` labels.
2. **`400 Bad Request` on Legitimate Traffic (`C5`):** Check JSON access logs (`X-Request-ID`) for non-standard headers containing underscores (`_`) or dots (`.`). Fix the upstream client header syntax rather than weakening `aliasHeadersStrategy=reject` globally.
3. **Browser Framing Blocks (`X-Frame-Options: DENY`):** If a service legitimately requires same-origin iframe embedding (e.g., Grafana), switch its router middleware label from `secure-headers-strict@file` to `secure-headers@file` (`SAMEORIGIN`).
4. **Emergency Rollback & Control Discovery:** Every hardened setting in `docker-compose.yml` and `config/dynamic.yml` is tagged inline with `# [SEC-HARDENING: C*]`. List all active controls instantly via `git grep "SEC-HARDENING" apps/tnas/infrastructure/network/traefik/`, or revert the hardening commit(s) and re-run `docker compose up -d` to restore prior behavior within seconds while keeping CI gates (`C1`–`C8`) active as regression alerts.
