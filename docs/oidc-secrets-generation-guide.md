# OpenID Connect (OIDC) Cryptographic Keys & Secrets Reference

## 1. Overview: The "Passport Office" Model
When configuring **Authelia** as an OpenID Connect (OIDC) Identity Provider for **Grafana** and **`wg-easy`**, four distinct cryptographic primitives are required:

1. **HMAC Secret:** Authelia's internal tamper-proof stamp for short-lived authorization codes *(Secret -> SOPS)*.
2. **RSA Private Key (JWKS):** Authelia's digital signature seal for JWT ID Tokens ("passports") *(Secret -> SOPS)*.
3. **Client ID (`client_id`):** Each application's public username registered with Authelia *(Public -> Plain YAML/Compose)*.
4. **Client Secret (`client_secret`):** Each application's shared password—stored **hashed (`$pbkdf2-sha512$...`)** in Authelia and **plain-text** in the client app *(Secret -> SOPS)*.

> **Why `client_id` is stored openly:** By OAuth2/OIDC design, `client_id` is sent in plain text in the browser's query string (`?client_id=...`) during login redirects. Storing it openly in both `authelia/config/configuration.yml` and each app's `docker-compose.yml` makes audits and debugging straightforward without exposing any secret material.

---

## 2. Step-by-Step Key Generation Commands

### Step 1: Generate OIDC HMAC Secret
* **Purpose:** Signs and validates short-lived OAuth2 authorization codes and refresh tokens internally inside Authelia so they cannot be forged or tampered with.
* **Command:**
  ```bash
  docker exec authelia authelia crypto rand --length 64 --charset alphanumeric
  ```
* **Where to Store:** **Authelia SOPS only** (`authelia/secrets.enc.env`):
  ```env
  AUTHELIA_IDENTITY_PROVIDERS_OIDC_HMAC_SECRET=<64_char_alphanumeric_string>
  ```

---

### Step 2: Generate RSA 2048 Private Key (JWKS Signing Key)
* **Purpose:** Cryptographically signs every JWT **ID Token** issued to applications. Authelia automatically derives the matching public key and publishes it at `/jwks.json` so Grafana and `wg-easy` can verify token authenticity.

#### Option A (Recommended for `read_only: true` & GitOps `doco-cd` Decryption): Encrypted Binary Secret
1. **Generate the RSA private key** in `authelia/config/` and delete the unnecessary public key:
   ```bash
   cd /Volume1/homes/carthy_k/personal/authelia/config
   docker exec authelia authelia crypto pair rsa generate --bits 2048 --directory /config
   docker exec authelia rm -f /config/public.pem
   mv private.pem oidc_jwks.pem
   ```
2. **Encrypt with SOPS binary mode** so it is safe to commit to Git (ensure `*.pem` and `!*.enc.pem` are in `.gitignore` so `doco-cd` detects and decrypts it automatically):
   ```bash
   sops --encrypt --input-type binary --output-type binary oidc_jwks.pem > oidc_jwks.enc.pem
   rm -f oidc_jwks.pem
   ```
3. **Mount via Docker Compose `secrets:`** in `authelia/docker-compose.yml`:
   ```yaml
   services:
     authelia:
       secrets:
         - oidc_jwks_key

   secrets:
     oidc_jwks_key:
       file: ./config/oidc_jwks.enc.pem
   ```
4. **Reference in `authelia/config/configuration.yml`** under `identity_providers.oidc.jwks`:
   ```yaml
   jwks:
     - key_id: 'main-rsa-2027'
       algorithm: 'RS256'
       use: 'sig'
       key: '{{ fileContent "/run/secrets/oidc_jwks_key" | mindent 10 "|" | msquote }}'
   ```

#### Option B (Alternative): Store as a Single-Line String in SOPS (`secrets.enc.env`)
1. Generate and format newlines as literal `\n` characters without leaving temporary files in the container:
   ```bash
   docker exec authelia sh -c 'authelia crypto pair rsa generate --bits 2048 --directory /tmp >/dev/null && awk "{printf \"%s\\\\n\", \$0}" /tmp/private.pem && rm -f /tmp/private.pem /tmp/public.pem'
   ```
