# Single Sign-On (SSO) Architecture — Part 1: Overview & Service Decision Matrix

## 1. Overview
Single Sign-On (SSO) in this homelab operates using **Traefik v3** and **Authelia** across subdomains (`*.karthikeyan-home-lab.com`), utilizing two complementary authentication patterns depending on how each application handles sessions and API clients:

1. **Perimeter Gate & Proxy Header Auth (`forwardAuth`):** Traefik intercepts incoming requests and verifies the `authelia_session` cookie against Authelia's `/api/authz/forward-auth` endpoint before forwarding traffic. For header-aware apps (such as **Navidrome**), Traefik injects verified identity headers (`Remote-User`, `Remote-Groups`, `Remote-Email`) so the app logs the user in automatically.
2. **OpenID Connect (OIDC):** For modern applications with native OAuth2/OIDC support and mobile/API clients (such as **Grafana** and **`wg-easy` v15**), the app delegates authentication directly to Authelia's OIDC provider via cryptographic tokens rather than proxy-level interception.

---

## 2. Homelab Container Inventory & SSO Decision Matrix

### A. User-Facing Services (SSO Enabled)
| Container | Stack | SSO Enabled? | Method | Why This Method & Integration Notes |
| :--- | :--- | :--- | :--- | :--- |
| **`grafana`** | `observability` | **Yes** | **OIDC** *(or Proxy Header)* | **Recommended: OIDC** (`[auth.generic_oauth]`). Auto-provisions users (JIT) and maps Authelia groups directly to Grafana `Admin`/`Editor`/`Viewer` roles without relying on proxy header trust. |
| **`wg-easy`** (v15) | `wireguard` | **Yes** | **OIDC** | `wg-easy` v15 natively supports generic OIDC (`OAUTH_PROVIDERS=oidc`). Using OIDC protects the WireGuard management UI without breaking internal REST API calls made by the frontend. |
| **`navidrome`** | `navidrome` | **Yes** | **ForwardAuth + Proxy Header** | Navidrome lacks native OIDC, so Traefik injects `Remote-User` (`ND_EXTAUTH_USERHEADER`). **Caveat:** Bypass ForwardAuth on `/rest/*` and `/share/*` paths so mobile Subsonic clients (Symfonium, Amperfy) can authenticate via Subsonic tokens. |
| **`traefik`** (Dashboard) | `traefik` | **Yes** | **ForwardAuth Gate** | Traefik's built-in `api@internal` dashboard has no native authentication. Locking it behind `authelia-strict-chain@file` enforces 2FA at the edge before any dashboard asset loads. |
| **`prometheus`** *(Optional)* | `observability` | **Optional** | **ForwardAuth Gate** | Keep internal (`172.26.0.4`) by default since Grafana queries it directly. Only expose via Traefik + ForwardAuth if you need direct browser access to the Prometheus expression browser. |

---

### B. Services Excluded from Proxy SSO (And Why)
| Container | Stack | SSO Enabled? | Reason for Exclusion |
| :--- | :--- | :--- | :--- |
| **`ntfy`** | `ntfy` | **No** *(Native Auth)* | Putting Traefik ForwardAuth in front of `ntfy` breaks background mobile push notifications (iOS/Android) and conflicts with `ntfy`'s own `Authorization: Bearer` tokens. Use `ntfy`'s built-in user/ACL system (`auth-file`) instead. |
| **`doco-cd`** | `dococd` | **No** *(Webhook)* | `doco-cd` receives automated GitOps push webhooks (`9120/tcp`). Placing ForwardAuth in front of it will cause GitHub/GitLab webhook deliveries to fail with `HTTP 302` redirects. |
| **`authelia`** & **`authelia-redis`** | `authelia` | **No** *(Core IdP)* | `authelia` **is** the Identity Provider (`https://auth.karthikeyan-home-lab.com`) and must remain directly reachable to issue sessions; `authelia-redis` is its internal session store. |
| **`socket-proxy`** | `socket-proxy` | **No** *(Internal API)* | Restricted internal TCP proxy (`2375/tcp`) exposing filtered Docker Engine API endpoints solely to Traefik and monitoring agents. Never expose via HTTP ingress. |
| **`loki`**, **`alloy`**, **`blackbox-exporter`** | `observability` | **No** *(Telemetry)* | Backend log storage (`loki`), log/metric collector (`alloy`), and internal probe exporter (`blackbox-exporter`). They have no user-facing web UI and communicate strictly over `observability_default`. |
| **`blocky`** | `blocky` | **No** *(DNS)* | Network DNS resolver listening on port `53` (UDP/TCP). Not an HTTP service. |
| **`docker-event-watcher`** & **`grafana-ntfy`** | `monitoring` / `ntfy` | **No** *(Daemons)* | Headless background sidecars that forward container events and Grafana alert webhooks to `ntfy` over internal Docker networks. |
| **`renovate`** | `renovate` | **No** *(Cron/Batch)* | Ephemeral scheduled CLI runner (`exited - code 0`) that scans repositories for dependency updates; has no persistent HTTP listener. |

# Single Sign-On (SSO) Architecture — Part 2: Authentication Flows & App Provisioning

## 3. How the Two-Part ForwardAuth Handshake Works

