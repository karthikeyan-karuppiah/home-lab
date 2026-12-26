# Runbook & Architecture Guide: Synthetic Probes & Security Stream Heartbeat (`ADR-011`)

* **Alert Provisioning File:** `apps/tnas/infrastructure/telemetry/observability/blackbox-exporter/synthetic-alerts.yaml`
* **Container Mount Target:** `/etc/grafana/provisioning/alerting/synthetic-alerts.yaml`
* **Grafana UI Folder:** `Infrastructure Health` (`orgId: 1`)
* **Evaluation Group:** `synthetic-health-probes` (`interval: 1m`)
* **Notification Target:** `grafana-ntfy` (`severity: critical` -> ntfy Priority 5 / Urgent)

---

## 1. Deep Dive: How Grafana Unified Alerting Works

Unlike simple cron scripts that either succeed or fail, **Grafana Unified Alerting** uses a multi-stage evaluation engine. Understanding these stages explains why the YAML looks the way it does and prevents accidental false alarms or silent blind spots.

### A. The Evaluation Loop (`interval: 1m`)
Every 60 seconds, Grafana's built-in scheduler wakes up and evaluates every rule inside the `synthetic-health-probes` group sequentially. Because both rules live in the same evaluation group, they share the same 1-minute tick cycle and appear grouped together under `grafana_folder: Infrastructure Health` when routed to `notification-policies.yaml`.

### B. Multi-Step Data Pipeline (`refId: A` -> `refId: C`)
Grafana separates **fetching data** from **deciding whether to alert**:

1. **Step A (`refId: A` — The Query):**
   * Grafana sends a query to an external datasource (`datasourceUid: prometheus` or `datasourceUid: loki`).
   * `queryType: instant` asks the database for **only the single latest value** right now (e.g., `1` or `0`), rather than downloading 300 individual timestamps across the 5-minute `relativeTimeRange` (`from: 300, to: 0`).
   * **Why `min by (instance, job)` matters:** Instead of returning one combined number for all 8 endpoints, Prometheus returns **8 separate time series**—one per `(instance, job)` pair. Grafana evaluates Step C independently for *each* series. If `Navidrome` goes down while `Authelia` stays up, only the `Navidrome` series triggers an alert.
2. **Step C (`refId: C` — Server-Side Expression):**
   * `datasourceUid: __expr__` runs inside Grafana itself (not Prometheus or Loki).
   * `type: threshold` takes the numeric output from Step A and checks `lt 1` (strictly less than `1`).
   * Because `probe_success` is binary (`1` = healthy, `0` = failed), `lt 1` evaluates to `true` (alert condition met) whenever a probe returns `0`.

### C. Edge-Case Handling (`noDataState` & `execErrState`)
What happens if the monitoring stack itself breaks and Step A gets **no numbers back at all**?

| Setting | Configured Value | What It Protects Against |
| :--- | :--- | :--- |
| **`noDataState`** | `Alerting` | **Silent Monitoring Blindness:** If `blackbox-exporter` crashes (Alert 1) or `docker-event-watcher` stops logging (Alert 2), the database returns `NoData` instead of `0`. Setting this to `Alerting` forces Grafana to treat missing data as a real outage. |
| **`execErrState`** | `Error` | **Broken Infrastructure:** If Prometheus or Loki is completely unreachable, timed out, or misconfigured, Grafana immediately flags an `Error` state rather than silently passing the check. |

### D. Alert State Machine & Grace Periods (`for`)
Every individual time series tracked by a rule moves through a strict state machine:

```text
  [ Query returns 1 ]
          │
          ▼
   ┌─────────────┐     Query returns 0 / NoData     ┌─────────────┐
   │   NORMAL    │ ───────────────────────────────▶ │   PENDING   │
   │   (Green)   │ ◀─────────────────────────────── │  (Yellow)   │
   └─────────────┘     Recovers before `for` ends   └──────┬──────┘
                                                           │
                                              Remains broken for full
                                               `for` duration (1m/2m)
                                                           │
                                                           ▼
                                                    ┌─────────────┐
                                                    │   FIRING    │
                                                    │    (Red)    │
                                                    └──────┬──────┘
                                                           │
                                            Sends payload to grafana-ntfy
```