2. Paste into `authelia/secrets.enc.env` wrapped in double quotes, and reference `{{ env "AUTHELIA_IDENTITY_PROVIDERS_OIDC_JWKS_KEY_1" }}` in `configuration.yml`:
   ```env
   AUTHELIA_IDENTITY_PROVIDERS_OIDC_JWKS_KEY_1="-----BEGIN RSA PRIVATE KEY-----\nMIIEowIBAAK...\n-----END RSA PRIVATE KEY-----\n"
   ```

---

### Step 3: Generate Grafana OIDC Client ID & Secret Pair
* **Purpose:** Authenticates Grafana as a confidential OIDC client during back-channel token exchanges (`/api/oidc/token`).
* **Commands:**
  ```bash
  # 3A. Generate Grafana's public Client ID
  docker exec authelia authelia crypto rand --length 64 --charset alphanumeric

  # 3B. Generate Grafana's Client Secret (--random generates a 72-char password + PBKDF2 hash non-interactively)
  docker exec authelia authelia crypto hash generate pbkdf2 --variant sha512 --random
  ```
* **Where to Store:**
  1. **Client ID (from 3A — Public)** -> Add openly to **both** `authelia/config/configuration.yml` (`client_id:`) and `observability/docker-compose.yml` (`environment:`):
     ```yaml
     environment:
       - GF_AUTH_GENERIC_OAUTH_CLIENT_ID=<grafana_client_id>
     ```
  2. **Random Password (from 3B — Secret)** -> Add **only** to Grafana's SOPS secret file (`observability/grafana_admin_password` or `secrets.enc.env`):
     ```env
     GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET=<random_password_from_3B>
     ```
  3. **Digest (`$pbkdf2-sha512$...` from 3B — Secret Hash)** -> Add **only** to Authelia's SOPS file (`authelia/secrets.enc.env`):
     ```env
     GRAFANA_OIDC_CLIENT_SECRET_HASH=pbkdf2-sha512...
     ```

---

### Step 4: Generate `wg-easy` OIDC Client ID & Secret Pair
* **Purpose:** Authenticates `wg-easy` v15 as a confidential OIDC client during back-channel token exchanges.
* **Commands:**
  ```bash
  # 4A. Generate wg-easy's public Client ID
  docker exec authelia authelia crypto rand --length 64 --charset alphanumeric

  # 4B. Generate wg-easy's Client Secret (--random generates a 72-char password + PBKDF2 hash non-interactively)
  docker exec authelia authelia crypto hash generate pbkdf2 --variant sha512 --random
  ```
* **Where to Store:**
  1. **Client ID (from 4A — Public)** -> Add openly to **both** `authelia/config/configuration.yml` (`client_id:`) and `wireguard/docker-compose.yml` (`environment:`):
     ```yaml
     environment:
       - OAUTH_OIDC_CLIENT_ID=<wgeasy_client_id>
     ```
  2. **Random Password (from 4B — Secret)** -> Add **only** to `wg-easy`'s SOPS secret file (`wireguard/docker-compose.enc.env`):
     ```env
     OAUTH_OIDC_CLIENT_SECRET=<random_password_from_4B>
     ```
  3. **Digest (`$pbkdf2-sha512$...` from 4B — Secret Hash)** -> Add **only** to Authelia's SOPS file (`authelia/secrets.enc.env`):
     ```env
     WGEASY_OIDC_CLIENT_SECRET_HASH=pbkdf2-sha512...
     ```
---

## 3. Storage Mapping Matrix