### Part A: Initial Authentication & Parent-Domain Session Cookie
When visiting a ForwardAuth-protected service (e.g., `https://traefik.karthikeyan-home-lab.com`) without an active session:

1. **Request Interception:** The browser sends `GET /` to Traefik.
2. **ForwardAuth Check:** Traefik sees the `authelia-strict-chain@file` middleware on the router and pauses the request to query Authelia's internal verification endpoint (`http://authelia:9091/api/authz/forward-auth`).
3. **Unauthenticated Redirect:** Authelia finds no valid session cookie and instructs Traefik to return `HTTP 302 Found` redirecting the browser to `https://auth.karthikeyan-home-lab.com/?rd=<original-url>`.
4. **User Login (1FA/2FA):** The user signs in at the Authelia portal.
5. **Cookie Issuance:** Authelia issues an `authelia_session` cookie scoped to the **parent domain** (`Domain=karthikeyan-home-lab.com`).
   * Because the cookie is scoped to the parent domain rather than a single subdomain, the browser automatically includes it in requests to **all** subdomains (`traefik.`, `music.`, `grafana.`, etc.).

### Part B: Seamless Cross-Subdomain Access & Header Injection
When subsequently visiting another ForwardAuth-protected service (e.g., `https://music.karthikeyan-home-lab.com` for Navidrome):

```text
[Browser]
   │ 1. Sends GET request + Cookie: authelia_session=...
   ▼
[Traefik v3]
   │ 2. Pauses request -> queries Authelia /api/authz/forward-auth
   ▼
[Authelia]
   │ 3. Validates cookie -> returns 200 OK + Remote-User, Remote-Groups, Remote-Email
   ▼
[Traefik v3]
   │ 4. Strips any client-supplied Remote-* headers, injects Authelia's verified headers
   ▼
[Backend Container (e.g., Navidrome:4533 on internal `proxy` network)]
     5. Trusts Remote-User from Traefik -> logs user straight into matching account
```

1. **Automatic Cookie Presentation:** The browser attaches `Cookie: authelia_session=...` to the request.
2. **Silent Background Verification:** Traefik sends the request headers/cookies to Authelia's `/api/authz/forward-auth`.
3. **Identity Header Return:** Authelia validates the session and responds with `200 OK` plus identity headers:
   * `Remote-User`
   * `Remote-Groups`
   * `Remote-Name`
   * `Remote-Email`
4. **Header Sanitization & Forwarding:** Traefik's `forwardAuth` (`authResponseHeaders`) strips any spoofed `Remote-*` headers from the external client, injects the verified values from Authelia, and forwards the request over the internal Docker `proxy` network.
5. **App-Level Auto-Login:** Navidrome sees `Remote-User` coming from a trusted Docker subnet and bypasses its internal login screen.

---

## 4. App Integration Categories & Just-in-Time (JIT) Provisioning

Depending on how each application handles authentication, services behind Authelia fall into three categories:

| Category | How It Works | Stack Examples |
| :--- | :--- | :--- |
| **1. OIDC (OpenID Connect) + JIT Provisioning** | The app redirects to Authelia's OAuth2/OIDC provider, validates a signed ID token, and auto-creates/updates the user and group roles. | **`grafana`**, **`wg-easy` (v15)** |
| **2. Proxy-Header + JIT Auto-Provisioning** | Reads `Remote-User` from Traefik's `forwardAuth` response and automatically creates the user in its database on first login. | **`navidrome`** (`ND_EXTAUTH_USERHEADER`) |
| **3. ForwardAuth Gate Only (No JIT)** | Authelia blocks unauthenticated visitors at the reverse proxy, *but* the app has no user table or ignores `Remote-User`. | **`traefik` Dashboard**, **`prometheus`** *(if exposed)* |

### Navidrome Just-in-Time (JIT) User Provisioning Details
You do **not** need to pre-create users inside Navidrome before they log in via Authelia:

* **New User (First Login):** On a user's first visit through Traefik + Authelia, Navidrome reads the `Remote-User` header, automatically creates a matching user account in its SQLite database with a randomly generated internal password, and signs them straight in.
* **Existing User:** Navidrome matches the incoming `Remote-User` header (case-insensitively) against its existing user table and logs them directly into their existing profile (preserving playlists, favorites, and play history).
* **First-User Admin Rule:** Whichever user is created *first* in a fresh Navidrome database automatically receives **Admin** privileges; any subsequent users auto-created via `Remote-User` receive **regular (non-admin) privileges** until promoted in **Settings -> Users**.
* **Subsonic API Clients (Mobile/Desktop Apps):** Third-party Subsonic players (e.g., Symfonium, Amperfy, Feishin) authenticate directly against `/rest/*` API endpoints using a username and password/token rather than a browser Authelia session. Set a dedicated password inside the user's Navidrome profile if connecting external Subsonic clients, and configure a higher-priority Traefik router rule for `PathPrefix(\`/rest\`)` without the `authelia-chain@file` middleware.

# Single Sign-On (SSO) Architecture — Part 3: Security Hardening & Verification Guide

## 5. Security Controls Preventing Header Spoofing
Because proxy header authentication trusts `Remote-User` blindly, four controls enforce zero-trust isolation:

