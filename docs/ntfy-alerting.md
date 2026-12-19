# Self-Hosted Push Notifications (`ntfy` + `grafana-ntfy`)

* **Stack Path:** `apps/tnas/infrastructure/telemetry/ntfy/docker-compose.yml`
* **Networks:** `proxy` (external ingress/Grafana link) & `ntfy-internal` (isolated bridge)
* **Endpoints:** `https://karthikeyan-home-lab.com` (Mobile Client) | `http://grafana-ntfy:8080` (Internal Webhook)
* **Secrets:** `apps/tnas/infrastructure/telemetry/ntfy/docker-compose.enc.env` (SOPS + age)

---

## 1. Overview & Threat Model

Home-lab alerting traditionally relies on external SMTP relays (Brevo, Gmail) or third-party cloud push providers (`ntfy.sh`, Pushover). Both approaches introduce privacy and operational risks:

1. **Credential & Metadata Leakage:** SMTP integrations require storing personal email addresses or third-party API keys on the host, while public push topics expose alert payloads and metadata if a topic name is guessed.
2. **External SaaS Dependency:** Relying on external mail relays or cloud brokers introduces rate limits, DMARC spam filtering issues, and outbound internet dependencies for local infrastructure alerts.

To keep alerting 100% private, zero-cost, and self-contained behind the WireGuard perimeter, this stack deploys **`binwiederhier/ntfy`** paired with **`academo/grafana-ntfy`**—a lightweight Go webhook middleware that translates Grafana's raw Alertmanager JSON payloads into clean, human-readable mobile push notifications.

---

## 2. Architecture & Request Flow

```text
┌─────────────────────┐      HTTP :8080      ┌──────────────────────┐      HTTP :80       ┌──────────────────────┐
│      Grafana        │ ───────────────────► │     grafana-ntfy     │ ──────────────────► │         ntfy         │
│ (Alertmanager Rule) │     (proxy net)      │  • Parses JSON alert │ (ntfy-internal net) │  • Write-only ACL    │
└─────────────────────┘                      │  • Formats emojis    │                     │  • SQLite cache      │
                                             └──────────────────────┘                     └──────────┬───────────┘
                                                                                                     │
┌─────────────────────┐     WireGuard VPN    ┌──────────────────────┐     HTTPS/WSS :8443            │
│   📱 Mobile App     │ ◄─────────────────── │ Nginx Proxy Manager  │ ◄──────────────────────────────┘
│ (ntfy subscriber)   │   (UDP :51820)       │   & Blocky DNS       │     (proxy net)
└─────────────────────┘                      └──────────────────────┘
```

### Multi-Layer Defense
1. **Zero Public Exposure:** Neither `ntfy` nor `grafana-ntfy` publishes host ports. Mobile clients reach `https://karthikeyan-home-lab.com` exclusively through the encrypted **WireGuard** tunnel, resolved locally by **Blocky DNS** (`192.168.1.110`) and terminated by **Nginx Proxy Manager**.
2. **Network Micro-Segmentation:** `grafana-ntfy` communicates with `ntfy` over an isolated `ntfy-internal` bridge network. Only `grafana-ntfy` attaches to `proxy` to receive internal Grafana webhooks, and only `ntfy` attaches to `proxy` for reverse-proxy WebSocket ingress.
3. **Default-Deny & Least-Privilege ACLs (`deny-all`):** Anonymous access is globally disabled (`NTFY_AUTH_DEFAULT_ACCESS=deny-all`). Grafana authenticates as a dedicated non-admin service account (`grafana-bot`) restricted strictly to `write-only` access on the `grafana-alerts` topic—preventing it from reading messages, subscribing to topics, or modifying server users.
4. **RAM-Mounted SOPS Secrets (`CL-0020`):** The `grafana-bot` password is encrypted at rest in Git via SOPS + age (`docker-compose.enc.env`), mounted read-only at `/run/secrets/ntfy_password`, and injected into process memory at container boot without appearing in `environment:` or `docker inspect`.

### How Webhook Alerting & Push Delivery Actually Work

Grafana **never** connects directly to the mobile device or sends emails. Instead, alert delivery is decoupled into three stages:

1. **Grafana Fires a Webhook (`POST /`):** When a Prometheus or Loki alert rule breaches its threshold for the configured pending duration, Grafana's Alertmanager sends an HTTP `POST` containing the full alert state JSON to `http://grafana-ntfy:8080`.
2. **`grafana-ntfy` Translates & Authenticates:** The bridge extracts the alert status (`firing` / `resolved`), title, summary annotations, and priority, attaches status emojis, and forwards a clean `POST /grafana-alerts` request over `ntfy-internal` using HTTP Basic Auth (`grafana-bot`).
3. **`ntfy` Queues & Streams via WebSockets:** `ntfy` validates `grafana-bot`'s `write-only` ACL, persists the message in `/Volume1/DockerAppsData/ntfy/cache/cache.db` (so alerts survive temporary phone disconnects), and pushes it instantly over an active WebSocket stream to authenticated mobile subscribers (`carthy_k`).

