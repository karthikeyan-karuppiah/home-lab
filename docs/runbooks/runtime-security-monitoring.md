# Runtime Docker Security Monitoring & Mobile Alerting Guide (ADR-010)

**Host Environment:** TerraMaster F4-424 Pro (`192.168.1.110`) • **GitOps Engine:** Doco-CD • **Telemetry Stack:** Socket Proxy • Docker Event Watcher • Grafana Alloy • Loki • Grafana Unified Alerting • `grafana-ntfy` • `ntfy`

---

## 1. Why This System Exists (The Blind Spot We Solved)

Previously, **Grafana Alloy** only collected standard application output (`stdout`/`stderr`) from our containers—such as web server access logs or startup banners. If someone accessed our NAS and ran an interactive shell inside a container (`docker exec -it navidrome /bin/sh`) or launched a rogue container (`docker run -d alpine ...`), the applications themselves would never log that event.

With **ADR-010**, we added a lightweight, read-only security camera pointed directly at the Docker Engine control plane. Every container lifecycle and command execution event is captured as structured JSON, shipped into Loki, evaluated every 60 seconds by Grafana, and pushed to our phone over WireGuard via `ntfy`.

---

## 2. End-to-End Architecture & Data Flow

Six components pass every Docker Engine event along like a relay race:

```mermaid
sequenceDiagram
    autonumber
    participant User as 👤 Operator or Attacker
    participant Docker as 🐳 Docker Engine<br/>(/var/run/docker.sock)
    participant Sock as 🛡️ Socket Proxy<br/>(:2375 Read-Only)
    participant Watcher as 👁️ docker-event-watcher<br/>(UID 65534, read_only)
    participant Alloy as 🚚 Grafana Alloy<br/>(Log Collector)
    participant Loki as 🗄️ Grafana Loki<br/>(12h RAM Store)
    participant Grafana as 🚨 Grafana Alerting<br/>(Evaluates every 1m)
    participant Bridge as 🌉 grafana-ntfy<br/>(Webhook Translator)
    participant Phone as 📱 ntfy -> iPhone<br/>(Topic: grafana-alerts)

    Note over Watcher,Sock: Continuous Read-Only Event Stream
    Watcher->>Sock: GET /v1.47/events (container, volume, network)
    Sock->>Docker: Proxies read-only event stream

    Note over User,Phone: Live Security Event (e.g., docker exec)
    User->>Docker: Runs: docker exec -it navidrome /bin/sh
    Docker-->>Sock: Emits JSON event (Action: exec_start)
    Sock-->>Watcher: Forwards JSON event
    Watcher->>Watcher: Prints single-line JSON to stdout

    Note over Watcher,Loki: Automatic Log Ingestion
    Alloy->>Watcher: Tails container JSON log file (:ro)
    Alloy->>Loki: Pushes log (container="docker-event-watcher", host="tnas")

    Note over Loki,Phone: Alert Evaluation & Mobile Push (< 60s)
    Grafana->>Loki: Instant LogQL Query (datasourceUid: loki)
    Loki-->>Grafana: Match found (count > 0)
    Grafana->>Bridge: HTTP POST http://grafana-ntfy:8080
    Bridge->>Phone: Publishes to http://ntfy/grafana-alerts (WSS Push)
```

---

## 3. Repository File Map (Zero-ClickOps GitOps)

Every piece of this pipeline is declaratively stored in Git and reconciled by **Doco-CD**, ensuring the entire setup survives a bare-metal NAS rebuild without manual UI configuration:

* **`apps/tnas/infrastructure/networksecurity/socket-proxy/docker-compose.yml`** (`socket-proxy`)
  * Authorizes `docker-event-watcher` in `-allowfrom` so it can read `/events` over TCP `:2375` without ever mounting `/var/run/docker.sock`.