* **Why `for` is essential on `tnas`:** When Renovate + Doco-CD updates a container image, the container stops and recreates over ~5–15 seconds. During that window, a probe will fail once (`Pending`), then recover on the next check (`Normal`)—preventing alert fatigue.
* **Real-world timing math:** Because evaluations happen every `1m`, a `for: 1m` rule requires **2 consecutive failed evaluations** (at `t = 0s` and `t = 60s`), meaning an outage must last **60 to 120 seconds** before your phone buzzes.

### E. Annotations vs. Labels (Message vs. Routing)
When an alert enters **Firing**, Grafana uses two distinct metadata blocks:

* **`labels` (Routing & Filtering):** Key-value tags (`severity: critical`, `team: infrastructure`, `host: tnas`) read by `notification-policies.yaml`. Your policy matches `severity: critical` and maps it to ntfy **Priority 5 (Urgent)** with a `🚨` prefix.
* **`annotations` (Human Text):** `summary` and `description` are rendered into the notification body using Go templates (`{{ $labels.instance }}`).
  * *Important Caveat for `NoData`:* When an alert fires due to `noDataState: Alerting`, the query returned zero series, which means dynamic labels like `{{ $labels.instance }}` or `{{ $labels.host }}` do not exist and will render empty (`<no value>`) unless hardcoded.

---

## 2. Alert 1: `synthetic-probe-down` (External & DNS Availability)

* **Title:** `Service Health: Synthetic HTTP or DNS probe failed`
* **UID:** `synthetic-probe-down`
* **Schedule:** Evaluates every `1m` | Fires after `for: 1m` (~60–120s downtime)
* **PromQL Query:** `min by (instance, job) (probe_success{job=~"blackbox-http|blackbox-dns"})`

### Architecture & Monitored Targets
Blackbox Exporter probes internal endpoints every **15 seconds** across two jobs:
1. **`blackbox-http`:** Verifies HTTP `2xx` responses from core services (**Authelia**, **Navidrome**, **Grafana**, **Loki**, **ntfy**, **Blocky**, **Grafana Alloy**).
2. **`blackbox-dns`:** Verifies DNS resolution against **Blocky** at `192.168.1.110:53`.

### Common Failure Scenarios
* **Single HTTP target fails:** The target container crashed, hung, or was detached from the Docker `proxy` network.
* **`blackbox-dns` fails (followed by multiple HTTP targets):** Blocky DNS on `192.168.1.110:53` is down or upstream DNS forwarding failed.
* **Alert fires with `<no value>` for `instance`:** `noDataState: Alerting` triggered—meaning `blackbox-exporter` itself is down or Prometheus failed to scrape it.

### Step-by-Step Triage & Recovery (`tnas`)

1. **Check container health and uptime:**
   ```bash
   docker ps -a --format "table {{.Names}}\t{{.Status}}\t{{.Networks}}"
   ```
2. **Inspect logs for the failing service (or `blackbox-exporter`):**
   ```bash
   docker logs --tail 100 <container-name>
   ```
3. **Test DNS resolution directly against Blocky:**
   ```bash
   dig @192.168.1.110 grafana.local +short
   ```
4. **Verify internal HTTP response from inside the Docker network:**
   ```bash
   docker exec blackbox-exporter wget -qO- --spider http://<target-host>:<port>/
   ```
5. **Confirm Prometheus is scraping Blackbox Exporter:**
   * Open Grafana -> **Explore** -> **Prometheus** and run:
     ```promql
     probe_success{job=~"blackbox-http|blackbox-dns"}
     ```

---

## 3. Alert 2: `docker-event-watcher-silent` (Security Pipeline Dead-Man's Switch)

* **Title:** `Security Pipeline: docker-event-watcher stream silent`
* **UID:** `docker-event-watcher-silent`
* **Schedule:** Evaluates every `1m` | Fires after `for: 2m` (~12m total log silence)
* **LogQL Query:** `count_over_time({container="docker-event-watcher", host="tnas"}[10m])`

