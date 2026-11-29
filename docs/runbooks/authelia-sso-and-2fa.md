# Runbook: Authelia Identity Provider (SSO & 2FA)

This runbook documents the operational configuration, session lifecycle rules, Reverse Proxy `ForwardAuth` integration, user management commands, and troubleshooting procedures for **Authelia** (`https://home.lab`) on the TerraMaster F4-424 Pro NAS.

---

## 🎯 Architecture & Security Boundaries

Authelia acts as the centralized Identity Provider (IdP) protecting internal `*.home.lab` web applications behind **Nginx Proxy Manager**.

* **Network Micro-Segmentation**:
  * `authelia` attaches to both the shared **`proxy`** bridge network (to receive ForwardAuth sub-requests from NPM) and the isolated **`authelia-internal`** (`internal: true`) network.
  * `authelia-redis` (`redis:7-alpine`) attaches **only** to `authelia-internal` (`:6379`) and exposes zero ports to `proxy` or the NAS host, preventing compromised proxy apps from reading session tokens.
* **Zero-Trust Application Handoff**:
  * Protected backends (such as **Navidrome**) expose zero host ports (`4533` is internal-only on `proxy`) and trust the `Remote-User` header injected by NPM after Authelia approves the request (`ND_EXTAUTH_USERHEADER`).
* **Secrets & Configuration Management**:
  * Declarative YAML policies (`configuration.yml` and `users_database.yml`) are tracked in Git and reconciled by **Doco-CD**.
  * Sensitive cryptographic keys (`AUTHELIA_SESSION_SECRET`, `AUTHELIA_STORAGE_ENCRYPTION_KEY`, `AUTHELIA_IDENTITY_VALIDATION_RESET_PASSWORD_JWT_SECRET`, and Redis password) are encrypted with **Mozilla SOPS + `age`** in `secrets.enc.env`.

---

## ⏱️ Session Lifecycle & 2FA Behavior

Authelia issues an encrypted `authelia_session` cookie scoped to `.home.lab` backed by `authelia-redis`.

### How Session Timers Work
1. **Standard Login ("Remember me" unchecked)**:
   * **`inactivity: '2h'`**: Logs the user out after 2 hours with zero HTTP activity. *(Note: Active web apps like Navidrome that poll `/rest/getNowPlaying` every 60 seconds keep the session active until `expiration` is reached.)*
   * **`expiration: '12h'`**: Hard maximum session lifetime. Forces full re-authentication (password + 2FA) 12 hours after login regardless of activity.
2. **Persistent Login ("Remember me" checked)**:
   * **`remember_me` (Default: `'1M'`)**: If a user checks *"Remember me"* on the login form and `remember_me` is not overridden under `session.cookies`, Authelia extends the session for **1 month (`1M`)**, bypassing `inactivity` and `expiration`.
   * **Disabling Persistent Logins**: Add `remember_me: '-1'` inside the `session.cookies` entry for `home.lab` to hide the *"Remember me"* checkbox and strictly enforce the `12h` / `2h` timers.

### Known Behavior: PWA Manifest `401` Logs
* Browsers fetch `/app/manifest.webmanifest` in the background without sending session cookies (`credentials: "omit"`).
* Authelia logs these background fetches as `401` (`not authorized to user <anonymous>`). This does **not** affect user sessions, or it can be silenced by adding a `policy: 'bypass'` rule for `^/app/manifest\.webmanifest$` above `*.home.lab` in `access_control.rules`.

---

## 🔌 Nginx Proxy Manager `ForwardAuth` Template

Every protected Proxy Host in Nginx Proxy Manager (`https://192.168.1.110:81`) uses the following **Advanced → Custom Nginx Configuration** snippet to delegate authentication to Authelia v4.39+:

```nginx
location /internal/authelia/authz {
    internal;
    proxy_pass http://authelia:9091/api/authz/auth-request;

    ## Headers required by Authelia v4.39+ auth-request
    proxy_set_header X-Original-Method $request_method;
    proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
    proxy_set_header X-Forwarded-Method $request_method;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Host $http_host;
    proxy_set_header X-Forwarded-URI $request_uri;
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_set_header X-Request-ID $trace_id;
    proxy_set_header Content-Length "";
    proxy_set_header Connection "";

    proxy_pass_request_body off;
    proxy_http_version 1.1;
}

location / {
    access_log /data/logs/trace_access.log json_trace;
    auth_request /internal/authelia/authz;

    auth_request_set $user $upstream_http_remote_user;
    auth_request_set $groups $upstream_http_remote_groups;
    auth_request_set $name $upstream_http_remote_name;
    auth_request_set $email $upstream_http_remote_email;

    proxy_set_header Remote-User $user;
    proxy_set_header Remote-Groups $groups;
    proxy_set_header Remote-Name $name;
    proxy_set_header Remote-Email $email;

    proxy_set_header Host $http_host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Host $http_host;
    proxy_set_header X-Forwarded-Port 8443;
    proxy_set_header X-Request-ID $trace_id;
    add_header X-Request-ID $trace_id always;

    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $http_connection;
    proxy_cache_bypass $http_upgrade;

    auth_request_set $target_url $scheme://$http_host$request_uri;
    error_page 401 =302 https://home.lab/?rd=$target_url;

    proxy_pass $forward_scheme://$server:$port;
}
```

---

## 🛠️ Common Operational Tasks

### 1. Generate a New Argon2id Password Hash
When adding a user or rotating a password in `apps/tnas/infrastructure/security/authelia/config/users_database.yml`, generate a compliant Argon2id hash using the Authelia container:

```bash
docker run --rm authelia/authelia:4.39 authelia crypto hash generate argon2 --password 'YourStrongPasswordHere'
```
Copy the resulting `$argon2id$...` digest into `users_database.yml`, commit, and push to `main` for **Doco-CD** reconciliation.

### 2. Reset a Lost 2FA Device (TOTP / WebAuthn Passkey)
Because Authelia uses a `filesystem` notifier (`/config/notification.txt`) instead of an external SMTP server, 2FA reset links are written directly to the NAS host volume:
1. On the Authelia login screen (`https://home.lab`), click **Reset 2FA** / **Lost your device?**.
2. Read the generated one-time reset link over SSH on the TNAS:
   ```bash
   cat /Volume1/DockerAppsData/authelia/config/notification.txt
   ```
3. Open that URL in your browser to register a new authenticator app or Passkey.

### 3. Force-Logout All Active Sessions (Emergency Revocation)
To immediately invalidate every active browser session across all `*.home.lab` applications:

```bash
docker exec authelia-redis redis-cli FLUSHALL
```
All users will immediately be redirected to `https://home.lab` for full password + 2FA authentication on their next request.

---

## 🔍 Health Checks & Troubleshooting

### 1. Verify Container & Redis Health
```bash
# Check Authelia and Redis status
docker ps --filter "name=authelia"

# Confirm Authelia can reach Redis over authelia-internal
docker exec authelia-redis redis-cli ping
```

### 2. Test ForwardAuth Redirects via `curl`
```bash
# Unauthenticated requests must return HTTP 302 redirecting to auth.home.lab:8443
curl -k -I --resolve music.home.lab:8443:127.0.0.1 https://home.lab
```
Expected headers:
```http
HTTP/2 302
location: https://home.lab/?rd=https://home.lab/
```

### 3. Temporarily Inspect `200 OK` Authorizations in Grafana Loki
* At `log.level: 'info'`, Authelia logs only denied (`401`/`403`) requests and login/2FA events.
* To inspect successful `200 OK` ForwardAuth approvals during debugging:
  1. Set `log.level: 'debug'` in `config/configuration.yml` and deploy via Git.
  2. Query `{container="authelia"} | json` in **Grafana Explore → Loki**.
  3. Revert `log.level` back to `'info'` afterward to keep the 256 MB RAM Loki buffer clean.

### 4. Harmless Startup Warning (`Read-only file system`)
During startup, Authelia logs:
```text
chown: /config/configuration.yml: Read-only file system
chown: /config/users_database.yml: Read-only file system
```
This is expected because **Doco-CD** mounts Git-managed YAML configs as read-only (`:ro`) while `/config/db.sqlite3` and `/config/notification.txt` remain writable on `/Volume1/DockerAppsData/authelia/config`.