1. **No Exposed Host Ports (`CL-0005`):** Backend containers (such as Navidrome on `4533/tcp`) publish **no** ports on the NAS host (`192.168.1.110`). All ingress traffic must pass through Traefik on the `proxy` Docker network.
2. **Trusted Source Allowlist:** Navidrome restricts header trust via `ND_EXTAUTH_TRUSTEDSOURCES` to internal RFC1918 / Docker bridge subnets (`172.16.0.0/12,192.168.0.0/16,10.0.0.0/8`), rejecting `Remote-User` from any untrusted source.
3. **Traefik Header Stripping:** Traefik's `forwardAuth` middleware overwrites `authResponseHeaders` strictly from Authelia's `200 OK` response, preventing external clients from injecting fake `Remote-User` headers.
4. **EntryPoint Alias Header Rejection:** Traefik enforces `--entryPoints.websecure.http.aliasHeadersStrategy=reject`, blocking requests carrying non-standard separator characters (such as `Remote_User` or `Remote.User`) with `HTTP 400 Bad Request` so backends cannot be tricked via header normalization.

---

## 6. How to Verify & Inspect SSO Headers

### Why Browser DevTools (`F12`) Cannot Show `Remote-User`
* **Visible in Browser (`F12` -> Network / Application -> Cookies):** `Cookie: authelia_session=...` sent from Browser -> Traefik, and response security headers (`Strict-Transport-Security`, `X-Request-Id`) returned from Traefik -> Browser.
* **Invisible to Browser (Internal Server-to-Server Only):** `Remote-User`, `Remote-Groups`, and `Remote-Email` exist **only** on the internal Docker hop between Traefik and the backend container.

### Diagnostic Verification Using `traefik/whoami`
To inspect the exact internal headers Traefik sends to a backend container:

1. **Launch a temporary `whoami` container on the `proxy` network:**
   ```bash
   DOMAIN="karthikeyan-home-lab.com"

   docker run -d --rm --name whoami-test \
     --network proxy \
     -l "traefik.enable=true" \
     -l "traefik.docker.network=proxy" \
     -l "traefik.http.routers.whoami-test.rule=Host(\`test.${DOMAIN}\`)" \
     -l "traefik.http.routers.whoami-test.entrypoints=websecure" \
     -l "traefik.http.routers.whoami-test.tls=true" \
     -l "traefik.http.routers.whoami-test.middlewares=authelia-chain@file" \
     -l "traefik.http.services.whoami-test.loadbalancer.server.port=80" \
     traefik/whoami
   ```
2. **Open `https://test.karthikeyan-home-lab.com` (or `:8443` prior to port cutover) in a browser:**
   * Verify `Cookie: authelia_session=...` and `Remote-User`, `Remote-Groups`, `Remote-Name`, `Remote-Email` appear in the plain-text output.
3. **Test unauthenticated redirect in an Incognito/Private window:**
   * Confirm the request redirects (`302`) to `https://auth.karthikeyan-home-lab.com/...` before authenticating.
4. **Remove the temporary container (`--rm` deletes it automatically on stop):**
   ```bash
   docker stop whoami-test
   ```

### Live Log Verification
Watch Authelia's ForwardAuth decisions in real time:
```bash
docker logs -f --tail 30 authelia
```
* Unauthenticated requests log `status code 302` / `401` with `path=/api/authz/forward-auth` and a redirect to `https://auth.karthikeyan-home-lab.com`.

# Single Sign-On (SSO) Architecture — Part 4: OpenID Connect (OIDC) Implementation & Troubleshooting

## 7. How the OpenID Connect (OIDC) Handshake Works
Unlike **ForwardAuth** (where Traefik intercepts traffic at the proxy layer), **OIDC** runs at the **application layer**. Traefik acts strictly as a transparent TLS router (`secure-headers@file` or `secure-headers-strict@file` **without** `authelia@file`), allowing the application to manage its own authentication handshake and callback URLs.

```text
[Browser]                  [Traefik v3]              [Backend App (wg-easy / Grafana)]        [Authelia IdP]
    │                           │                                    │                              │
    │── 1. GET / ──────────────>│───────────────────────────────────>│                              │
    │<──────────────────────────│─── 2. Render App Login Screen ─────│                              │
    │                           │                                    │                              │
    │── 3. Click "Login OIDC" ─>│───────────────────────────────────>│                              │
    │<──────────────────────────│─── 4. 302 Redirect to Authelia ────│                              │
    │                           │       (+ client_id + PKCE)         │                              │
    │                                                                                               │
    │─────────────────────────── 5. Authenticate (1FA/2FA + Consent) ──────────────────────────────>│
    │<────────────────────────── 6. 302 Redirect to /callback (+ Auth Code) ────────────────────────│
    │                                                                                               │
    │── 7. GET /callback ──────>│───────────────────────────────────>│                              │
    │                           │                                    │── 8. Back-Channel Token ────>│
    │                           │                                    │      Exchange (Code+Secret)  │
    │                           │                                    │<─ 9. Signed ID Token (JWT) ──│
    │<──────────────────────────│─── 10. Set App Session Cookie ─────│                              │
```

