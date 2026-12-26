# Observability & Mobile Alerting Overview (The Big Picture)

**Host Environment:** TerraMaster NAS (`192.168.1.110`) • **Telemetry Engines:** Loki (Logs) + Prometheus (Metrics) • **Alert Router:** Grafana Unified Alerting → `grafana-ntfy` → `ntfy` (iPhone over WireGuard)

---

## 1. The Two Systems at a Glance

Instead of thinking of the observability stack as a dozen unrelated files, think of it as **two independent monitoring loops** that share **one single mobile notification pipe**:

1. **System 1 — The Security Camera (Loki Logs, ADR-010):**
   * **Question it answers:** *"Is someone running unauthorized commands or launching rogue containers on my NAS?"*
   * **Data type:** Event logs (`stdout` JSON).
2. **System 2 — The Doctor Doing Checkups (Prometheus Metrics, ADR-011):**
   * **Question it answers:** *"Are my apps actually responding to web requests and DNS queries—and is System 1 still alive?"*
   * **Data type:** Time-series numbers (`1` = Healthy, `0` = Broken).

---

## 2. How Both Systems Connect to Your Phone

```mermaid
flowchart LR
    subgraph SYS1 ["🎥 System 1: The Security Camera (Logs)"]
        direction TB
        Sock["🛡️ Socket Proxy<br/>(:2375 Read-Only)"] --> Watcher["👁️ docker-event-watcher<br/>(Streams Docker Events)"]
        Watcher --> Alloy["🚚 Grafana Alloy<br/>(Tails JSON Logs)"]
        Alloy --> Loki["🗄️ Grafana Loki<br/>(12h RAM Store)"]
    end

    subgraph SYS2 ["🩺 System 2: Routine Health Checkups (Metrics)"]
        direction TB
        Prom["📈 Prometheus<br/>(Triggers every 15s)"] <-->|"GET /probe"| BB["🔍 Blackbox Exporter<br/>(:9115 Prober)"]
        BB -->|"HTTP 200"| Apps["🧩 Core Apps<br/>(Authelia, Navidrome, ntfy, etc.)"]
        BB -->|"DNS A-Record"| DNS["🛡️ Blocky DNS<br/>(192.168.1.110:53)"]
    end

    subgraph PIPE ["📱 Shared Mobile Alerting Pipe"]
        direction TB
        Graf["🚨 Grafana Alerting<br/>(Evaluates every 1m)"] --> Bridge["🌉 grafana-ntfy<br/>(Incident Template)"]
        Bridge --> Ntfy["📲 ntfy -> iPhone<br/>(Topic: grafana-alerts)"]
    end

    Loki -->|"security-alerts.yaml<br/>+ Dead-Man's Switch"| Graf
    Prom -->|"synthetic-alerts.yaml<br/>(probe_success == 0)"| Graf
```

---

## 3. Deep Dive: System 1 — The Security Camera (ADR-010)

* **Why we need it:** Normal application logs only show web requests. If someone runs `docker exec -it navidrome /bin/sh` or starts an unauthorized container with `docker run`, the apps themselves never log it.
* **How it works:**
  1. `docker-event-watcher` reads live Docker Engine events safely through `socket-proxy` (without mounting `/var/run/docker.sock`).
  2. **Grafana Alloy** tails those JSON events into **Loki**.
  3. **Grafana (`security-alerts.yaml`)** checks Loki every 60 seconds:
     * **`docker-exec-detected`:** Alerts immediately (`for: 0s`) if any command runs inside a container—excluding routine `HEALTHCHECK` probes (`wget`, `curl`, `redis-cli ping`, `wg show`, `kill -0 1`, etc.).
     * **`docker-container-spawned`:** Alerts immediately (`for: 0s`) if any container is created without a `com.docker.compose.project` label (ignoring Doco-CD stacks and Renovate helper containers).

---

## 4. Deep Dive: System 2 — Routine Health Checkups (ADR-011)

* **Why we need it:** A container can appear "running" in Docker while still returning `502 Bad Gateway` in Nginx Proxy Manager, failing to resolve local DNS in Blocky, or silently stopping its log stream.
* **How it works:**
  1. **Blackbox Exporter (`blackbox-exporter`)** sits on the `proxy` network as a lightweight probe worker (`~15 MB` RAM). It stays idle until asked to test a target.
  2. **Prometheus (`prometheus.yml`)** acts as the scheduler—every 15 seconds, it asks Blackbox Exporter to test:
     * **7 Internal HTTP Endpoints:** `Authelia`, `Navidrome`, `Grafana`, `Loki`, `ntfy`, `Blocky`, and `Alloy`.
     * **1 DNS Endpoint:** Blocky on `192.168.1.110:53` (confirming `karthikeyan-home-lab.com` resolves to `192.168.1.110`).
  3. **Grafana (`synthetic-alerts.yaml`)** evaluates two rules every 60 seconds:
     * **`synthetic-probe-down`:** Fires if any HTTP or DNS probe stays `0` for **`for: 1m`** (the 60-second buffer prevents false alarms during ~10s Doco-CD container updates).
     * **`docker-event-watcher-silent` (Dead-Man's Switch):** Checks **Loki** to confirm System 1 has ingested at least 1 event in the last 10 minutes (`noDataState: Alerting`). If System 1 ever crashes or loses its `socket-proxy` connection, System 2 wakes you up immediately.

---

## 5. Master File Map (`apps/tnas/observability/`)

| File Path | System | Role |
| :--- | :--- | :--- |
| `docker-event-watcher/docker-compose.yml` | System 1 (Camera) | Streams Docker Engine audit events to `stdout`. |
| `blackbox-exporter/docker-compose.yml` | System 2 (Checkups) | Runs the hardened HTTP/DNS synthetic prober (`:9115`). |
| `blackbox-exporter/blackbox.yml` | System 2 (Checkups) | Defines `http_2xx` and `dns_local_homelab` probe rules. |
| `monitoring/prometheus.yml` | System 2 (Checkups) | Schedules 15s scrapes against Blackbox Exporter. |
| `monitoring/grafana-datasources.yaml` | Shared Pipe | Locks `loki` and `prometheus` UIDs across rebuilds. |
| `monitoring/security-alerts.yaml` | System 1 (Camera) | Detects unexpected `docker exec` & rogue containers. |
| `monitoring/synthetic-alerts.yaml` | System 2 (Checkups) | Detects HTTP/DNS outages & `docker-event-watcher` silence. |
| `monitoring/notification-policies.yaml` | Shared Pipe | Formats incident cards and routes all alerts to `grafana-ntfy`. |