| Cryptographic Primitive | Visibility | Authelia (`secrets.enc.env`) | Authelia (`configuration.yml` / Compose) | Grafana (`compose.yml` / SOPS) | `wg-easy` (`compose.yml` / SOPS) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **1. OIDC HMAC Secret** | **Secret** | **SOPS** (`AUTHELIA_..._HMAC_SECRET`) | `{{ env "..." }}` | — | — |
| **2. RSA 2048 Private Key** | **Secret** | — *(or Option B)* | **SOPS Binary** (`oidc_jwks.enc.pem`) | — | — |
| **3A. Grafana `client_id`** | **Public** | — | **Open YAML** (`clients[0].client_id`) | **Open Compose** (`GF_AUTH_..._CLIENT_ID`) | — |
| **3B. Grafana Plain Secret** | **Secret** | — | — | **SOPS** (`GF_AUTH_..._CLIENT_SECRET`) | — |
| **3B. Grafana PBKDF2 Hash** | **Secret** | **SOPS** (`GRAFANA_OIDC_CLIENT_SECRET_HASH`) | `{{ env "..." }}` | — | — |
| **4A. `wg-easy` `client_id`** | **Public** | — | **Open YAML** (`clients[1].client_id`) | — | **Open Compose** (`OAUTH_OIDC_CLIENT_ID`) |
| **4B. `wg-easy` Plain Secret** | **Secret** | — | — | — | **SOPS** (`OAUTH_OIDC_CLIENT_SECRET`) |
| **4B. `wg-easy` PBKDF2 Hash** | **Secret** | **SOPS** (`WGEASY_OIDC_CLIENT_SECRET_HASH`) | `{{ env "..." }}` | — | — |

---

## 4. Required Authelia Template Flag
Ensure `X_AUTHELIA_CONFIG_FILTERS=template` is set in `authelia/docker-compose.yml` under `environment:` so Authelia resolves all `{{ env "..." }}` and `{{ fileContent "..." }}` placeholders inside `configuration.yml` at startup.

---

## 5. End-to-End Lifecycle Sequence Diagrams

### A. GitOps Deployment & Secret Injection (`Git` -> `doco-cd` -> `Authelia`)
```mermaid
sequenceDiagram
    autonumber
    actor Dev as Developer (Git)
    participant Doco as doco-cd Runner
    participant Docker as Docker Engine
    participant Auth as Authelia Container

    Dev->>Doco: Push commit (secrets.enc.env + oidc_jwks.enc.pem)
    activate Doco
    Note over Doco: Decrypts SOPS files in memory<br/>using Age / PGP key
    Doco->>Docker: Run docker compose up -d
    deactivate Doco

    activate Docker
    Docker->>Auth: Inject env vars (HMAC + PBKDF2 hashes)
    Docker->>Auth: Mount /run/secrets/oidc_jwks_key (RAM)
    deactivate Docker

    activate Auth
    Note over Auth: Go template engine renders configuration.yml<br/>({{ env "..." }} & {{ fileContent "..." }})
    Auth->>Auth: Derive RSA public key & publish at /jwks.json
    deactivate Auth
```

### B. Live Runtime Usage — Where Each Key Is Used During Login
```mermaid
sequenceDiagram
    autonumber
    actor User as Browser
    participant App as Grafana / wg-easy
    participant Auth as Authelia IdP

    User->>App: Click "Login with Authelia (OIDC)"
    App-->>User: 302 Redirect to Authelia (+ client_id + PKCE challenge)

    User->>Auth: Submit Password + 2FA (+ client_id)
    activate Auth
    Note right of Auth: [KEY 1: client_id]<br/>Matches registered app & redirect_uris
    Note right of Auth: [KEY 2: hmac_secret]<br/>Signs short-lived Auth Code (code=XYZ)
    Auth-->>User: 302 Redirect to /callback?code=XYZ
    deactivate Auth

    User->>App: Deliver Authorization Code (code=XYZ)
    activate App
    App->>Auth: Back-channel POST /api/oidc/token<br/>(code=XYZ + Plain client_secret + PKCE verifier)

    activate Auth
    Note right of Auth: [KEY 3: client_secret]<br/>Verifies plain secret against PBKDF2 hash
    Note right of Auth: [KEY 4: RSA Private Key]<br/>Signs JWT ID Token ("Digital Passport")
    Auth-->>App: Return Signed ID Token (JWT) + Access Token
    deactivate Auth

    App->>Auth: Fetch RSA Public Key from /jwks.json
    Note left of App: Verifies RSA signature on ID Token<br/>& maps user/groups to local session
    App-->>User: Set local session cookie (Logged In)
    deactivate App
```
