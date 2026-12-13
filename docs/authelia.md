# Homelab Single Sign-On (SSO) & Session Architecture Guide

**Infrastructure Stack:** TrueNAS (`192.168.1.110`) • WireGuard (`wg-easy`) • Blocky DNS • Nginx Proxy Manager (NPM) • Authelia `v4.39.28` • Redis • Navidrome

---

## 1. End-to-End Request & Authentication Flow

When you access a protected homelab service such as Navidrome (`https://home.lab`) from your phone over cellular data, your traffic passes through six distinct layers—from initial unauthenticated request, to receiving the `authelia_session` wristband via `Set-Cookie`, to authorized playback:

```mermaid
sequenceDiagram
    autonumber
    actor User as iPhone / Android Browser
    participant WG as WireGuard + Blocky DNS\n(192.168.1.110:53)
    participant NPM as Nginx Proxy Manager\n(192.168.1.110:8443)
    participant Auth as Authelia\n(Port 9091)
    participant Redis as Redis Session Store\n(Port 6379)
    participant Navi as Navidrome\n(Port 4533)

    Note over User,WG: Phase 1 - VPN & DNS Resolution
    User->>WG: Connect VPN & resolve music.home.lab
    WG-->>User: Returns 192.168.1.110

    Note over User,Navi: Phase 2 - Initial Unauthenticated Request (No Wristband)
    User->>NPM: GET https://music.home.lab:8443 (No cookie)
    NPM->>Auth: Subrequest GET /api/authz/auth-request
    Auth-->>NPM: 401 Unauthorized (No valid session)
    NPM-->>User: 302 Redirect -> https://auth.home.lab:8443/?rd=...

    Note over User,Redis: Phase 3 - Login & Issuing the Wristband (Set-Cookie)
    User->>NPM: GET https://auth.home.lab:8443
    NPM->>Auth: Proxy login page
    Auth-->>User: Render Authelia Login UI
    User->>NPM: POST /api/firstfactor (Username + Password)
    NPM->>Auth: Verify against users_database.yml
    Auth-->>User: 200 OK (Prompt for 2FA)
    User->>NPM: POST /api/secondfactor/totp (6-digit TOTP code)
    NPM->>Auth: Verify TOTP against db.sqlite3
    Auth->>Redis: Save session ID & 2FA state
    Redis-->>Auth: Stored
    Auth-->>NPM: 200 OK + Set-Cookie authelia_session (Domain=home.lab, Secure)
    NPM-->>User: Forward response + Set-Cookie header
    Note right of User: Browser saves cookie ONLY if\nHomeLab Root CA is trusted!

    Note over User,Navi: Phase 4 - Authorized Request (Showing the Wristband)
    User->>NPM: GET https://music.home.lab:8443 (Cookie authelia_session)
    NPM->>Auth: Subrequest GET /api/authz/auth-request (Forwards cookie)
    Auth->>Redis: Lookup session ID & verify two_factor policy
    Redis-->>Auth: Valid 2FA session
    Auth-->>NPM: 200 OK + Remote-User / Remote-Groups headers
    NPM->>Navi: Proxy request + Remote-User headers
    Navi-->>NPM: Navidrome Web UI & Music Library
    NPM-->>User: 200 OK (Loads Navidrome)
```

### Step-by-Step Lifecycle

1. **VPN & DNS Resolution:** WireGuard connects your phone to your TrueNAS host (`192.168.1.110`) and sets **Blocky DNS** as your resolver. Blocky maps both `auth.home.lab` and `music.home.lab` to `192.168.1.110`.
2. **Reverse Proxy & Subrequest:** Nginx Proxy Manager (NPM) receives the HTTPS request on port `8443`. Before forwarding traffic to Navidrome, NPM sends an internal subrequest (`/internal/authelia/authz`) to Authelia's `/api/authz/auth-request` endpoint.
3. **Authentication Check:**
   * If you are not logged in, Authelia returns `HTTP 401 Unauthorized`. NPM intercepts this `401` and redirects your browser (`HTTP 302`) to `https://home.labhttps%3A%2F%2Fmusic.home.lab%3A8443%2F`.
   * Once you complete 1FA (username + password) and 2FA (6-digit TOTP), Authelia creates a session record in **Redis** and issues the `authelia_session` cookie to your browser via a `Set-Cookie` HTTP response header.
4. **Authorized Access:** Your browser redirects back to `https://home.lab`, automatically attaching the session cookie. Authelia validates the cookie against Redis, returns `HTTP 200 OK`, and NPM proxies you directly into Navidrome.

---

## 2. How the Session Cookie Works (`configuration.yml`)