### Sequence Diagram: Alert Evaluation, Formatting & Mobile Delivery

```mermaid
sequenceDiagram
    autonumber
    actor Phone as 📱 Mobile Client<br/>(ntfy App)
    participant WG as 🛡️ WireGuard VPN<br/>(UDP :51820)
    participant DNS as 🔍 Blocky DNS<br/>(Local :53)
    participant NPM as 🌐 Nginx Proxy Manager<br/>(HTTPS/WSS :8443)
    participant NTFY as 🔔 ntfy Server<br/>(Internal :80)
    participant Bridge as 🔄 grafana-ntfy<br/>(Internal :8080)
    participant Graf as 📊 Grafana<br/>(Alertmanager :3000)

    rect rgb(30, 41, 59)
        Note over Phone,NTFY: Stage 1: Zero-Trust Mobile Subscription (WebSocket Stream)
        Phone->>WG: Establish encrypted WireGuard tunnel
        Phone->>DNS: Query A record for ntfy.karthikeyan-home-lab.com
        DNS-->>Phone: 192.168.1.110
        Phone->>NPM: WSS Subscribe https://karthikeyan-home-lab.com
        NPM->>NTFY: Proxy WebSocket connection (proxy net, Authelia bypassed)
        NTFY-->>Phone: 101 Switching Protocols (Live push stream active)
    end

    rect rgb(30, 27, 75)
        Note over Graf,Bridge: Stage 2: Alert Rule Evaluation & Webhook Dispatch
        Graf->>Graf: Prometheus / Loki alert rule breaches threshold
        Graf->>Bridge: HTTP POST http://grafana-ntfy:8080 (Alertmanager JSON payload)
        Bridge->>Bridge: Parse JSON, format summary & add firing/resolved emojis
    end

    rect rgb(69, 26, 3)
        Note over Bridge,NTFY: Stage 3: Least-Privilege Authentication & Message Caching
        Bridge->>NTFY: HTTP POST http://ntfy/grafana-alerts (Basic Auth: grafana-bot)
        NTFY->>NTFY: Verify write-only ACL on grafana-alerts & write to cache.db
        NTFY-->>Bridge: 200 OK
        Bridge-->>Graf: 200 OK
    end

    rect rgb(6, 78, 59)
        Note over NTFY,Phone: Stage 4: Real-Time Push Notification Delivery
        NTFY-->>NPM: Push formatted notification frame over WebSocket
        NPM-->>WG: Forward encrypted TLS packet
        WG-->>Phone: Deliver push alert to device notification tray
    end
```

---

## 3. Configuration Reference

### `ntfy` Environment Variables (`ntfy/docker-compose.yml`)

| Variable | Value | Purpose |
| :--- | :--- | :--- |
| `TZ` | `Europe/Stockholm` | Aligns server timestamps and log entries with local NAS time. |
| `NTFY_BASE_URL` | `https://karthikeyan-home-lab.com` | External URL used to construct valid attachment and web UI links. |
| `NTFY_CACHE_FILE` | `/var/cache/ntfy/cache.db` | Persistent SQLite database queuing missed alerts while mobile clients are offline. |
| `NTFY_AUTH_FILE` | `/var/lib/ntfy/user.db` | Persistent SQLite database storing users, password hashes, and topic ACLs. |
| `NTFY_AUTH_DEFAULT_ACCESS` | `deny-all` | Enforces zero-trust default deny on all topics for unauthenticated requests. |
| `NTFY_BEHIND_PROXY` | `true` | Instructs `ntfy` to trust `X-Forwarded-*` headers from Nginx Proxy Manager. |

### `grafana-ntfy` CLI Flags (`ntfy/docker-compose.yml`)

| Flag | Value | Purpose |
| :--- | :--- | :--- |
| `-ntfy-url` | `http://ntfy/grafana-alerts` | Internal `ntfy-internal` endpoint and target topic name. |
| `-username` | `grafana-bot` | Dedicated non-admin service account for Grafana webhook publishing. |
| `-password` | *(from `/run/secrets/ntfy_password`)* | Extracted at boot from SOPS-decrypted RAM secret into process memory. |

### Access Control Matrix (`ntfy user list`)

| User | Role | Topic Permissions | Purpose |
| :--- | :--- | :--- | :--- |
| `carthy_k` | `admin` | `*` (`read-write`) | Mobile app subscriber and server administrator. |
| `grafana-bot` | `user` | `grafana-alerts` (`write-only`) | Restricted webhook publisher used by `grafana-ntfy`. |
| `*` (anonymous) | `anonymous` | None (`deny-all`) | Blocks all unauthenticated reads and writes. |
