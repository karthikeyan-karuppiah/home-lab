# Docker Socket Proxy (`wollomatic/socket-proxy`)

* **Stack Path:** `apps/tnas/infrastructure/networksecurity/socket-proxy/docker-compose.yml`
* **Network:** `socket-proxy` (internal-only Docker bridge network)
* **Endpoint:** `http://socket-proxy:2375`
* **Related ADRs:** [ADR-007](adr/007-wollomatic-socket-proxy.md), [ADR-004](adr/004-traefik-over-nginx-proxy-manager.md)

---

## 1. Overview & Threat Model

In this home-lab cluster, infrastructure tools such as **Grafana Alloy** (and later **Traefik v3**) need dynamic awareness of running containers. Mounting `/var/run/docker.sock` directly into consumer containers—even with `:ro` permissions—introduces two critical vulnerabilities:

1. **POSIX Socket Bypass:** Bind-mounting a Unix domain socket with `:ro` only blocks filesystem metadata edits (`rm`, `chmod`). Socket communication relies on `send()` and `recv()` system calls, allowing any compromised container to send arbitrary write commands (`POST /containers/create`, `POST /exec`) to the Docker daemon.
2. **Read-Only Exfiltration (`GET /archive`):** Even if write verbs are blocked, unrestricted `GET` access exposes `/containers/{id}/archive`, allowing an attacker to download TLS certificates, environment configs, or secrets from any running container.

To eliminate direct socket exposure while satisfying strict `compose-lint` and Trivy CVE checks, all read-only Docker API consumers connect through **`wollomatic/socket-proxy`**—a `from-scratch` Go binary with zero OS dependencies, no shell, and strict regular-expression endpoint filtering.

---

## 2. Architecture & Request Flow

```text
┌─────────────────────┐        TCP :2375         ┌────────────────────────┐      :ro Socket      ┌──────────────────────┐
│   Grafana Alloy     │ ───────────────────────► │ wollomatic/socket-proxy│ ───────────────────► │ /var/run/docker.sock │
│ (and Traefik v3)    │   (socket-proxy net)     │  • Client IP/DNS check │                      │   (Docker Daemon)    │
└─────────────────────┘                          │  • HTTP Method check   │                      └──────────────────────┘
                                                 │  • Path Regex check    │
                                                 └────────────────────────┘
```

### Multi-Layer Defense
1. **Network Micro-Segmentation:** `socket-proxy` attaches exclusively to the `socket-proxy` bridge network (`internal: true`), completely isolated from external routing and the `proxy` ingress network.
2. **Client Authorization (`-allowfrom`):** On every request, `socket-proxy` resolves the allowed container hostnames (`alloy`) via Docker's embedded DNS and drops connections from any other source IP.
3. **Method & Path Allowlisting:** Only `HEAD` and `GET` requests matching exact discovery endpoints are forwarded to the Docker daemon. All `POST`, `PUT`, `DELETE`, `/exec`, `/logs`, and `/archive` paths return `403 Forbidden` or `405 Method Not Allowed`.
4. **Direct File Log Tailing (`loki.source.file`):** Alloy uses `socket-proxy` strictly for lightweight metadata discovery (`discovery.docker`) and tails container stdout/stderr directly from `/var/lib/docker/containers:ro`. This avoids long-lived HTTP streaming timeouts through the proxy and removes `/logs` from the allowed API surface.

### How Pull-Based Log Collection Actually Works (No Network Push)

Application containers (`authelia`, `navidrome`, `blocky`) **never** send logs over the network to Grafana Alloy, and zero log payloads travel through `socket-proxy`. Instead, collection happens in three decoupled steps:

1. **Docker Engine Writes Logs to Disk:** Application containers simply print to `stdout` / `stderr`. The host Docker Engine automatically captures those streams and writes JSON log files to `/Volume1/@apps/DockerEngine/DockerData/containers/<container-id>/<container-id>-json.log`.
2. **`socket-proxy` Acts Only as a Metadata Directory:** Because Docker names log files using long random container IDs, Alloy queries `http://socket-proxy:2375` (`GET /containers/json` and `GET /networks`) purely to map each random ID to its human-readable container name and labels.
3. **Alloy Tails Files Directly from Read-Only Storage:** Once Alloy resolves the container IDs, `loki.source.file` opens `/var/lib/docker/containers/<container-id>/<container-id>-json.log` directly from the `:ro` host mount, unwraps the JSON log envelope (`stage.docker {}`), drops entries older than 12 hours, and pushes clean batches to Loki (`http://loki:3100`). *(Nginx Proxy Manager's `trace_access.log` is tailed directly from `/Volume1/DockerAppsData/nginx-proxy/data/logs:ro` using the same file-tailing pipeline.)*

### Sequence Diagram: Metadata Discovery & Policy Enforcement

```mermaid
sequenceDiagram
    autonumber
    participant Alloy as 🪵 Grafana Alloy<br/>(socket-proxy net)
    participant Proxy as 🛡️ wollomatic/socket-proxy<br/>(Internal :2375)
    participant Daemon as 🔌 Docker Engine<br/>(/var/run/docker.sock :ro)
    participant Disk as 🗄️ TerraMaster Storage<br/>(@apps/DockerEngine/... :ro)
    participant Loki as 📜 Grafana Loki<br/>(RAM tmpfs :3100)

    rect rgb(30, 41, 59)
        Note over Alloy,Daemon: Stage 1: API Version Negotiation & Health Ping
        Alloy->>Proxy: HEAD /_ping (TCP :2375)
        Proxy->>Proxy: Verify client DNS/IP (-allowfrom=alloy) & -allowHEAD
        Proxy->>Daemon: Forward HEAD /_ping via Unix socket
        Daemon-->>Proxy: 200 OK (API v1.46)
        Proxy-->>Alloy: 200 OK
    end

    rect rgb(30, 27, 75)
        Note over Alloy,Daemon: Stage 2: Filtered Container & Network Metadata Discovery
        Alloy->>Proxy: GET /v1.46/containers/json & /networks
        Proxy->>Proxy: Match path against -allowGET regex
        Proxy->>Daemon: Forward read-only GET discovery query
        Daemon-->>Proxy: JSON container IDs, names & labels
        Proxy-->>Alloy: 200 OK (Metadata payload)
    end

    rect rgb(69, 26, 3)
        Note over Alloy,Proxy: Stage 3: Zero-Trust Blocking (Exploit / Exfiltration Prevention)
        Alloy->>Proxy: GET /v1.46/containers/{id}/archive (or POST /exec)
        Proxy->>Proxy: Path/Method rejected by allowlist
        Proxy-->>Alloy: 403 Forbidden / 405 Method Not Allowed (Logged as WARN)
    end

    rect rgb(6, 78, 59)
        Note over Alloy,Loki: Stage 4: Direct Read-Only File Tailing & Log Ingestion
        Alloy->>Disk: Tail /var/lib/docker/containers/{id}/{id}-json.log (:ro)
        Disk-->>Alloy: Stream raw JSON log lines (tail_from_end)
        Alloy->>Alloy: Unwrap JSON (stage.docker) & drop entries >12h
        Alloy->>Loki: Push structured logs via HTTP POST (:3100)
    end
```

---

## 3. Configuration Reference

### Proxy CLI Flags (`socket-proxy/docker-compose.yml`)

| Flag | Value | Purpose |
| :--- | :--- | :--- |
| `-loglevel` | `INFO` | Logs startup state, watchdog alerts, and blocked `403`/`405` attempts. |
| `-allowfrom` | `alloy` | Comma-separated list of container hostnames or CIDRs permitted to connect. |
| `-listenip` | `0.0.0.0` | Listens on all interfaces inside the isolated `socket-proxy` bridge network. |
| `-proxyport` | `2375` | Internal TCP port exposed to authorized consumers. |
| `-shutdowngracetime` | `5` | Graceful shutdown timeout in seconds during Doco-CD container updates. |
| `-watchdoginterval` | `3600` | Checks Docker socket availability every hour. |
| `-stoponwatchdog` | *(flag)* | Exits container cleanly if `/var/run/docker.sock` becomes unresponsive so Docker restarts it. |
| `-allowHEAD` | `/_ping` | Permits Docker Go SDK initial API version negotiation pings. |
| `-allowGET` | *(see regex below)* | Permits read-only container inspection, network labels, events, and version checks. |

### Allowed `GET` Regex Breakdown

```regex
(/_ping|/v1\.[0-9]+/(containers/(json|[a-zA-Z0-9_.-]+/json)|networks|events|version|_ping))
```

* `/_ping` & `/v1.xx/_ping`: Docker client SDK health and API version negotiation.
* `/v1.xx/version`: Engine version check during client initialization.
* `/v1.xx/containers/json`: Lists active containers for Alloy service discovery.
* `/v1.xx/containers/{id_or_name}/json`: Inspects container labels, names, and log paths.
* `/v1.xx/networks`: Resolves `__meta_docker_network_*` labels for discovery relabeling.
* `/v1.xx/events`: Streams real-time container start/stop lifecycle events.

---

## 4. Onboarding a New Consumer (e.g., Traefik v3)

When migrating to **Traefik v3** ([ADR-004](adr/004-traefik-over-nginx-proxy-manager.md)) or onboarding another read-only consumer:

1. **Attach Consumer to Network:** Add `socket-proxy` (declared as `external: true`) to the consumer's `networks:` block in its `docker-compose.yml`.
2. **Authorize Client Hostname:** Update `-allowfrom` in `apps/tnas/infrastructure/networksecurity/socket-proxy/docker-compose.yml`:
   ```yaml
   - -allowfrom=alloy,traefik
   ```
3. **Verify Required Endpoints:** Keep `-loglevel=INFO` on `socket-proxy` and monitor `docker logs socket-proxy` after deployment. If the new consumer needs an additional read-only endpoint, add only that exact path to `-allowGET`.
4. **Point Consumer to TCP Endpoint:** Configure the consumer to use `tcp://socket-proxy:2375` or `http://socket-proxy:2375` instead of `/var/run/docker.sock`.

> **Exception — GitOps Controller (`Doco-CD`):** `doco-cd` requires full write privileges (`POST`, `DELETE`) to deploy and reconcile Compose stacks. Never route `doco-cd` through `socket-proxy`; keep its direct socket mount isolated.

---

## 5. Verification & Troubleshooting Runbook

### Verify Network & Running State
```bash
docker ps --filter "name=socket-proxy"
docker network inspect socket-proxy --format '{{range .Containers}}{{.Name}} ({{.IPv4Address}}) {{end}}'
```

### Verify Blocked Endpoints (`403` / `405` Enforcement)
Run a temporary `curl` container inside `alloy`'s network namespace to confirm unauthorized requests are blocked:
```bash
# Allowed endpoint -> Expect 200
docker run --rm --network container:alloy curlimages/curl -s -o /dev/null -w "%{http_code}\n" http://socket-proxy:2375/_ping

# Blocked archive exfiltration -> Expect 403
docker run --rm --network container:alloy curlimages/curl -s -o /dev/null -w "%{http_code}\n" http://socket-proxy:2375/containers/alloy/archive?path=/etc/hosts

# Blocked container logs endpoint -> Expect 403
docker run --rm --network container:alloy curlimages/curl -s -o /dev/null -w "%{http_code}\n" http://socket-proxy:2375/v1.46/containers/alloy/logs

# Blocked write method -> Expect 405
docker run --rm --network container:alloy curlimages/curl -s -o /dev/null -w "%{http_code}\n" -X POST http://socket-proxy:2375/containers/create
```

### Recreating the External Network (Disaster Recovery)
Because `socket-proxy` is shared across stacks as an external network, recreate it manually if setting up a fresh TerraMaster host before Doco-CD runs:
```bash
docker network create --driver bridge --internal socket-proxy
```

---

## 6. References

* [wollomatic/socket-proxy GitHub Repository](https://github.com)
* [Docker Socket Myths — Adam Faris (2026)](https://github.io)
