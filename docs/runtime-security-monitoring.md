# Runtime Docker Security Monitoring & Config Reference (ADR-010)

**Infrastructure Stack:** TerraMaster F4-424 Pro NAS (`192.168.1.110`) • Docker Engine • `wollomatic/socket-proxy` • `docker-event-watcher` • Grafana Alloy • Loki • Grafana Alerting • `grafana-ntfy` • `ntfy`

---

## 1. The Big Picture (How It Works)

Think of **`docker-event-watcher`** as a **security camera pointed at our Docker Engine**.

Previously, **Grafana Alloy** only collected what our applications printed to their console output (`stdout` logs—such as *"Navidrome started"* or *"Reverse proxy served a request"*). If an unauthorized actor gained access to our NAS and ran `docker exec -it navidrome /bin/sh` or started a rogue container, the applications themselves would not log that activity—leaving us blind to control-plane changes.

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

## 3. Deep Dive: Configuration Files & How Every Setting Works

### A. Socket Proxy (`apps/tnas/infrastructure/networksecurity/socket-proxy/docker-compose.yml`)
Instead of mounting `/var/run/docker.sock` into monitoring or proxy containers (which grants full root control over the NAS), only `socket-proxy` mounts the socket read-only and exposes a filtered HTTP API over an isolated bridge network (`socket-proxy`).

| Setting | What It Does | Why It Matters |
| :--- | :--- | :--- |
| `-allowfrom=alloy,docker-event-watcher` | Resolves container hostnames via Docker internal DNS and drops connections from any other container IP. | Even if another container joins the `socket-proxy` network, its requests are rejected. *(Add `,traefik` here when migrating to Traefik v3.)* |
| `-allowHEAD=/_ping` | Permits the Docker CLI/Go SDK to negotiate the API version on initial handshake. | Required before `docker events` opens its HTTP stream. |
| `-allowGET=(/_ping\|/v1\.[0-9]+/(containers/...\|networks\|events\|version\|_ping))` | Whitelists read-only container discovery, network metadata, and event streaming. | Implicitly blocks `/logs`, `/archive`, `/exec`, `/secrets`, and all `POST`/`PUT`/`DELETE` mutations. |
| `internal: true` (under `networks.socket-proxy`) | Blocks all external/internet routing on the `socket-proxy` bridge network. | Guarantees API traffic never leaves the NAS host. |

---

### B. Docker Event Watcher (`apps/tnas/observability/monitoring/docker-compose.yml`)
A minimal, hardened `docker:27-cli` container whose sole job is streaming JSON events from `socket-proxy` to `stdout`.

| Setting | What It Does | Why It Matters |
| :--- | :--- | :--- |
| `user: "65534:65534"` | Runs as the unprivileged `nobody` user with zero host volume mounts. | Eliminates container privilege escalation risk. |
| `read_only: true` + `cap_drop: [ALL]` | Locks the root filesystem and strips all Linux kernel capabilities. | Complies with CIS Docker Benchmark rules (`CL-0006`, `CL-0007`). |
| `DOCKER_HOST=tcp://socket-proxy:2375` | Points the Docker CLI at `socket-proxy` instead of looking for a local Unix socket. | Routes all API calls through our regex-filtered gateway. |
| `DOCKER_CONFIG=/tmp/.docker` | Redirects the Docker CLI's config directory to our ephemeral `tmpfs` mount. | Prevents the CLI from failing or warning when trying to create `/.docker` on a `read_only: true` root filesystem. |
| `command: ["events", "--filter", "type=container", "--filter", "type=volume", "--filter", "type=network", "--format", "{{json .}}"]` | Subscribes to container, volume, and network lifecycle events and prints each event as one compact JSON line. | Single-line JSON is parsed natively by Alloy and Loki (`\| json`). |
| `healthcheck: ["CMD-SHELL", "kill -0 1"]` | Verifies that PID 1 (`docker events`) is alive without making extra API calls. | Avoids spawning periodic `docker version` checks that could fail if unversioned `/version` calls are blocked by `socket-proxy`. |
| `networks: [socket-proxy]` | Attaches the container to the external `socket-proxy` network. | Must match the exact `name: socket-proxy` defined in the Socket Proxy Compose stack. |

---

### C. Grafana Stack, Configs & Declarative Datasources (`apps/tnas/observability/monitoring/`)
Doco-CD reconciles this stack directly from Git. Every file mounted via Docker Compose `configs:` is resolved relative to the `docker-compose.yml` directory (`./`).

| File / Config Key | Container Target | Purpose & Key Details |
| :--- | :--- | :--- |
| `loki-config.yaml` (`loki_config`) | `/etc/loki/loki-config.yaml` | Configures Loki with a **12-hour rolling retention window** backed by a `256M` RAM `tmpfs` (`/loki`), preventing continuous log writes from wearing out NAS drives. |
| `config.alloy` (`alloy_config`) | `/etc/alloy/config.alloy` | Discovers containers via `socket-proxy:2375` and tails their JSON logs read-only from `/var/lib/docker/containers` into Loki. |
| `grafana-datasources.yaml` (`grafana_datasources_provider`) | `/etc/grafana/provisioning/datasources/datasources.yaml` | Declaratively provisions **Loki** (`uid: loki`) and **Prometheus** (`uid: prometheus`). Locking UIDs in Git eliminates manual UI setup and ensures alert rules never break on bare-metal rebuilds. |
| `grafana-dashboards.yaml` (`grafana_dashboards_provider`) | `/etc/grafana/provisioning/dashboards/tnas.yaml` | Automatically loads JSON dashboards from `./dashboards` into Grafana on startup. |
| `security-alerts.yaml` (`grafana_security_alerts`) | `/etc/grafana/provisioning/alerting/security-alerts.yaml` | Defines the LogQL alert rules evaluated every 60 seconds against `datasourceUid: loki`. |

#### How Grafana Injects Its Admin Password Securely
Instead of passing `GF_SECURITY_ADMIN_PASSWORD` in plain environment variables (which exposes secrets in `docker inspect`), Grafana uses a custom entrypoint wrapper:
1. Reads the decrypted SOPS secret from `/run/secrets/grafana_admin_password` into process memory.
2. Uses `exec /run.sh` to replace the wrapper shell with Grafana's Go binary so Grafana remains **PID 1** and handles `SIGTERM` shutdown signals cleanly.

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

## 5. Operational Runbook: Maintenance & Verification

### Muting Alerts During Planned Maintenance
When intentionally SSHing into the NAS to debug a container using `docker exec`:
1. Open **Grafana (`https://karthikeyan-home-lab.com`) → Alerting (Bell icon) → Silences**.
2. Click **Create silence**, set the duration to `30m`, add the matcher `alertname = Runtime Security: docker exec detected in container`, and save to suppress expected maintenance noise.

### Quick End-to-End Smoke Test
To verify the entire pipeline (`Docker Engine → Socket Proxy → Event Watcher → Alloy → Loki → Grafana → ntfy`) works after deployment:
1. Run a harmless one-off command inside any running container:
   ```bash
   docker exec navidrome true
   ```
2. Within **60 seconds**, confirm a critical notification arrives on your phone via **ntfy** showing `Action: exec_start` for `navidrome`.
