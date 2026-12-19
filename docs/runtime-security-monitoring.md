# Runtime Docker Security Monitoring & Alerting Guide (ADR-010)

**Infrastructure Stack:** TerraMaster NAS (`192.168.1.110`) • Docker Engine • `wollomatic/socket-proxy` • `docker-event-watcher` • Grafana Alloy • Loki • Grafana Alerting • `grafana-ntfy` • `ntfy`

---

## 1. The Big Picture (How It Works)

We can think of **`docker-event-watcher`** as a **security camera pointed at our Docker Engine**.

Previously, **Grafana Alloy** only collected what our applications printed to their console output (`stdout` logs—such as *"Navidrome started"* or *"Traefik served a request"*). If an unauthorized actor gained access to our NAS and ran `docker exec -it navidrome /bin/sh` or started a rogue container, the applications themselves would not log that activity—leaving us blind to control-plane changes.

With **ADR-010**, four lightweight components work together like a relay race to catch suspicious Docker actions in under 60 seconds:

1. **Docker Engine (`docker.sock`):** Records every administrative action on our NAS (`exec_start`, `create`, `start`, `die`, `mount`).
2. **Socket Proxy (`wollomatic/socket-proxy:2375`):** Acts as a strict one-way security boundary—it allows `docker-event-watcher` to *observe* those events while blocking any mutating actions or secret reads.
3. **Docker Event Watcher (`docker-event-watcher`):** Listens to `socket-proxy` and prints every Docker event to its own `stdout` as a single-line JSON message.
4. **Alloy → Loki → Grafana → `ntfy`:** Because **Grafana Alloy** already collects logs from every container on our NAS, it automatically picks up those JSON events, ships them to **Loki**, and **Grafana** pushes a mobile notification via **`ntfy`** whenever a security rule matches.

---

## 2. End-to-End Event & Alert Flow Diagram

```mermaid
sequenceDiagram
    autonumber
    actor User as 👤 Operator or Attacker
    participant Docker as 🐳 Docker Engine<br/>(/var/run/docker.sock)
    participant Sock as 🛡️ Socket Proxy<br/>(:2375 Read-Only)
    participant Watcher as 👁️ docker-event-watcher<br/>(UID 65534, read_only)
    participant Alloy as 🚚 Grafana Alloy<br/>(Log Collector)
    participant Loki as 🗄️ Grafana Loki<br/>(12h RAM Store)
    participant Grafana as 🚨 Grafana Alerting<br/>(Evaluates every 1m)
    participant Phone as 📱 Mobile Device<br/>(grafana-ntfy -> ntfy)

    Note over Watcher,Sock: Continuous Read-Only Event Stream
    Watcher->>Sock: GET /v1.47/events (Filter: container, volume, network)
    Sock->>Docker: Proxy read-only event stream
    Docker-->>Sock: Stream open

    Note over User,Phone: Live Security Event (e.g., docker exec)
    User->>Docker: Runs: docker exec -it navidrome /bin/sh
    Docker-->>Sock: Emits JSON event (Action: exec_start, Actor: navidrome)
    Sock-->>Watcher: Forwards JSON event
    Watcher->>Watcher: Prints single-line JSON to stdout

    Note over Watcher,Loki: Existing Telemetry Pipeline (Zero Config Needed)
    Alloy->>Watcher: Tails container JSON log file (:ro)
    Alloy->>Loki: Pushes log (container="docker-event-watcher", host="tnas")

    Note over Loki,Phone: Alert Evaluation & Mobile Push (< 60s)
    Grafana->>Loki: LogQL Query: Action=~"exec_start.*"
    Loki-->>Grafana: Match found (count > 0)
    Grafana->>Phone: Fires Webhook -> grafana-ntfy -> ntfy WSS Push
```

---

## 3. Repository File Responsibilities