The cross-subdomain session cookie is configured directly in your Authelia `configuration.yml` under the `session:` block:

```yaml
session:
  name: 'authelia_session'          # Cookie identifier stored in the browser
  expiration: '12h'                 # Total maximum lifetime of a session
  inactivity: '2h'                  # Session expires if idle for 2 hours
  cookies:
    - domain: 'home.lab'            # Root domain scope (shared across all *.home.lab hosts)
      authelia_url: 'https://home.lab'
      default_redirection_url: 'https://home.lab'
  redis:
    host: 'authelia-redis'
    port: 6379
```

### Cookie Attributes & Security Flags

When you log in on `auth.home.lab:8443`, Authelia sends a `Set-Cookie` HTTP header containing both your configured values and automatic security flags:

| Attribute | Source | Purpose |
| :--- | :--- | :--- |
| **`authelia_session=<id>`** | `session.name` | A random, cryptographically signed session token pointing to your session data in Redis. |
| **`Domain=home.lab`** | `cookies[].domain` | Instructs the browser to send this cookie to **every** subdomain under `home.lab` (e.g., `auth.home.lab` and `music.home.lab`). |
| **`Secure`** | Automatic (`https://` URL) | Strictly forbids the browser from transmitting or saving the cookie over unencrypted or untrusted TLS connections. |
| **`HttpOnly`** | Automatic | Prevents client-side JavaScript from reading the cookie, protecting against Cross-Site Scripting (XSS) theft. |
| **`SameSite=Lax`** | Automatic (Default) | Allows the cookie to be sent during top-level cross-subdomain redirects (`auth.home.lab` → `music.home.lab`) while blocking cross-site forgery. |

### Step-by-Step: Who Checks the Wristband?

1. **Your Phone → Nginx Proxy Manager (NPM):** When you open `https://home.lab`, your browser automatically attaches the `authelia_session` cookie (the wristband) to the web request and sends it to NPM.
2. **NPM → Authelia (`/api/authz/auth-request`):** Before letting your request reach Navidrome, NPM pauses it and quietly asks Authelia in the background: *"Hey, this person is trying to enter `music.home.lab` and is wearing this `authelia_session` wristband—is it valid?"*
3. **Authelia → Redis (`authelia-redis:6379`):** Authelia takes the wristband ID, looks it up in Redis (your session database), and verifies two things:
   * Is the wristband real and not expired?
   * Did this user pass 2FA (`two_factor`), which `music.home.lab` requires?
4. **Authelia → NPM → Navidrome:**
   * **If valid (`200 OK`):** Authelia tells NPM *"Let them in!"* NPM then forwards your request to Navidrome (port `4533`), and your music library loads.
   * **If missing or invalid (`401 Unauthorized`):** Authelia tells NPM *"No valid wristband—send them back to the login desk at `auth.home.lab:8443`."*

---

## 3. Why Android Worked While iPhone Looped

Both devices hit the exact same TrueNAS backend, but their browser networking engines handle untrusted self-signed certificates differently:

* **Android (Chromium Engine):** When you bypass the *"Your connection is not private"* warning, Chromium records a temporary security exception for that session. It saves the `Secure` cookie from `auth.home.lab:8443`, shares it across `Domain=home.lab` to `music.home.lab:8443`, and loads Navidrome.
* **iPhone (Apple WebKit Engine):** Apple requires every browser on iOS (Safari, Chrome, Firefox, Brave) to use **iOS WebKit**. Under WebKit's security policy, any certificate not anchored to a trusted Root Certificate Authority (CA) is treated as untrusted. Even after tapping through a browser warning, **iOS WebKit silently drops `Secure` cookies across subdomains**. Consequently, every time your iPhone redirects from `auth.home.lab:8443` to `music.home.lab:8443`, it arrives without the `authelia_session` cookie, triggering an infinite `401` login loop.

---

## 4. Resolving iOS TLS Trust (Local Root CA + Wildcard Cert)

To satisfy iOS WebKit's security requirements, you must generate a **Local Root CA** and sign a **SAN Wildcard Certificate** valid for **825 days or fewer** (Apple's strict maximum validity period for leaf certificates).

---

## 5. Secrets Management & Container Hardening Architecture

To comply with `compose-lint` (OWASP / CIS Docker Benchmark) while maintaining seamless GitOps deployments via **Doco-CD**, the Authelia and Redis containers enforce strict runtime isolation alongside SOPS secret decryption:

### SOPS Secret Handling (`secrets.enc.env` vs. `users_database.enc.yml`)
* **`./config/users_database.enc.yml` (`configs:`):** Mounted directly into `/config/users_database.yml`. Doco-CD decrypts SOPS-encrypted `configs:` files at deployment time so Authelia reads plaintext Argon2id password hashes without exposing them in Git.
* **`./secrets.enc.env` (`env_file:`):** Holds `AUTHELIA_SESSION_SECRET`, `AUTHELIA_STORAGE_ENCRYPTION_KEY`, and `AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET`.
  > **Important — Doco-CD SOPS Decryption Behavior:** `secrets.enc.env` must remain under `env_file:` rather than Compose `secrets:`. Doco-CD (`v0.88.0`) natively decrypts SOPS files referenced under `env_file:` and `configs:`, whereas arbitrary files mounted under `secrets:` are passed through untouched as encrypted ciphertext—which causes Authelia's startup schema validation to fail. (`CL-0020` is explicitly suppressed for `authelia` in `.compose-lint.yaml` for this reason.)

### Runtime Hardening (`read_only` & `cap_drop: [ALL]`)
* **Authelia (`authelia`):** Runs with `read_only: true`, `tmpfs: [/tmp]`, `no-new-privileges: true`, and `cap_drop: [ALL]` paired with `cap_add: [SETUID, SETGID]` so Authelia's entrypoint (`setpriv`) can step down from `root` to the unprivileged `authelia` user at boot. *(Note: Harmless `chown: /config/*.yml: Read-only file system` warnings during startup occur because Docker `configs:` mounts are read-only.)*
* **Session Store (`authelia-redis`):** Runs directly as `user: "999:999"` with `read_only: true`, `tmpfs: [/tmp]`, `no-new-privileges: true`, and `cap_drop: [ALL]` (zero capabilities added). Running directly as UID/GID `999` bypasses `redis-entrypoint.sh`'s `setpriv` call, preventing `setpriv: setresuid failed: Operation not permitted` errors on startup.

---

### Step 1: Generate the Root CA and Wildcard Certificate on TrueNAS

Run these commands in your TrueNAS shell:

```bash
mkdir -p /tmp/certs && cd /tmp/certs

# 1. Create Private Root CA (10-year validity with explicit CA extensions)
openssl genrsa -out home-lab-ca.key 4096
openssl req -x509 -new -nodes -key home-lab-ca.key -sha256 -days 3650 \
  -out home-lab-ca.crt -subj "/CN=HomeLab Root CA" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign"

# 2. Create Wildcard Key and Certificate Signing Request (CSR)
openssl genrsa -out home-lab.key 2048
openssl req -new -key home-lab.key -out home-lab.csr -subj "/CN=*.home.lab"

# 3. Define Subject Alternative Names (SANs - Mandatory for iOS)
cat <<EOF > san.ext
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
subjectAltName = @alt_names

[alt_names]
DNS.1 = *.home.lab
DNS.2 = home.lab
EOF

# 4. Sign the Wildcard Certificate (Max 825 days for iOS compliance)
openssl x509 -req -in home-lab.csr -CA home-lab-ca.crt -CAkey home-lab-ca.key \
  -CAcreateserial -out home-lab.crt -days 825 -sha256 -extfile san.ext
```

### Step 2: Import into Nginx Proxy Manager (NPM)

1. Open NPM (`http://192.168.1.110:81`) and go to **SSL Certificates → Add SSL Certificate → Custom**.
2. Upload `/tmp/certs/home-lab.key` as the **Certificate Key** and `/tmp/certs/home-lab.crt` as the **Certificate**.
3. Assign this certificate to both **`auth.home.lab`** and **`music.home.lab`** Proxy Hosts.

### Step 3: Install & Enable Full Trust on iOS

1. Send `/tmp/certs/home-lab-ca.crt` to your iPhone (AirDrop, email, or iCloud Drive) and tap it to download the configuration profile.


### Step 3: Install & Enable Full Trust on iOS

1. Send `/tmp/certs/home-lab-ca.crt` to your iPhone (AirDrop, email, or iCloud Drive) and tap it to download the configuration profile.
2. Open **Settings → General → VPN & Device Management** and install **`HomeLab Root CA`**.
3. Open **Settings → General → About → Certificate Trust Settings** and toggle **ON** full trust for **`HomeLab Root CA`**.

### Step 4: Secure Your Root CA Private Key

1. Move `/tmp/certs/home-lab-ca.key` to a secure, encrypted backup (such as a password manager or locked TrueNAS dataset) so you can renew your wildcard certificate in the future without reinstalling the Root CA on your devices.
2. Remove the temporary directory from TrueNAS:

```bash
rm -rf /tmp/certs
```