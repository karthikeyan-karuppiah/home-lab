# ADR-011: Continuous Synthetic Probing & Runtime Security Stream Dead-Man's Switch

* **Status:** Accepted
* **Date:** 2026-12-21
* **Deciders:** Karthikeyan Karuppiah
* **Technical Story:** Closing runtime HTTP/DNS reachability blind spots and non-HTTP security stream liveness gaps without weakening our zero-trust WireGuard perimeter.

---

## 1. Context and Problem Statement

Our pre-merge CI pipeline (`.github/workflows/ci.yaml` via `devsecops-actions/lint-containers@v1.2.1`) already enforces `yamllint`, `docker compose config` rendering, `compose-lint`, `Hadolint`, `Gitleaks`, and `Trivy` before changes merge to `main` for **Doco-CD** (`ADR-001`) to deploy. However, two runtime blind spots remained on our TNAS (`192.168.1.110`):

1. **External Reachability & DNS Resolution Health:** Container-level `HEALTHCHECK` directives only verify that a process is alive *inside* its own container namespace. They cannot detect when a container detaches from the `proxy` bridge network (`502 Bad Gateway` in Nginx Proxy Manager), returns HTTP `500` on API routes, or when **Blocky** (`192.168.1.110:53`) stops resolving `*.karthikeyan-home-lab.com` records.
2. **Non-HTTP Security Stream Liveness:** `docker-event-watcher` (`ADR-010`) streams Docker Engine events to `stdout` without an HTTP port. If `docker-event-watcher` crashes, loses its `socket-proxy` session, or stops being tailed by **Grafana Alloy**, runtime security alerting would go blind silently.

Because our TNAS enforces a zero-trust perimeter where **only WireGuard (`UDP 51820`)** is exposed to the public internet, external SaaS uptime checkers and GitHub-hosted CI runners cannot reach internal endpoints directly.

---

## 2. Decision Drivers

* **Preserve Zero-Trust Perimeter:** Zero inbound HTTP/HTTPS ports opened to the internet and no self-hosted CI runners required inside the LAN.
* **100% Declarative GitOps:** All probe targets, thresholds, and alert rules must be defined as plain YAML in Git (`Doco-CD` reconciled) rather than configured manually through a web UI ("ClickOps").
* **Zero Container Churn:** Avoid cron jobs that repeatedly execute `docker run --rm curl`, which pollute Docker Engine audit logs (`ADR-010`) and trigger non-Compose container alerts.
* **Update Resilience:** Avoid false-positive mobile notifications during routine **Renovate** + **Doco-CD** container updates (~5–15s restart windows).
* **Unified Alert Routing:** Reuse our existing Grafana Unified Alerting → `grafana-ntfy` → `ntfy` (`grafana-alerts` topic) pipeline rather than maintaining duplicate notification channels or custom webhook payloads.

---

## 3. Considered Options

### Option A: Post-Deploy Shell Script (`scripts/smoke-test.sh`) via Cron / Doco-CD Hook
* **Pros:** Simple POSIX shell script; runs immediately after deployment.
* **Cons:** Only tests at discrete intervals rather than continuously; spawning ephemeral `curl` containers creates noisy Docker events; requires maintaining custom JSON webhook payloads outside Grafana Alerting.

### Option B: External SaaS Uptime Monitor (UptimeRobot / Better Stack)
* **Pros:** Managed external checks.
* **Cons:** Violates our zero-trust WireGuard-only perimeter by requiring public HTTPS exposure (`TCP 443`) for internal services.

### Option C: Self-Hosted Uptime Kuma
* **Pros:** Built-in web UI with status pages and native HTTP/DNS checks out of the box.
* **Cons:** Configured via Web UI ("ClickOps") stored in a mutable SQLite database (`kuma.db`), breaking declarative GitOps; introduces a second alert routing system separate from `grafana-ntfy`; requires a heavier Node.js runtime (~200 MB RAM) with writable persistent storage; cannot query Loki logs for the `docker-event-watcher` dead-man's switch.

### Option D: In-Cluster Blackbox Exporter + Loki Dead-Man's Switch (Chosen)
* **Pros:** 100% declarative YAML in Git; continuously probes internal HTTP endpoints and Blocky DNS every 15s from inside the `proxy` network using a tiny (~15 MB RAM) hardened Go binary (`prom/blackbox-exporter`); monitors `docker-event-watcher` liveness via a Loki heartbeat alert (`noDataState: Alerting`); routes all alerts through our existing `ntfy-incident-template`.
* **Cons:** Adds one lightweight container (`blackbox-exporter`) to `apps/tnas/observability/monitoring/` and requires writing PromQL/LogQL rules.

---

## 4. Decision Outcome

Chosen option: **Option D — In-Cluster Blackbox Exporter + Loki Dead-Man's Switch** (complementing our existing pre-merge `lint-containers` CI validation).

### Architecture Overview
1. **Continuous HTTP & DNS Synthetic Probing (`prom/blackbox-exporter`):**
   * Deployed inside `apps/tnas/observability/monitoring/` as an unprivileged, read-only container (`UID 65534`, `read_only: true`, `cap_drop: ALL`, `no-new-privileges:true`) attached to `default` and `proxy`.
   * Prometheus scrapes `/probe` every 15s across internal HTTP endpoints (`Authelia`, `Navidrome`, `Grafana`, `Loki`, `ntfy`, `Blocky`, `Alloy`) and Blocky DNS (`192.168.1.110:53`).
   * Grafana evaluates `probe_success == 0` with **`for: 1m`**, absorbing routine Doco-CD container restarts while firing `🚨 [CRITICAL]` alerts via `grafana-ntfy` on genuine outages.
2. **Runtime Security Stream Dead-Man's Switch (`synthetic-alerts.yaml`):**
   * Grafana evaluates `count_over_time({container="docker-event-watcher", host="tnas"}[10m]) < 1` with `noDataState: Alerting` and `for: 2m`, ensuring any silent failure in `docker-event-watcher` → `socket-proxy` → `Alloy` → `Loki` triggers an immediate alert.

---

## 5. Consequences

* **Positive:**
  * Every core HTTP service, internal DNS resolution, and the non-HTTP security event pipeline are continuously verified 24/7 with zero open router ports.
  * Existing pre-merge CI (`devsecops-actions/lint-containers@v1.2.1`) continues to enforce `docker compose config` rendering automatically without workflow duplication.
  * All alerts flow through `ntfy-incident-template` with consistent formatting, local timestamps, and runbook links (`docs/synthetic-monitoring-and-smoke-tests.md`).
* **Negative / Trade-offs:**
  * Newly added HTTP services on the `proxy` network must be appended manually to `prometheus.yml` (`blackbox-http` targets) to receive synthetic HTTP probing.