1. **Public Login Landing:** The browser loads the app's login page through Traefik (protected by HSTS/frame headers, but no ForwardAuth gate).
2. **Authorization Request + PKCE:** Clicking **"Login with Authelia"** generates a temporary cryptographic verifier (PKCE) and redirects the browser to `https://karthikeyan-home-lab.com`.
3. **IdP Verification:** Authelia verifies the user's session (or prompts for 1FA/2FA) and redirects back to the app's registered callback URI with a single-use **Authorization Code**.
4. **Back-Channel Token Exchange:** Over a direct server-to-server HTTPS request, the backend container exchanges the Authorization Code, its `client_secret`, and the PKCE verifier at Authelia's `/api/oidc/token` endpoint.
5. **JWT Validation & Local Session:** Authelia returns a cryptographically signed **ID Token (JWT)** containing `sub`, `email`, `name`, and `groups`. The app validates the signature against Authelia's JWKS keys and issues its own local session cookie.

> **Why ForwardAuth Breaks OIDC:** If `authelia-chain@file` or `authelia-strict-chain@file` is attached to an OIDC app's Traefik router, Traefik intercepts Step 7 (`/api/auth/oidc/callback` or `/login/generic_oauth`) before the application ever receives the Authorization Code, causing `HTTP 401/403` errors or infinite redirect loops.

---

## 8. Traefik Middleware Assignment Matrix (`dynamic.yml`)
Every Traefik router must use **either** a ForwardAuth chain **or** a standalone security-headers middleware—never both on the same path:

| Traefik Middleware (`@file`) | Components Included | When to Attach | Stack Examples |
| :--- | :--- | :--- | :--- |
| **`authelia-chain@file`** | `secure-headers` (`SAMEORIGIN`) + `forwardAuth` | Proxy-protected apps that embed same-origin iframes | **`navidrome`** (Web UI) |
| **`authelia-strict-chain@file`** | `secure-headers-strict` (`DENY`) + `forwardAuth` | Proxy-protected infrastructure portals that must never be framed | **`traefik`** Dashboard, **`prometheus`** |
| **`secure-headers@file`** | HSTS + `SAMEORIGIN` headers **only** | Native OIDC apps that embed same-origin panels/iframes | **`grafana`** (when using `[auth.generic_oauth]`) |
| **`secure-headers-strict@file`** | HSTS + `DENY` headers **only** | Native OIDC apps & IdP portals requiring strict clickjacking lock | **`wg-easy`** (v15), **`authelia`** |

---

## 9. OIDC Integration Templates & Troubleshooting

### A. `wg-easy` v15 (SOPS Secret Injection + Traefik Labels)
Because `wg-easy` reads OIDC settings from environment variables at boot, inject `OAUTH_OIDC_CLIENT_SECRET` from `/run/secrets/wg_env` inside the container's `entrypoint` wrapper while keeping the public `OAUTH_OIDC_CLIENT_ID` openly in `environment:`:

```yaml
# docker-compose.enc.env (SOPS-encrypted)
INIT_PASSWORD=<local_breakglass_admin_password>
OAUTH_OIDC_CLIENT_SECRET=<plain_text_client_secret>
```

```yaml
# docker-compose.yml (wg-easy excerpt)
environment:
  - OAUTH_PROVIDERS=oidc
  - OAUTH_OIDC_SERVER=https://karthikeyan-home-lab.com
  - OAUTH_OIDC_CLIENT_ID=<wgeasy_client_id>
entrypoint: >
  /bin/sh -c '
  set -a &&
  . /run/secrets/wg_env &&
  set +a &&
  exec /usr/bin/dumb-init node server/index.mjs
  '
labels:
  traefik.enable: "true"
  traefik.docker.network: "proxy"
  traefik.http.routers.wg-easy.rule: "Host(`https://karthikeyan-home-lab.com`)"
  traefik.http.routers.wg-easy.entrypoints: "websecure"
  # Use headers-only middleware so OIDC callbacks (/api/auth/oidc/callback) reach wg-easy unblocked
  traefik.http.routers.wg-easy.middlewares: "secure-headers-strict@file"
  traefik.http.services.wg-easy.loadbalancer.server.port: "51821"
