# Homelab Single Sign-On (SSO) & Session Architecture Guide

**Infrastructure Stack:** TerraMaster NAS (`192.168.1.110`) • WireGuard (`wg-easy`) • Blocky DNS • Nginx Proxy Manager (NPM) • Authelia `v4.39` (`authelia:9091`) • Redis 7 (`authelia-redis:6379`) • Navidrome (`4533`) • Doco-CD + SOPS GitOps

---

## 1. End-to-End Request & Authentication Flow

When you access a protected homelab service such as Navidrome (`https://music.karthikeyan-home-lab.com:8443`) from your phone over cellular data, your traffic passes through six distinct layers—from initial unauthenticated request, to receiving the `authelia_session` wristband via `Set-Cookie`, to authorized playback:

```mermaid
sequenceDiagram
    autonumber
    actor User as iPhone / Android Browser
    participant WG as WireGuard + Blocky DNS\n(192.168.1.110:53)
    participant NPM as Nginx Proxy Manager\n(192.168.1.110:8443)
    participant Auth as Authelia\n(authelia:9091)
    participant Redis as Redis Session Store\n(authelia-redis:6379)
    participant Navi as Navidrome\n(Port 4533)

    Note over User,WG: Phase 1 - VPN & DNS Resolution
    User->>WG: Connect VPN & resolve music.karthikeyan-home-lab.com
    WG-->>User: Returns 192.168.1.110

    Note over User,Navi: Phase 2 - Initial Unauthenticated Request (No Wristband)
    User->>NPM: GET https://music.karthikeyan-home-lab.com:8443 (No cookie)
    NPM->>Auth: Subrequest GET /api/authz/auth-request
    Auth-->>NPM: 401 Unauthorized (No valid session)
    NPM-->>User: 302 Redirect -> https://auth.karthikeyan-home-lab.com:8443/?rd=...

    Note over User,Redis: Phase 3 - Login & Issuing the Wristband (Set-Cookie)
    User->>NPM: GET https://auth.karthikeyan-home-lab.com:8443
    NPM->>Auth: Proxy login page
    Auth-->>User: Render Authelia Login UI
    User->>NPM: POST /api/firstfactor (Username + Password)
    NPM->>Auth: Verify Argon2id hash against users_database.yml
    Auth-->>User: 200 OK (Prompt for 2FA)
    User->>NPM: POST /api/secondfactor/totp or /webauthn (TOTP / Passkey)
    NPM->>Auth: Verify 2FA credential against db.sqlite3
    Auth->>Redis: Save session ID & 2FA state
    Redis-->>Auth: Stored (RDB snapshot every 60s)
    Auth-->>NPM: 200 OK + Set-Cookie authelia_session (Domain=karthikeyan-home-lab.com, Secure)
    NPM-->>User: Forward response + Set-Cookie header
    Note right of User: Browser saves cookie ONLY if\nHomeLab Root CA is trusted!

    Note over User,Navi: Phase 4 - Authorized Request (Showing the Wristband)
    User->>NPM: GET https://music.karthikeyan-home-lab.com:8443 (Cookie authelia_session)
    NPM->>Auth: Subrequest GET /api/authz/auth-request (Forwards cookie)
    Auth->>Redis: Lookup session ID & verify two_factor policy
    Redis-->>Auth: Valid 2FA session
    Auth-->>NPM: 200 OK + Remote-User / Remote-Groups headers
    NPM->>Navi: Proxy request + Remote-User headers
    Navi-->>NPM: Navidrome Web UI & Music Library
    NPM-->>User: 200 OK (Loads Navidrome)
```

### Step-by-Step Lifecycle

1. **VPN & DNS Resolution:** WireGuard connects your phone to your TerraMaster NAS (`192.168.1.110`) and sets **Blocky DNS** as your resolver. Blocky maps both `auth.karthikeyan-home-lab.com` and `music.karthikeyan-home-lab.com` to `192.168.1.110`.
2. **Reverse Proxy & Subrequest:** Nginx Proxy Manager (NPM) receives the HTTPS request on port `8443`. Before forwarding traffic to Navidrome, NPM sends an internal ForwardAuth subrequest over the shared `proxy` Docker network to Authelia (`http://authelia:9091/api/authz/auth-request`).
3. **Authentication & Access Control Check:**
   * Authelia evaluates its `access_control` rules (`default_policy: deny`). Because `auth.karthikeyan-home-lab.com` is set to `bypass` and `*.karthikeyan-home-lab.com` requires `two_factor`, unauthenticated requests to Navidrome return `HTTP 401 Unauthorized`.
   * NPM intercepts the `401` and issues an `HTTP 302` redirect to `https://auth.karthikeyan-home-lab.com:8443/?rd=https%3A%2F%2Fmusic.karthikeyan-home-lab.com%3A8443%2F`.
   * Once you complete **1FA** (verified via Argon2id against `users_database.yml`) and **2FA** (6-digit TOTP or WebAuthn Passkey verified against `/config/db.sqlite3`), Authelia writes a session record to `authelia-redis:6379` over the isolated `authelia-internal` network and returns `Set-Cookie: authelia_session=...`.