| File Path | Role in the Pipeline |
| :--- | :--- |
| `apps/tnas/infrastructure/networksecurity/socket-proxy/docker-compose.yml` | Adds `docker-event-watcher` to `-allowfrom` so Socket Proxy trusts its connection. |
| `apps/tnas/observability/monitoring/docker-compose.yml` | Runs the hardened `docker-event-watcher` container (`65534:65534`, `read_only: true`, `cap_drop: ALL`) and mounts the alert rules into Grafana. |
| `apps/tnas/observability/monitoring/security-alerts.yaml` | Defines the two LogQL rules (`docker-exec-detected` and `docker-container-spawned`) that scan Loki every 60 seconds. |
| `docs/adr/ADR-010-runtime-audit-logging.md` | Documents *why* we chose this lightweight Docker event watcher on TerraMaster TOS instead of kernel eBPF tools (which are deferred until our Talos Linux migration). |

---

## 4. What Triggers an Alert (and How We Exclude Our Own Containers)

We monitor two specific behaviors in `security-alerts.yaml`:

### Alert 1: `docker-exec-detected` (Critical Severity)
* **What it catches:** Any `exec_start` event across **all** containers on our NAS (such as `docker exec -it navidrome /bin/sh`).
* **Why we filter `exec_start` only:** Every `docker exec` command emits two events back-to-back (`exec_create` followed immediately by `exec_start`). Matching only `exec_start.*` ensures we receive **one** clean notification per command instead of duplicate alerts.
* **Why Doco-CD never triggers this:** Doco-CD updates containers by recreating them (`stop` → `rm` → `create` → `start`), never by running `docker exec`.

### Alert 2: `docker-container-spawned` (Warning Severity)
* **What it catches:** Any ad-hoc container created outside Docker Compose / Doco-CD (such as someone manually running `docker run -d alpine ...` on the NAS).
* **How our legitimate containers are automatically excluded (Zero-Maintenance Allowlist):**
  We do **not** need to maintain a hardcoded list of container names in `security-alerts.yaml`. Instead, we rely on the metadata stamp that Docker Compose automatically attaches to every managed container:

  1. **Docker Compose adds a hidden label automatically:** Whenever **Doco-CD** deploys any `docker-compose.yml` file in our repository, Docker Compose automatically injects the label `com.docker.compose.project` (set to the Compose project/folder name, such as `monitoring` or `traefik`) onto the container.
  2. **Comparing a Doco-CD container vs. a rogue container in Loki:**
     * **Legitimate Doco-CD container creation event:**
       ```json
       {
         "Action": "create",
         "Actor": {
           "Attributes": {
             "name": "navidrome",
             "com.docker.compose.project": "media"
           }
         }
       }
       ```
     * **Unauthorized ad-hoc `docker run` container creation event:**
       ```json
       {
         "Action": "create",
         "Actor": {
           "Attributes": {
             "name": "suspicious-alpine"
           }
         }
       }
       ```
       *(Notice `com.docker.compose.project` is completely absent.)*
  3. **How Loki filters it:** When Loki parses the JSON log (`| json`), nested fields become underscore-separated labels (`Actor_Attributes_com_docker_compose_project`). Our LogQL rule checks:
     * `| Actor_Attributes_com_docker_compose_project=""` → Only match containers where the Compose project stamp is empty.
     * `| Actor_Attributes_name!~"renovate.*"` → Also ignore ephemeral helper containers spawned by Renovate during scheduled dependency updates.

  Because of these two filters, adding a brand-new service to our Git repository and deploying it via Doco-CD will **never** cause false alarms, while any unmanaged `docker run` command triggers an alert immediately.

---

## 5. Operational Tip: Muting Alerts During Planned Maintenance

When we intentionally SSH into our NAS to debug a container using `docker exec`:
1. Open **Grafana (`https://home.lab`) → Alerting (Bell icon) → Silences**.
2. Click **Create silence**, set the duration to `30m`, add the matcher `alertname = Runtime Security: docker exec detected in container`, and save to suppress expected maintenance noise.