```

### B. OIDC Diagnostic Checklist
If the OIDC login button does not appear in an application or fails during redirect:

1. **Verify Container Discovery Reachability (Hairpin NAT / Internal DNS):**
   Backend containers must reach Authelia's external HTTPS URL (`/.well-known/openid-configuration`) during startup. Test from inside the app container:
   ```bash
   docker exec wg-easy wget -qO- https://karthikeyan-home-lab.com | head -c 200
   ```
   * *Fix if unreachable:* Add `auth.karthikeyan-home-lab.com` as a Docker network alias on the **Traefik** container under the `proxy` network so internal container DNS resolves directly to Traefik.
2. **Verify Port Alignment in Callback URIs:**
   The `redirect_uris` registered in Authelia's `configuration.yml` must match the exact scheme, hostname, and port seen by the browser (e.g., include `:8443` prior to port-443 cutover, and update to standard `:443` without port suffix after cutover).
3. **Verify Secret Hashes vs. Plain-Text Values:**
   Authelia's `client_secret` stores the `$pbkdf2-sha512$...` hash generated via `authelia crypto hash generate pbkdf2 --variant sha512 --random`, whereas the client application (`wg-easy` / `grafana`) must receive the **unhashed plain-text** secret.

### C. OIDC Client Configuration Styles: Auto-Discovery vs. Explicit Endpoints
Not every OIDC-capable application configures its Identity Provider URLs the same way. Depending on whether the client implements **OIDC Discovery** (`/.well-known/openid-configuration`), your `docker-compose.yml` requires either a single root URL or three explicit endpoint URLs:

| Application | Configuration Style | Required URL Variables | How It Finds Authelia's Endpoints |
| :--- | :--- | :--- | :--- |
| **`wg-easy` (v15)** | **OIDC Auto-Discovery** | `OAUTH_OIDC_SERVER` *(1 root URL only)* | On startup, `wg-easy` automatically fetches `<OAUTH_OIDC_SERVER>/.well-known/openid-configuration` and reads the authorization, token, and userinfo URLs from that JSON manifest. |
| **`grafana`** | **Explicit OAuth2 Endpoints** | `GF_AUTH_GENERIC_OAUTH_AUTH_URL`<br>`GF_AUTH_GENERIC_OAUTH_TOKEN_URL`<br>`GF_AUTH_GENERIC_OAUTH_API_URL` | Grafana's generic OAuth2 module supports non-OIDC providers, so it does not query `.well-known/openid-configuration` automatically—all three `/api/oidc/*` paths must be declared explicitly. |

> **Cutover Tip:** When migrating from `:8443` to `:443`, `wg-easy` only requires updating **one** URL (`OAUTH_OIDC_SERVER`), whereas Grafana requires updating **four** URLs (`GF_SERVER_ROOT_URL` plus the three `GF_AUTH_GENERIC_OAUTH_*_URL` variables).

---

## 9. OIDC Integration Templates & Troubleshooting

### A. `wg-easy` v15 (SOPS Secret Injection + Traefik Labels)
Because `wg-easy` reads OIDC settings from environment variables at boot, inject them from `/run/secrets/wg_env` inside the container's `entrypoint` wrapper so plain-text secrets never appear in `docker inspect`:

```yaml
# docker-compose.enc.env (SOPS-encrypted)
INIT_PASSWORD=<local_breakglass_admin_password>
OAUTH_PROVIDERS=oidc
OAUTH_OIDC_SERVER=https://karthikeyan-home-lab.com
OAUTH_OIDC_CLIENT_ID=<generated_client_id>
OAUTH_OIDC_CLIENT_SECRET=<plain_text_client_secret>
```

```yaml
# docker-compose.yml (wg-easy excerpt)
entrypoint: >
  /bin/sh -c '
  set -a &&
  . /run/secrets/wg_env &&
  set +a &&
  exec /usr/bin/dumb-init node server/index.mjs
  '
labels:
  traefik.enable: "true"
  traefik.docker.network: "proxy"
  traefik.http.routers.wg-easy.rule: "Host(`https://karthikeyan-home-lab.com`)"
  traefik.http.routers.wg-easy.entrypoints: "websecure"
  # Use headers-only middleware so OIDC callbacks (/api/auth/oidc/callback) reach wg-easy unblocked
  traefik.http.routers.wg-easy.middlewares: "secure-headers-strict@file"
  traefik.http.services.wg-easy.loadbalancer.server.port: "51821"
```

### B. OIDC Diagnostic Checklist
If the OIDC login button does not appear in an application or fails during redirect:

1. **Verify Container Discovery Reachability (Hairpin NAT / Internal DNS):**
   Backend containers must reach Authelia's external HTTPS URL (`/.well-known/openid-configuration`) during startup. Test from inside the app container:
   ```bash
   docker exec wg-easy wget -qO- https://karthikeyan-home-lab.com | head -c 200
   ```
   * *Fix if unreachable:* Add `auth.karthikeyan-home-lab.com` as a Docker network alias on the **Traefik** container under the `proxy` network so internal container DNS resolves directly to Traefik.
2. **Verify Port Alignment in Callback URIs:**
   The `redirect_uris` registered in Authelia's `configuration.yml` must match the exact scheme, hostname, and port seen by the browser (e.g., include `:8443` prior to port-443 cutover, and update to standard `:443` without port suffix after cutover).
3. **Verify Secret Hashes vs. Plain-Text Values:**
   Authelia's `client_secret` stores the `$pbkdf2-sha512$...` hash generated via `authelia crypto hash generate pbkdf2`, whereas the client application (`wg-easy` / `grafana`) must receive the **unhashed plain-text** secret.

# Single Sign-On (SSO) Architecture — Part 5: Port Cutover Checklist (`:8443` -> `:443`)

## 10. Pre-Cutover Impact Summary
When transitioning external HTTPS ingress from non-standard port **`:8443`** to standard port **`:443`** (eliminating explicit port suffixes in browser URLs), three categories of SSO configuration must be updated in lockstep:

1. **Authelia Core & OIDC Client Registry (`configuration.yml`):** Authelia validates exact string matches on session cookie `authelia_url`, `default_redirection_url`, and every OIDC client's `redirect_uris`. Any lingering `:8443` suffix causes OIDC authorization requests to fail immediately with `invalid_redirect_uri`.
2. **Backend OIDC Applications (`wg-easy`, `grafana`):** Client containers use `OAUTH_OIDC_SERVER` / `GF_AUTH_GENERIC_OAUTH_*` endpoints to fetch `.well-known/openid-configuration` and construct login redirect URLs.
3. **Traefik Network Aliases & Metadata Labels (`docker-compose.yml`):** Internal Docker DNS aliases on Traefik (for hairpin NAT bypass) and `docs.url` service catalog metadata must align with the new `:443` listener.

---

## 11. Step-by-Step Cutover Procedure

### Step 1: Audit All `:8443` References Across Stacks
Run a repository-wide search before modifying files to ensure no hardcoded port suffixes are missed:
```bash
grep -rn "8443" apps/ infrastructure/
```

---

### Step 2: Update Traefik EntryPoint & Hairpin DNS Alias (`traefik`)
1. **Host Port Mapping:** Update Traefik's `websecure` port mapping in `docker-compose.yml` from `8443:8443` (or `8443:443`) to standard `443:443` (and `80:80` for HTTP-to-HTTPS redirection).
2. **Internal Docker DNS Alias:** Verify that the **Traefik** container retains the `https://karthikeyan-home-lab.com` network alias on the `proxy` network so internal OIDC containers resolve `https://karthikeyan-home-lab.com` directly to Traefik's `:443` listener without traversing router hairpin NAT:
   ```yaml
   networks:
     proxy:
       aliases:
         - https://karthikeyan-home-lab.com
   ```
3. **Metadata Labels:** Update `docs.url` across all Compose files from `https://<sub">.karthikeyan-home-lab.com:8443` to `https://<sub">.karthikeyan-home-lab.com`.

---

### Step 3: Update Authelia Session & OIDC Client URIs (`authelia`)
In Authelia's `configuration.yml`, strip `:8443` from session cookies and all registered OIDC `redirect_uris`:

```yaml
session:
  cookies:
    - domain: 'karthikeyan-home-lab.com'
      authelia_url: 'https://karthikeyan-home-lab.com'
      default_redirection_url: 'https://karthikeyan-home-lab.com'

identity_providers:
  oidc:
    clients:
      - client_id: '<wg_easy_client_id>'
        client_secret: 'pbkdf2-sha512...'
        redirect_uris:
          - 'https://karthikeyan-home-lab.com'
          - 'https://karthikeyan-home-lab.com'

      - client_id: '<grafana_client_id>'
        client_secret: 'pbkdf2-sha512...'
        redirect_uris:
          - 'https://karthikeyan-home-lab.com'
```

*(Note: Because Authelia issues `authelia_session` cookies scoped to the parent domain `karthikeyan-home-lab.com` without port binding, existing browser sessions remain valid—though clearing stale cookies is recommended during validation).*

---

### Step 4: Update Encrypted Secrets & App Environment Variables (`wg-easy` & `grafana`)
1. **Decrypt and edit SOPS secret files** (`sops docker-compose.enc.env`) for each OIDC-enabled stack:
   * **`wg-easy` (`wireguard/docker-compose.enc.env`):**
     ```env
     OAUTH_OIDC_SERVER=https://karthikeyan-home-lab.com
     ```
   * **`grafana` (`observability/docker-compose.enc.env` — if using OIDC):**
     ```env
     GF_SERVER_ROOT_URL=https://karthikeyan-home-lab.com
     GF_AUTH_GENERIC_OAUTH_AUTH_URL=https://karthikeyan-home-lab.com
     GF_AUTH_GENERIC_OAUTH_TOKEN_URL=https://karthikeyan-home-lab.com
     GF_AUTH_GENERIC_OAUTH_API_URL=https://karthikeyan-home-lab.com
     ```
2. **Recreate containers in dependency order** so Node.js/Go processes ingest the updated environment variables and re-fetch OIDC discovery metadata:
   ```bash
   docker compose -f infrastructure/network/traefik/docker-compose.yml up -d
   docker compose -f apps/authelia/docker-compose.yml up -d --force-recreate
   docker compose -f apps/wireguard/docker-compose.yml up -d --force-recreate
   docker compose -f apps/observability/docker-compose.yml up -d --force-recreate
   ```

---

## 12. Post-Cutover Verification Checklist
Run through these five checks immediately after recreating the containers:

| Check | Command / Action | Expected Result |
| :--- | :--- | :--- |
| **1. Internal OIDC Discovery** | `docker exec wg-easy wget -qO- https://karthikeyan-home-lab.com \| head -c 120` | Returns JSON with `"issuer":"https://karthikeyan-home-lab.com"` (no port `:8443`). |
| **2. ForwardAuth Gate** | Open `https://karthikeyan-home-lab.com` in an Incognito window | Redirects (`302`) cleanly to `https://karthikeyan-home-lab.com...` without `:8443`. |
| **3. `wg-easy` OIDC Login** | Open `https://karthikeyan-home-lab.com` -> click **Login with OIDC** | Completes Authelia 2FA handshake and lands on WireGuard peer dashboard without `invalid_redirect_uri`. |
| **4. Navidrome Header SSO** | Open `https://karthikeyan-home-lab.com` after Authelia login | Logs straight into Navidrome profile via `Remote-User` without secondary login prompt. |
| **5. Stale `:8443` Closure** | Run `curl -I --max-time 5 https://karthikeyan-home-lab.com` | Connection refused or timed out (confirming old non-standard port is no longer exposed). |

# Single Sign-On (SSO) Architecture — Part 6: Grafana OIDC Migration Guide

## 13. Why Migrate Grafana from ForwardAuth to OIDC
While Traefik's `authelia-chain@file` (Proxy Header SSO) works for basic Grafana logins, migrating to native **OIDC (`[auth.generic_oauth]`)** provides three concrete advantages:

1. **Dynamic Role Mapping:** Authelia groups (`admins`, `editors`, `users`) map directly to Grafana organization roles (`Admin`, `Editor`, `Viewer`) on every login via JMESPath expressions.
2. **No Proxy Header Trust Risk:** Disabling `[auth.proxy]` removes reliance on `X-WEBAUTH-USER` header injection, eliminating an entire class of header-spoofing vectors.
3. **API & Service Account Compatibility:** Grafana's REST API, alerting webhooks, and mobile apps function cleanly without Traefik intercepting non-browser requests with `302` redirects.

---

## 14. Step-by-Step Migration Configuration

### Step 1: Register Grafana in Authelia (`configuration.yml`)
Generate a Client ID (`authelia crypto rand --length 64 --charset alphanumeric`) and hashed secret (`authelia crypto hash generate pbkdf2 --variant sha512`), then add Grafana under `identity_providers.oidc.clients` (see the [Authelia Grafana OIDC Guide](https://authelia.com "authelia openid connect grafana")):

```yaml
- client_id: '<grafana_client_id>'
  client_secret: 'pbkdf2-sha512...'
  redirect_uris:
    - 'https://karthikeyan-home-lab.com'
  scopes: ['openid', 'profile', 'email', 'groups']
```

Make sure to also set `require_pkce: true`, `pkce_challenge_method: 'S256'`, `authorization_policy: 'two_factor'`, and `token_endpoint_auth_method: 'client_secret_basic'` on the client entry.

---

### Step 2: Configure Grafana OIDC & Role Mapping (`docker-compose.yml` & SOPS)
Disable `[auth.proxy]` so Grafana no longer trusts `Remote-User` headers, and enable `[auth.generic_oauth]` using environment variables:

```yaml
# observablity/docker-compose.enc.env (SOPS-encrypted)
GF_AUTH_GENERIC_OAUTH_CLIENT_ID=<grafana_client_id>
GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET=<plain_text_grafana_secret>
```

```yaml
# observability/docker-compose.yml (grafana environment excerpt)
environment:
  - GF_SERVER_ROOT_URL=https://karthikeyan-home-lab.com
  - GF_AUTH_PROXY_ENABLED=false
  - GF_AUTH_GENERIC_OAUTH_ENABLED=true
  - GF_AUTH_GENERIC_OAUTH_USE_PKCE=true
  - GF_AUTH_GENERIC_OAUTH_ALLOW_SIGN_UP=true
```

In addition to those core flags, configure the OAuth endpoints and JMESPath role mapping in your Grafana environment (referencing the [Grafana Generic OAuth Docs](https://grafana.com "grafana generic oauth configuration")):
* **Provider endpoints:** Set `GF_AUTH_GENERIC_OAUTH_NAME=Authelia`, `GF_AUTH_GENERIC_OAUTH_SCOPES=openid profile email groups`, `GF_AUTH_GENERIC_OAUTH_AUTH_URL=https://karthikeyan-home-lab.com`, `GF_AUTH_GENERIC_OAUTH_TOKEN_URL=https://karthikeyan-home-lab.com`, and `GF_AUTH_GENERIC_OAUTH_API_URL=https://karthikeyan-home-lab.com`.
* **Group-to-Role JMESPath expression:** Set `GF_AUTH_GENERIC_OAUTH_ROLE_ATTRIBUTE_PATH` to `contains(groups[*], 'admins') && 'Admin' || contains(groups[*], 'editors') && 'Editor' || 'Viewer'`.
* **Strict role enforcement:** Set `GF_AUTH_GENERIC_OAUTH_ROLE_ATTRIBUTE_STRICT=true` to block users who do not match any allowed group, and `GF_AUTH_GENERIC_OAUTH_ALLOW_ASSIGN_GRAFANA_ADMIN=true` if you want `Admin` users to also receive Grafana Server Admin privileges.

---

### Step 3: Swap Traefik Middleware (`observability/docker-compose.yml`)
Replace `authelia-chain@file` with **`secure-headers@file`** on the Grafana router so Traefik keeps `SAMEORIGIN` iframe support (needed for embedded dashboard panels) while letting `/login/generic_oauth` reach Grafana directly:

```yaml
labels:
  traefik.enable: "true"
  traefik.docker.network: "proxy"
  traefik.http.routers.grafana.rule: "Host(`https://karthikeyan-home-lab.com`)"
  traefik.http.routers.grafana.entrypoints: "websecure"
  traefik.http.routers.grafana.middlewares: "secure-headers@file"
  traefik.http.services.grafana.loadbalancer.server.port: "3000"
```

---

## 15. Post-Migration Verification Checklist
1. **Confirm ForwardAuth Removal:** Open `https://karthikeyan-home-lab.com` in an Incognito browser window; Grafana's native login screen should load directly with a **Sign in with Authelia** button (rather than immediately bouncing to Authelia via Traefik).
2. **Test PKCE & Token Exchange:** Click **Sign in with Authelia**, complete 2FA, and verify Grafana redirects back to `/login/generic_oauth` and logs you into your dashboard.
3. **Verify Group Role Mapping:** Navigate to **Administration -> Users and access -> Users** inside Grafana and confirm your account displays `OAuth` as the authentication origin and reflects the exact role (`Admin`, `Editor`, or `Viewer`) mapped from your Authelia group.

# Single Sign-On (SSO) Architecture — Part 7: Break-Glass Recovery Procedures

## 16. Overview & Golden Rules of Break-Glass Access
If **Authelia** or **`authelia-redis`** becomes unavailable (corrupted state, failed upgrade, or expired/misconfigured OIDC credentials), you can still regain administrative access to your core services without tearing down your stack.

* **Preserve Hardening (`CL-0005`):** Never open permanent public ports on backend containers during recovery. Always use either temporary SSH port-forwarding (`ssh -L`) from the NAS host (`192.168.1.110`) or temporary router overrides inside Traefik.
* **Keep Break-Glass Local Accounts Active:** Leave native password login enabled (hidden behind the OIDC button) on `wg-easy` and `grafana` rather than setting `DISABLE_PASSWORD_AUTH=true` or `GF_AUTH_DISABLE_LOGIN_FORM=true`.

---

## 17. Service-by-Service Emergency Access

### A. `wg-easy` v15 (WireGuard Management Portal)
Because `wg-easy` uses OIDC (and **not** Traefik ForwardAuth), its web UI remains directly reachable through Traefik even when Authelia is completely down.

1. **Standard Browser Recovery:**
   * Open `https://karthikeyan-home-lab.com` in your browser.
   * Ignore the **Login with OIDC** button and sign in using the local admin account (`INIT_USERNAME=admin`) and the `INIT_PASSWORD` stored in your SOPS-encrypted `wireguard/docker-compose.enc.env` file.
2. **If `OAUTH_AUTO_LAUNCH=oidc` Was Enabled:**
   * If `wg-easy` immediately redirects to a broken Authelia page before showing the local login form, retrieve the break-glass password via SOPS (`sops -d wireguard/docker-compose.enc.env | grep INIT_PASSWORD`), temporarily remove `OAUTH_AUTO_LAUNCH=oidc` from `wireguard/docker-compose.yml`, and run `docker compose up -d wg-easy`.

---

### B. `grafana` (Observability Stack)
When configured with OIDC (`[auth.generic_oauth]`), Grafana renders its native username/password form alongside the OAuth button by default.

1. **Standard Browser Recovery:**
   * Navigate to `https://karthikeyan-home-lab.com` and log in with the local `admin` account stored in your SOPS secret file (`GF_SECURITY_ADMIN_USER` / `GF_SECURITY_ADMIN_PASSWORD`).
2. **CLI Password Reset (If Local Admin Password Is Unknown):**
   ```bash
   docker exec -it grafana grafana cli admin reset-admin-password "<NewTemporaryPassword>"
   ```

---

### C. `navidrome` & Traefik Dashboard (ForwardAuth-Protected Services)
Services gated behind Traefik's `authelia-chain@file` or `authelia-strict-chain@file` will return `502 Bad Gateway` or `500 Internal Server Error` if the `authelia` container is offline, because Traefik's `forwardAuth` middleware cannot reach `http://authelia:9091/api/authz/forward-auth`.

1. **Method 1: Temporary SSH Local Port-Forward (Zero Config Changes)**
   From your workstation on the LAN, tunnel directly to the container's internal Docker IP on the `proxy` network via your NAS host (`192.168.1.110`):
   ```bash
   # Find the container's internal IP on the `proxy` network
   docker inspect -f '{{.NetworkSettings.Networks.proxy.IPAddress}}' navidrome

   # Forward local port 4533 on your workstation -> container IP:4533 via NAS
   ssh -L 4533:<container_proxy_ip>:4533 user@192.168.1.110
   ```
   Open `http://localhost:4533` in your browser and sign in with your local Navidrome admin credentials.
2. **Method 2: Temporary Middleware Bypass (Only If Traefik UI Access Is Required)**
   * In `apps/tnas/infrastructure/network/traefik/config/dynamic.yml`, temporarily comment out `- "authelia@file"` inside `authelia-strict-chain` (since `--providers.file.watch=true` is active, Traefik reloads immediately without a container restart).
   * Perform emergency diagnostics, then **immediately uncomment** `- "authelia@file"` and verify with an Incognito browser window that the `302` redirect to Authelia is restored.

---

## 18. Authelia & Redis State Recovery
If Authelia itself fails to boot due to a corrupted session cache or locked-out 2FA device:

* **Flush Corrupted Redis Sessions (Safe — Does Not Delete Users or 2FA Devices):**
  Authelia stores user accounts and WebAuthn/TOTP secrets in its persistent SQLite/PostgreSQL database volume, **not** in `authelia-redis`. Flushing Redis simply forces active browser sessions to re-authenticate:
  ```bash
  docker exec authelia-redis redis-cli FLUSHALL
  docker restart authelia
  ```
* **Reset a Lost 2FA Device (TOTP / Passkey):**
  If you lose access to your authenticator app, delete the existing 2FA registration via Authelia's CLI inside the container so Authelia prompts you to enroll a new 2FA device on your next login:
  ```bash
  docker exec -it authelia authelia storage user totp delete <username> --config /config/configuration.yml
  ```