### Why a Dead-Man's Switch Is Needed
`docker-event-watcher` (`ADR-010`) is a lightweight CLI stream that listens to the Docker Engine event socket and prints JSON events to `stdout`. Because it does not expose an HTTP server or `/health` port, Blackbox Exporter cannot probe it.

Instead, this alert relies on **ambient heartbeat traffic**: every 30–60 seconds, Docker runs routine `HEALTHCHECK` probes on running containers, generating `exec_start` and `exec_die` events. As long as the pipeline is healthy, dozens of events flow through every 10 minutes:

```text
┌───────────────────┐     ┌──────────────────┐     ┌──────────────────────┐
│   Docker Engine   │────▶│   socket-proxy   │────▶│ docker-event-watcher │
│ (HEALTHCHECK exec)│     │ (Read-only API)  │     │   (Writes stdout)    │
└───────────────────┘     └──────────────────┘     └──────────┬───────────┘
                                                              │
                          ┌──────────────────┐     ┌──────────▼───────────┐
                          │       Loki       │◀────│    Grafana Alloy     │
                          │ (Stores & counts)│     │ (Scrapes container)  │
                          └────────┬─────────┘     └──────────────────────┘
                                   │
                          ┌────────▼─────────┐
                          │  Grafana Alert   │
                          │  (10m lookback)  │
                          └──────────────────┘
```

* **Normal state:** `count_over_time(...[10m])` returns a positive integer (typically `20`–`80`).
* **Failure state:** If any of the 4 containers in the chain stops or loses connectivity, Loki receives zero new log lines. Once the 10-minute rolling window empties, Loki returns **`NoData`**.
* **Firing timeline:** `10m` rolling window + `2m` `for` grace period = **~12 minutes** from pipeline break to critical ntfy alert.

### Step-by-Step Triage & Recovery (`tnas`)

Walk the pipeline from source to storage:

1. **Verify all 4 pipeline containers are running:**
   ```bash
   docker ps --filter "name=socket-proxy" --filter "name=docker-event-watcher" --filter "name=alloy" --filter "name=loki"
   ```
2. **Check `docker-event-watcher` and `socket-proxy` logs:**
   ```bash
   docker logs --tail 50 docker-event-watcher
   docker logs --tail 50 socket-proxy
   ```
   * **Most common root cause:** When `docker-event-watcher` is recreated during an update, its internal Docker IP changes. If `socket-proxy` cached the old IP for its `-allowfrom` DNS filter, it rejects connections with `403 Forbidden` or connection resets.
   * **Fix:** Restart `socket-proxy` and `docker-event-watcher`:
     ```bash
     docker restart socket-proxy && sleep 2 && docker restart docker-event-watcher
     ```
3. **Check Grafana Alloy log ingestion:**
   ```bash
   docker logs --tail 50 alloy
   ```
   * Look for `loki.write` errors, TLS/DNS failures, or dropped log batches.
4. **Check Loki health and disk capacity:**
   ```bash
   docker logs --tail 50 loki
   df -h
   ```
   * Ensure Loki is not rejecting writes due to rate limits or a full storage volume.

---

## 4. How to Safely Test Both Alerts

You can verify end-to-end ntfy delivery without breaking production services:

### Testing Alert 1 (`synthetic-probe-down`)
1. Open **Grafana -> Alerting -> Alert rules -> Infrastructure Health**.
2. Expand **`Service Health: Synthetic HTTP or DNS probe failed`** and click **Edit**.
3. Temporarily change the threshold in **Step C** from `lt 1` to `lt 2` (since healthy probes equal `1`, `1 < 2` immediately triggers `Pending`).
4. Wait ~1–2 minutes to confirm the alert transitions `Normal -> Pending -> Firing` and delivers a Priority 5 alert to ntfy.
5. **Revert Step C back to `lt 1`** (or let GitOps/provisioning overwrite it).

### Testing Alert 2 (`docker-event-watcher-silent`)
1. Stop `docker-event-watcher` temporarily on `tnas`:
   ```bash
   docker stop docker-event-watcher
   ```
2. Wait ~12 minutes (10m log window + 2m `for` hold) and verify the critical ntfy notification arrives.
3. Start the container again and verify an `[OK] / Resolved` notification arrives within ~2 minutes:
   ```bash
   docker start docker-event-watcher
   ```
