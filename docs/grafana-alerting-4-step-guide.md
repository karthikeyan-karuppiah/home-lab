# Grafana Unified Alerting: 4-Step Model & GitOps Implementation

**Stack:** Grafana Unified Alerting • Loki (`uid: loki`) • `grafana-ntfy` • `ntfy` • Doco-CD

Grafana Alerting runs as a 4-stage pipeline. In this repository, all four stages are declared as code in `apps/tnas/observability/monitoring/` and mounted read-only into Grafana via Docker Compose `configs:`.

---

## The 4-Step Pipeline Mapped to Source Files

| Stage | What It Does | Git Source File | Grafana Mount Path |
| :--- | :--- | :--- | :--- |
| **1. Queries & Expressions** | Pulls data from Loki (`refId: A`) and evaluates threshold math (`refId: C`). | `security-alerts.yaml` | `/etc/grafana/provisioning/alerting/security-alerts.yaml` |
| **2. Evaluation Behavior** | Sets check frequency (`interval`), pending delay (`for`), and empty-result behavior (`noDataState`). | `security-alerts.yaml` | `/etc/grafana/provisioning/alerting/security-alerts.yaml` |
| **3. Contact Points & Templates** | Formats the incident message via Go templates and sends a webhook to `http://grafana-ntfy:8080`. | `notification-policies.yaml` | `/etc/grafana/provisioning/alerting/notification-policies.yaml` |
| **4. Notification Policies** | Groups simultaneous alerts (`group_by`) and controls batching (`group_wait`) and repeat timers. | `notification-policies.yaml` | `/etc/grafana/provisioning/alerting/notification-policies.yaml` |

*(Prerequisite: `grafana-datasources.yaml` locks `uid: loki` and `uid: prometheus` so Step 1 queries never break after a rebuild.)*

---

## How Each Step Works in Our Configs

### Step 1: Queries & Expressions (`security-alerts.yaml`)
* **Step A (`datasourceUid: loki`):** Runs an **instant** LogQL query (`queryType: instant`) over a `[5m]` window, grouping by `Actor_Attributes_name` and `Actor_Attributes_image` so each alert frame has unique labels.
* **Step C (`datasourceUid: __expr__`):** Checks whether the count from Step A is greater than `0` (`type: gt`, `params: [0]`).

### Step 2: Evaluation Behavior (`security-alerts.yaml`)
* **`interval: 2m`:** Evaluates all rules in the `docker-runtime-security` group every 2 minutes (overlapping safely with the `[5m]` lookback window).
* **`for: 0s`:** Fires immediately on the first match without waiting for a second evaluation cycle.
* **`noDataState: OK`:** Keeps the rule in `Normal` state when zero security events occur, preventing false `NoData` notifications.

### Step 3: Contact Points & Go Templates (`notification-policies.yaml`)
* **`templates` (`ntfy-incident-template`):** Replaces Grafana's raw metric dump with `ntfy.title` (`🚨 [CRITICAL]` / `✅ [RESOLVED]`) and `ntfy.message` (Summary, Host, Container, Event, Time in `Europe/Stockholm`, and Runbook link).
* **`contactPoints` (`grafana-ntfy`):** Posts the rendered JSON title and message to `http://grafana-ntfy:8080` over the shared `proxy` Docker network, which relays the push notification to `ntfy`.

### Step 4: Notification Policies (`notification-policies.yaml`)
* **`receiver: grafana-ntfy`:** Routes all alerts to the `grafana-ntfy` webhook by default.
* **`group_by: [grafana_folder, alertname]` + `group_wait: 10s`:** Batches simultaneous events into a single phone notification within 10 seconds.
* **`repeat_interval: 4h`:** Re-sends an alert every 4 hours if the condition stays active, and sends a `✅ [RESOLVED]` message once the `[5m]` window clears.

---

## Wiring It Up in `docker-compose.yml`

Doco-CD injects every file into the `grafana` container via top-level `configs:`:

```yaml
services:
  grafana:
    configs:
      - source: grafana_datasources_provider
        target: /etc/grafana/provisioning/datasources/datasources.yaml
      - source: grafana_dashboards_provider
        target: /etc/grafana/provisioning/dashboards/tnas.yaml
      - source: grafana_security_alerts
        target: /etc/grafana/provisioning/alerting/security-alerts.yaml
      - source: grafana_notification_policies
        target: /etc/grafana/provisioning/alerting/notification-policies.yaml
```
