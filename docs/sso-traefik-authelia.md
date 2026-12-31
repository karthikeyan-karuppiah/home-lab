# Single Sign-On (SSO) Architecture: Traefik v3 + Authelia + Backend Apps

## 1. Overview
Single Sign-On (SSO) in this homelab operates at the **reverse-proxy layer** using **Traefik v3** (`forwardAuth` middleware) and **Authelia**, providing two levels of authentication across subdomains (`*.karthikeyan-home-lab.com`):

1. **Perimeter Protection (ForwardAuth Gate):** Every protected subdomain checks for a valid Authelia session before Traefik forwards traffic to the backend container.
2. **True End-to-End Auto-Login (Proxy Header Auth):** For header-aware apps (such as **Navidrome**), Traefik injects verified identity headers (`Remote-User`, `Remote-Groups`, `Remote-Email`) into the internal request so the app logs the user in automatically without a second login screen.

---

## 2. How the Two-Part SSO Handshake Works

### Part A: Initial Authentication & Parent-Domain Session Cookie
When visiting a protected service (e.g., `https://karthikeyan-home-lab.com`) without an active session:

1. **Request Interception:** The browser sends `GET /` to Traefik.
2. **ForwardAuth Check:** Traefik sees the `authelia-chain@file` middleware on the router and pauses the request to query Authelia's internal verification endpoint (`http://authelia:9091/api/authz/forward-auth`).
3. **Unauthenticated Redirect:** Authelia finds no valid session cookie and instructs Traefik to return `HTTP 302 Found` redirecting the browser to `https://karthikeyan-home-lab.com<original-url>`.
4. **User Login (1FA/2FA):** The user signs in at the Authelia portal.
5. **Cookie Issuance:** Authelia issues an `authelia_session` cookie scoped to the **parent domain** (`Domain=karthikeyan-home-lab.com`).
   * Because the cookie is scoped to the parent domain rather than a single subdomain, the browser automatically includes it in requests to **all** subdomains (`traefik.`, `music.`, `grafana.`, `ntfy.`, etc.).

### Part B: Seamless Cross-Subdomain Access & Header Injection
When subsequently visiting another protected service (e.g., `https://karthikeyan-home-lab.com` for Navidrome):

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

## 3. App Integration Categories & Just-in-Time (JIT) Provisioning

Not all self-hosted applications support automatic user creation via `Remote-User` headers. Depending on how each application handles authentication, services behind Authelia fall into three categories:

| Category | How It Works | Examples |
| :--- | :--- | :--- |
| **1. Proxy-Header + JIT Auto-Provisioning** | Reads `Remote-User` from Traefik and automatically creates the user in its database on first login with zero extra setup. | **Navidrome** (`ND_EXTAUTH_USERHEADER`), **Grafana** (`GF_AUTH_PROXY_ENABLED=true` & `auto_sign_up=true`) |
| **2. OIDC (OpenID Connect) + JIT Provisioning** | Instead of HTTP headers, the app redirects to Authelia's OAuth2/OIDC provider, receives a cryptographic ID token, and auto-creates the user. | **Immich**, **Nextcloud**, **Paperless-ngx**, **Portainer**, **Gitea**, **Vaultwarden** (OIDC beta) |
| **3. ForwardAuth Gate Only (No JIT)** | Authelia blocks unauthenticated visitors at the reverse proxy, *but* the app ignores `Remote-User`—either because it has no multi-user system or requires manual local user creation. | **Traefik Dashboard**, **Prometheus**, **WireGuard UI (`wg-easy`)**, **ntfy** (unless configured with proxy auth) |

### Navidrome Just-in-Time (JIT) User Provisioning Details
You do **not** need to pre-create users inside Navidrome before they log in via Authelia:

* **New User (First Login):** On a user's first visit through Traefik + Authelia, Navidrome reads the `Remote-User` header, automatically creates a matching user account in its SQLite database with a randomly generated internal password, and signs them straight in.
* **Existing User:** Navidrome matches the incoming `Remote-User` header (case-insensitively) against its existing user table and logs them directly into their existing profile (preserving playlists, favorites, and play history).
* **First-User Admin Rule:** Whichever user is created *first* in a fresh Navidrome database automatically receives **Admin** privileges; any subsequent users auto-created via `Remote-User` receive **regular (non-admin) privileges** until promoted in **Settings → Users**.
* **Subsonic API Clients (Mobile/Desktop Apps):** Third-party Subsonic players (e.g., Symfonium, Amperfy, Feishin) authenticate directly against `/rest/*` API endpoints using a username and password/token rather than a browser Authelia session. Set a dedicated password inside the user's Navidrome profile if connecting external Subsonic clients (and ensure `/rest` routing matches your Authelia bypass policy if used externally).

---

## 4. Security Controls Preventing Header Spoofing
Because proxy header authentication trusts `Remote-User` blindly, three controls enforce zero-trust isolation:

1. **No Exposed Host Ports (`CL-0005`):** Backend containers (such as Navidrome on `4533/tcp`) publish **no** ports on the NAS host (`192.168.1.110`). All ingress traffic must pass through Traefik on the `proxy` Docker network.
2. **Trusted Source Allowlist:** Navidrome restricts header trust via `ND_EXTAUTH_TRUSTEDSOURCES` to internal RFC1918 / Docker bridge subnets (`172.16.0.0/12,192.168.0.0/16,10.0.0.0/8`), rejecting `Remote-User` from any untrusted source.
3. **Traefik Header Stripping:** Traefik's `forwardAuth` middleware overwrites `authResponseHeaders` strictly from Authelia's `200 OK` response, preventing external clients from injecting fake `Remote-User` headers.

---

## 5. How to Verify & Inspect SSO Headers

### Why Browser DevTools (`F12`) Cannot Show `Remote-User`
* **Visible in Browser (`F12` → Network / Application → Cookies):** `Cookie: authelia_session=...` sent from Browser → Traefik, and response security headers (`Strict-Transport-Security`, `X-Request-Id`) returned from Traefik → Browser.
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
2. **Open `https://karthikeyan-home-lab.com` (or `:8443` prior to port cutover) in a browser:**
   * Verify `Cookie: authelia_session=...` and `Remote-User`, `Remote-Groups`, `Remote-Name`, `Remote-Email` appear in the plain-text output.
3. **Test unauthenticated redirect in an Incognito/Private window:**
   * Confirm the request redirects (`302`) to `https://karthikeyan-home-lab.com...` before authenticating.
4. **Remove the temporary container (`--rm` deletes it automatically on stop):**
   ```bash
   docker stop whoami-test
   ```

### Live Log Verification
Watch Authelia's ForwardAuth decisions in real time:
```bash
docker logs -f --tail 30 authelia
```
* Unauthenticated requests log `status code 302` / `401` with `path=/api/authz/forward-auth` and a redirect to `https://karthikeyan-home-lab.com`.