4. **Authorized Access:** Your browser follows the redirect back to `https://music.karthikeyan-home-lab.com:8443`, automatically attaching the `authelia_session` cookie. Authelia validates the session against Redis, returns `HTTP 200 OK` with identity headers (`Remote-User`, `Remote-Groups`), and NPM proxies you directly into Navidrome.

---

## 2. How the Session Cookie Works (`configuration.yml`)

The cross-subdomain session cookie and Redis backend are defined in `config/configuration.yml` under the `session:` block:

```yaml
session:
  name: 'authelia_session'

  # Loaded at runtime from decrypted SOPS secrets (secrets.enc.env):
  # AUTHELIA_SESSION_SECRET
  expiration: '12h'      # Total maximum lifetime of a login session
  inactivity: '2h'       # Automatic logout after 2 hours of idle time

  cookies:
    # Root domain for the cookie (no protocol or port)
    - domain: 'karthikeyan-home-lab.com'
      # Where the Authelia login portal lives
      authelia_url: 'https://auth.karthikeyan-home-lab.com:8443'
      # Fallback destination if you log in directly at auth.karthikeyan-home-lab.com:8443
      default_redirection_url: 'https://music.karthikeyan-home-lab.com:8443'

  # Micro-segmented Redis container on the internal Docker network
  redis:
    host: 'authelia-redis'
    port: 6379
```

### Cookie Attributes & Security Flags

When you log in on `auth.karthikeyan-home-lab.com:8443`, Authelia sends a `Set-Cookie` HTTP response header combining your configuration with strict browser security flags:

| Attribute | Source | Purpose |
| :--- | :--- | :--- |
| **`authelia_session=<id>`** | `session.name` | A random, cryptographically signed session token pointing to your session record in `authelia-redis`. |
| **`Domain=karthikeyan-home-lab.com`** | `cookies[].domain` | Instructs the browser to send this cookie to **every** subdomain under `karthikeyan-home-lab.com` (such as `auth.` and `music.`). |
| **`Secure`** | Automatic (`https://` URL) | Strictly forbids the browser from saving or transmitting the cookie over unencrypted HTTP or untrusted TLS certificates. |
| **`HttpOnly`** | Automatic | Blocks client-side JavaScript from reading the cookie, protecting against Cross-Site Scripting (XSS) theft. |
| **`SameSite=Lax`** | Automatic (Default) | Allows the cookie to travel across top-level subdomain redirects (`auth.` → `music.`) while blocking cross-site request forgery (CSRF). |

### Step-by-Step: Who Checks the Wristband?

1. **Your Phone → Nginx Proxy Manager (NPM):** When you open `https://music.karthikeyan-home-lab.com:8443`, your browser automatically attaches the `authelia_session` cookie (the wristband) to the HTTPS request and sends it to NPM.
2. **NPM → Authelia (`http://authelia:9091/api/authz/auth-request`):** Before letting your request reach Navidrome, NPM pauses it and queries Authelia over the `proxy` network: *"This client is requesting `music.karthikeyan-home-lab.com` and wearing this `authelia_session` wristband—is it valid?"*
3. **Authelia → Redis (`authelia-redis:6379`):** Authelia looks up the session ID in Redis over the isolated `authelia-internal` network and verifies:
   * Is the session token authentic, active (within `2h` inactivity), and unexpired (within `12h` lifetime)?
   * Did the user satisfy the `two_factor` policy (TOTP or Passkey) required for `*.karthikeyan-home-lab.com`?
4. **Authelia → NPM → Navidrome:**
   * **If valid (`200 OK`):** Authelia approves the subrequest and attaches `Remote-User` headers. NPM forwards the request to Navidrome (`4533`), and your music library loads.
   * **If missing or expired (`401 Unauthorized`):** Authelia rejects the subrequest, and NPM redirects your browser back to the login portal at `https://auth.karthikeyan-home-lab.com:8443`.

---