* **`apps/tnas/infrastructure/telemetry/observability/docker-event-watcher/docker-compose.yml`** (`docker-event-watcher`)
  * Runs `docker events --format '{{json .}}'` as an unprivileged read-only container (`65534:65534`, `cap_drop: ALL`, `read_only: true`).
  * Attached to two networks: `socket-proxy` (to reach the filtered Docker API) and `proxy` (so Grafana Alloy's `discovery.docker` assigns it a bridge IP and tails its JSON log file).
* **`apps/tnas/infrastructure/telemetry/observability/monitoring/grafana-datasources.yaml`** (`grafana` Datasources)
  * Provisions Loki and Prometheus declaratively and locks their UIDs to **`loki`** and **`prometheus`** so alert queries never break across rebuilds.
* **`apps/tnas/infrastructure/telemetry/observability/monitoring/security-alerts.yaml`** (`grafana` Alert Rules)
  * Defines the two LogQL security rules (`docker-exec-detected` and `docker-container-spawned`) evaluated every 1 minute.
* **`apps/tnas/infrastructure/telemetry/observability/monitoring/notification-policies.yaml`** (`grafana` Routing)
  * Provisions the **`grafana-ntfy`** webhook contact point (`http://grafana-ntfy:8080`) and configures it as the default receiver for all firing alerts.
* **`apps/tnas/infrastructure/telemetry/ntfy/docker-compose.yml`** (`grafana-ntfy` + `ntfy`)
  * Translates Grafana's webhook JSON into a formatted mobile push notification and publishes it as `grafana-bot` to the **`grafana-alerts`** topic on `ntfy`.

---

## 4. Alert Rules & How False Alarms Are Excluded

Without careful LogQL filtering, routine automation on our NAS would constantly trigger false notifications. Both rules in `security-alerts.yaml` use `queryType: instant`, `noDataState: OK`, and `sum by (...)` aggregation so Grafana receives a single uniquely-labeled time series per container.

### Rule 1: `docker-exec-detected` (Critical Severity)
* **What it catches:** Interactive shells (`/bin/sh`, `/bin/bash`) or unexpected commands executed inside any running container via `docker exec`.
* **How noise is prevented:**
  1. **Deduplicating `exec_create` + `exec_start`:** Every `docker exec` emits `exec_create` followed immediately by `exec_start`. Matching only `Action=~"exec_start.*"` ensures **one** alert per command.
  2. **Excluding built-in container `HEALTHCHECK` probes:** Docker executes container healthchecks internally via `exec_start`. We explicitly filter out our stack's routine healthcheck commands via `Action!~`:
     * `redis-cli ping` (`authelia-redis`)
     * `/app/blocky healthcheck` (`blocky`)
     * `/app/doco-cd healthcheck` & `/doco-cd healthcheck` (`doco-cd`)
     * `docker version.*` & `/bin/sh -c kill -0 1` (`docker-event-watcher`)
     * `.*wg show.*` (`wg-easy`)

### Rule 2: `docker-container-spawned` (Warning Severity)
* **What it catches:** Ad-hoc containers created outside Docker Compose / Doco-CD (such as manual `docker run` commands).
* **How noise is prevented (Zero-Maintenance Allowlist):**
  1. **Compose Project Metadata Stamp:** Whenever Doco-CD deploys any `docker-compose.yml` file, Docker Compose automatically stamps the container with `com.docker.compose.project`. Our rule checks `| Actor_Attributes_com_docker_compose_project=""` so every legitimate Compose service is ignored automatically without maintaining a hardcoded list of container names.
  2. **Renovate Ephemeral Containers:** Checks `| Actor_Attributes_name!~"renovate.*"` so temporary helper containers spawned during scheduled dependency scans do not trigger warnings.

---

## 5. Day-2 Operations & Troubleshooting Runbook

### Mobile App Subscription (`ntfy` on iOS / Android)
* **VPN Requirement:** Connect to WireGuard (`UDP 51820`) first—`ntfy` is never exposed to the public internet.
* **Server URL:** `https://karthikeyan-home-lab.com` (authenticate with your personal `ntfy` user credentials).
* **Subscribed Topic:** **`grafana-alerts`** (must match `-ntfy-url="http://ntfy/grafana-alerts"` in `ntfy/docker-compose.yml`).

### Muting Alerts During Planned Maintenance
Before intentionally SSHing into the NAS to debug a container with `docker exec`:
1. Open **Grafana (`https://karthikeyan-home-lab.com`) → Alerting (Bell icon) → Silences**.
2. Click **Create silence**, set duration to `30m`, add matcher `alertname = Runtime Security: docker exec detected in container`, and save.

### Adding a New Service With a `HEALTHCHECK` Later
If you deploy a new container to the repository and start receiving `exec_start` alerts for its automated `HEALTHCHECK`:
1. Copy the exact `Action` string from the `ntfy` notification on your phone.
2. Append `|<new-healthcheck-pattern>` inside the `Action!~` regex in `security-alerts.yaml` and push to `main`.

### Common Issues & Quick Fixes
* **`docker-event-watcher` logs `403 Forbidden` after a NAS reboot:**
  * `wollomatic/socket-proxy` resolves container names in `-allowfrom` via Docker internal DNS at startup. If `socket-proxy` booted before `docker-event-watcher`, run `docker restart socket-proxy` on the NAS to refresh its DNS cache.
* **Grafana Explore "Live" button stops with `undefined`:**
  * Nginx Proxy Manager blocks WebSocket upgrades on `/api/live/ws`. Use **Run query** (`Shift + Enter`) with a relative time range (e.g., **Last 15 minutes**) instead of Live Tailing. (WebSockets will work natively after the planned Traefik v3 migration in ADR-004.)
* **Duplicate webhook entries in Grafana Contact Points UI:**
  * If a manual UI contact point named `grafana-ntfy` existed before `notification-policies.yaml` was provisioned, remove the non-provisioned entry in **Alerting → Notification configuration** so only the single `Provisioned` webhook remains.
