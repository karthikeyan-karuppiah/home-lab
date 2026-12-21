# Continuous Synthetic Monitoring & Security Stream Liveness Guide (ADR-011)

**Host Environment:** TerraMaster NAS (`192.168.1.110`) • **GitOps Reconciler:** Doco-CD • **Probing Stack:** Blackbox Exporter • Prometheus • Loki • Grafana Unified Alerting • `grafana-ntfy`

---

## 1. Why We Built This (Closing Runtime & Telemetry Blind Spots)

Our pre-merge GitHub Actions pipeline (`.github/workflows/ci.yaml` via `devsecops-actions/lint-containers@v1.2.1`) already validates YAML syntax, renders every `docker-compose.yml` (`docker compose config`), and enforces CIS/OWASP hardening (`compose-lint`) before merging to `main`. However, two runtime blind spots remained on the live NAS:

1. **Silent Runtime & Network Outages After Deploy:** Docker's built-in `HEALTHCHECK` only verifies that a process is alive *inside* its own container. It cannot detect when a container drops off the `proxy` bridge network (`502 Bad Gateway` in Nginx Proxy Manager), when Blocky stops resolving local DNS records on `192.168.1.110:53`, or when a service starts up but returns HTTP `500` on its API endpoints.
2. **Silent Blindness in the Runtime Security Audit Stream:** `docker-event-watcher` (`ADR-010`) is a CLI event stream without an HTTP port. If `docker-event-watcher` crashes, loses its `socket-proxy` session, or stops being tailed by Grafana Alloy, our runtime security alerts would fail silently without alerting us.

---

## 2. Core Concepts & Why This Follows Industry SRE Standards

In Site Reliability Engineering (SRE) workflows, teams avoid running ad-hoc `curl` scripts in cron jobs or opening inbound firewall ports so external monitors can reach internal servers. Instead, they combine two standard runtime checks:

### Continuous Synthetic Probing (Blackbox Monitoring)
Rather than checking health only once right after a deploy, **Blackbox Exporter** (`prom/blackbox-exporter`) acts as an external client inside the `proxy` network. Prometheus asks it to probe HTTP endpoints (including `Alloy`) and Blocky DNS every 15 seconds, providing continuous uptime visibility, zero container churn, and unified alerting through our existing Grafana → `ntfy` mobile pipeline.

#### Why We Need Both Blackbox Exporter and Prometheus
* **Why Prometheus needs Blackbox:** Prometheus is built to pull metrics from endpoints that *already* speak Prometheus format (`/metrics`). Standard web apps (or a DNS server on port 53) don't speak that language, and we want to test them from the outside over the Docker network. Blackbox translates *"Can I reach this URL or resolve this DNS record?"* into a simple Prometheus metric (`probe_success = 1` for up, `0` for down).
* **Why Blackbox needs Prometheus:** Blackbox Exporter is a stateless worker with **no memory and no scheduler**. If Prometheus didn't poke its `/probe` endpoint every 15 seconds with a target URL, Blackbox would sit idle forever.

### What is a Dead-Man's Switch? (`docker-event-watcher-silent`)
A **dead-man's switch** is a safety mechanism that triggers an alarm when an expected, continuous signal suddenly **stops**. The name comes from trains and heavy machinery, where a lever requires constant pressure from the operator—if the operator collapses and lets go, the machine automatically hits the brakes.

In standard monitoring, alerts fire when something *bad* happens (like `probe_success == 0`). In a dead-man's switch, the alert fires when *nothing* happens—meaning the monitoring pipeline itself went blind:
1. **Normal State ("Holding the lever"):** Healthy containers emit routine `HEALTHCHECK` events every 30–60 seconds, which `docker-event-watcher` continuously streams into Loki.
2. **Failure State ("Letting go"):** If `docker-event-watcher` crashes, loses its `socket-proxy` session, or Grafana Alloy stops tailing its logs, the stream to Loki stops completely.
3. **The Trigger:** Because Grafana evaluates a 10-minute rolling window with `noDataState: Alerting`, zero ingested events over 10 minutes is treated as an emergency and immediately pushes a notification to your phone.

---

## 3. End-to-End Architecture & Data Flow

Our monitoring architecture operates across two distinct pipelines that both converge at **Grafana Alerting**:

* **Layer 1 (Synthetic Probing):** `Prometheus` ⇄ `Blackbox Exporter` → `Internal Apps & Blocky DNS` ← *(queried by)* ← `Grafana` → `ntfy`
* **Layer 2 (Dead-Man's Switch):** Because `docker-event-watcher` isn't an HTTP or DNS service that Blackbox can ping, it bypasses Prometheus and Blackbox completely:
  `docker-event-watcher` → `Grafana Alloy` → `Loki` ← *(queried directly by)* ← `Grafana` → `ntfy`

```mermaid
sequenceDiagram
    autonumber
    participant Doco as 🔄 Doco-CD<br/>(GitOps Reconciler)
    participant Prom as 📈 Prometheus<br/>(Scrape every 15s)
    participant BB as 🔍 Blackbox Exporter<br/>(:9115 on proxy network)
    participant Apps as 🧩 Internal Services<br/>(Authelia, Navidrome, Loki, ntfy, Alloy)
    participant DNS as 🛡️ Blocky DNS<br/>(192.168.1.110:53)
    participant Loki as 🗄️ Grafana Loki<br/>(docker-event-watcher stream)
    participant Graf as 🚨 Grafana Alerting<br/>(Synthetic & Dead-Man Rules)
    participant Phone as 📱 grafana-ntfy -> iPhone<br/>(Topic: grafana-alerts)

    Note over Doco,DNS: Layer 1: Continuous Synthetic Probing (Every 15s)
    Doco->>Apps: Reconciles stacks from main
    Prom->>BB: GET /probe?module=http_2xx&target=http://navidrome:4533/ping
    BB->>Apps: HTTP GET /ping & Alloy /-/ready (5s timeout)
    Apps-->>BB: HTTP 200 OK
    BB-->>Prom: Returns probe_success = 1

    Prom->>BB: GET /probe?module=dns_local_homelab&target=192.168.1.110:53
    BB->>DNS: DNS A-Record Query: https://karthikeyan-home-lab.com
    DNS-->>BB: NOERROR -> 192.168.1.110
    BB-->>Prom: Returns probe_success = 1

    Note over Loki,Phone: Layer 2: Outage & Dead-Man's-Switch Detection
    Graf->>Prom: Evaluates probe_success == 0 (for 1m)
    Graf->>Loki: Evaluates count_over_time({container="docker-event-watcher"}[10m]) < 1
    Prom-->>Graf: Fires if HTTP/DNS down > 60s
    Loki-->>Graf: Fires if security event stream silent > 10m (noDataState: Alerting)
    Graf->>Phone: Pushes 🚨 [CRITICAL] card via ntfy-incident-template
```

---

## 4. Repository File Map & Responsibilities

All runtime synthetic monitoring configuration lives inside **`apps/tnas/observability/monitoring/`**:

* **`apps/tnas/observability/monitoring/blackbox.yml`:**
  * Defines probe modules: `http_2xx` (verifies internal services respond with HTTP `200` within 5 seconds) and `dns_local_homelab` (verifies Blocky resolves local domains to `192.168.1.110`).
* **`apps/tnas/observability/monitoring/docker-compose.yml` (`blackbox-exporter`):**
  * Runs `prom/blackbox-exporter` hardened as `UID 65534` with `read_only: true`, `cap_drop: ALL`, `no-new-privileges:true`, and a `16m` `/tmp` tmpfs, attached to both `default` and `proxy` networks.
* **`apps/tnas/observability/monitoring/prometheus.yml` (`blackbox-http` & `blackbox-dns` jobs):**
  * Uses `relabel_configs` to pass each target service URL (`Authelia`, `Navidrome`, `Grafana`, `Loki`, `ntfy`, `Blocky`, `Alloy`) or DNS server IP (`192.168.1.110:53`) as a `/probe?target=...` parameter to `blackbox-exporter:9115` every 15 seconds.
* **`apps/tnas/observability/monitoring/synthetic-alerts.yaml`:**
  * **`synthetic-probe-down`:** Evaluates `probe_success == 0` with `for: 1m` against Prometheus and routes HTTP/DNS failures through our `grafana-ntfy` contact point.
  * **`docker-event-watcher-silent`:** Dead-man's-switch rule evaluating `count_over_time({container="docker-event-watcher", host="tnas"}[10m]) < 1` with `noDataState: Alerting` and `for: 2m`, ensuring `docker-event-watcher` → `socket-proxy` → `Alloy` → `Loki` cannot fail silently.

---

## 5. Day-2 Operations & Troubleshooting Runbook

### Why `for: 1m` Prevents False Alarms During Updates
When **Renovate** bumps an image tag and **Doco-CD** recreates a container, that service is unreachable for ~5–15 seconds. Because `synthetic-alerts.yaml` requires `probe_success == 0` to persist for **`for: 1m`**, brief rolling restarts recover before the 60-second threshold expires—while genuine crashes or broken configs trigger an immediate `🚨 [CRITICAL]` alert on your phone.

### Adding a New Service to Synthetic Monitoring
Whenever you deploy a new HTTP service on the `proxy` network:
1. Open `apps/tnas/observability/monitoring/prometheus.yml`.
2. Add its internal health URL (e.g., `http://<service>:<port>/health`) under the `blackbox-http` job's `targets:` list and push to `main`.

### Common Issues & Quick Fixes
* **`docker-event-watcher-silent` fires (`Security Pipeline: docker-event-watcher stream silent`):**
  * Check `docker ps | grep -E "docker-event-watcher|socket-proxy|alloy"` on TNAS.
  * If `socket-proxy` restarted after `docker-event-watcher`, run `docker restart socket-proxy` to refresh its internal Docker DNS cache for `-allowfrom`.
  * Verify `Alloy` is tailing the container log file with `docker logs --tail 20 alloy`.
* **Probe fails with `probe_http_status_code: 302` or `401`:**
  * The target URL is hitting an Authelia-protected endpoint or redirecting to login. Point the probe target directly to the container's internal Docker DNS hostname and port (e.g., `http://navidrome:4533/ping`) rather than the external Nginx Proxy Manager URL.
* **DNS probe fails (`probe_success = 0` on `blackbox-dns`):**
  * Verify `blocky` is running (`docker ps | grep blocky`) and listening on `192.168.1.110:53`, or test directly from the NAS with `nslookup https://karthikeyan-home-lab.com 192.168.1.110`.
