# End-to-End Request Tracing & Ephemeral Log Aggregation

This document explains **what** was built, **why** specific architectural choices were made, and **how** distributed request correlation (`X-Request-ID`) and ephemeral log aggregation are wired across **Nginx Proxy Manager → Authelia → Navidrome → Grafana Loki** on the TerraMaster F4-424 Pro NAS.

---

## 🎯 Overview & Goals

When a request travels through multiple reverse proxies, identity providers, and backend services, troubleshooting a failed login or slow media stream requires correlating logs across containers.

This implementation achieves three primary engineering goals:
1. **End-to-End Correlation (`X-Request-ID`)**: Assign or preserve a unique correlation ID at the edge proxy and propagate it through authentication and backend application layers.
2. **Zero NAS Disk Wear**: Keep all aggregated logs strictly in RAM (`tmpfs`) with an automatic **12-hour rolling retention window**, avoiding continuous write amplification or disk wake-ups on `/Volume1`.
3. **100% Declarative GitOps**: Manage Loki, Alloy, and Nginx Proxy Manager global configurations in Git via **Doco-CD** without breaking stateful UI settings.

---

## 🏗️ Architecture & Log Flow

```text
[ Browser / curl Client ]
   │  (Optional Header: X-Request-ID: <custom-id>)
   ▼
[ Nginx Proxy Manager (:8443) ]
   │  1. map \$http_x_request_id \(trace_id (preserves custom ID or generates\)request_id)
   │  2. Writes JSON access log to /data/logs/trace_access.log
   │  3. Injects X-Request-ID header into upstream sub-requests & responses
   ├──────────────────────────────────────────► [ Authelia IdP (:9091) ]
   │                                               └─► Logs JSON auth decisions to stdout
   ▼ (Authorized + Remote-User + X-Request-ID)
[ Navidrome (:4533) ]
   │  Logs stream events with requestId=<trace_id> to stdout
   ▼
[ Grafana Alloy ]
   ├─► Tails /var/log/npm/trace_access.log (tail_from_end = true)
   ├─► Tails Docker container stdout via /var/run/docker.sock
   ├─► Drops historical entries older than 12h (stage.drop)
   ▼
[ Grafana Loki (:3100) ]
   │  Stores TSDB v13 chunks in 256MB RAM (tmpfs) | Compactor purges >12h
   ▼
[ Grafana (:3000) ]
      Unified LogQL queries & Request Tracing Dashboard
```

---

## 🧠 Key Engineering Decisions ("Why")

### 1. Ephemeral RAM Storage (`tmpfs`) + 12-Hour Compactor Retention
* **Why**: By default, Loki retains logs indefinitely on disk, which risks filling NAS volumes and causing constant disk I/O.
* **Solution**: Loki's `/loki` data directory is backed by a `256M` `tmpfs` mount (`size=256M`) paired with Loki's `compactor` (`retention_period: 12h`). Even under heavy log bursts, RAM usage is hard-capped at 256 MB and resets cleanly on reboot.

### 2. Preserving vs. Auto-Injecting `X-Request-ID` (`$trace_id`)
* **Why**: Unconditionally setting `proxy_set_header X-Request-ID $request_id;` overwrites custom IDs sent during manual `curl` or DevTools debugging.
* **Solution**: A Nginx `map` directive in `http_top.conf` checks `$http_x_request_id`: if a client provides an ID, Nginx preserves it; otherwise, it falls back to Nginx's built-in 32-character hexadecimal `$request_id`.

### 3. Staging `http_top.conf` in `/tmp` via Custom Entrypoint
* **Why**: Docker Compose `configs:` mounts files as read-only (`ro`). During container startup, Nginx Proxy Manager runs `chown` across `/data/nginx/custom/`, which fails with `Read-only file system` and aborts boot (`s6-rc failed`).
* **Solution**: Compose stages `http_top.conf` at `/tmp/http_top.conf`, and a lightweight `entrypoint` wrapper copies it as a writable file into `/data/nginx/custom/http_top.conf` before executing `/init`.

### 4. File-Based Tailing for NPM (`trace_access.log`)
* **Why**: NPM runs its `nginx -t` validation in a non-TTY subshell (where `/dev/stdout` does not exist) and spawns Nginx workers as an unprivileged user (which cannot write to root's `/proc/1/fd/1`), while NPM's per-host `server` block overrides global `access_log` directives.
* **Solution**: Placing `access_log /data/logs/trace_access.log json_trace;` inside the Proxy Host's `location /` block writes structured JSON cleanly to the shared `/Volume1/DockerAppsData/nginx-proxy/data/logs` volume, which Grafana Alloy tails via `loki.source.file`.

### 5. Pre-Send Age Filtering (`stage.drop`) & `tail_from_end`
* **Why**: When Alloy restarts without persistent state, reading old container log files from offset `0` triggers `HTTP 400 Bad Request (entry too far behind)` rejections from Loki.
* **Solution**: Adding `stage.drop { older_than = "12h" }` in `config.alloy` (aligned with `reject_old_samples_max_age: 12h` in `loki-config.yaml`) and `tail_from_end = true` on `loki.source.file` eliminates replay rejections on container recreation.

### 6. Service-Specific Logging Behavior
* **Nginx Proxy Manager**: Logs 100% of HTTP requests (`200`, `302`, `401`, `404`, `502`) with `"request_id"` in JSON.
* **Navidrome**: Logs `requestId=...` on audio stream requests (`Streaming file`) at `ND_LOGLEVEL: info`. (Routine UI polls like `getNowPlaying` are only logged if `ND_LOGLEVEL: debug` is temporarily enabled.)
* **Authelia**: Logs unauthorized (`401`/`403`) decisions and login events in JSON at `log.level: info` (suppressing routine `200 OK` ForwardAuth approvals to prevent log spam, and does not natively emit `X-Request-ID` headers).

---

## 🛠️ Implementation Summary ("How")

### 1. Nginx Proxy Manager (`apps/tnas/infrastructure/network/nginx/`)
* **`http_top.conf`**: Defines `$trace_id` (`map $http_x_request_id $trace_id`) and the single-line `json_trace` log format (`escape=json`).
* **`docker-compose.yml`**: Stages `http_top.conf` to `/tmp/http_top.conf` and copies it to `/data/nginx/custom/http_top.conf` prior to `/init`.
* **Proxy Host (`music.home.lab` → Advanced)**:
  * Scopes `access_log /data/logs/trace_access.log json_trace;` inside `location /`.
  * Forwards `proxy_set_header X-Request-ID $trace_id;` to both Authelia (`/internal/authelia/authz`) and Navidrome (`/`), and returns `add_header X-Request-ID $trace_id always;` to the client.

### 2. Monitoring Stack (`apps/tnas/observability/monitoring/`)
* **`loki-config.yaml`**: Configures TSDB v13 schema, `retention_period: 12h`, `reject_old_samples_max_age: 12h`, and `volume_enabled: true`.
* **`docker-compose.yml`**:
  * Mounts `tmpfs: ["/loki:size=256M"]` on `loki`.
  * Mounts `/Volume1/DockerAppsData/nginx-proxy/data/logs:/var/log/npm:ro` into `alloy`.
* **`config.alloy`**:
  * Discovers Docker containers via `/var/run/docker.sock` and relabels `__meta_docker_container_name` to `container`.
  * Tails `/var/log/npm/trace_access.log` with `container="nginx-proxy-manager"` and `tail_from_end = true`.
  * Drops entries older than `12h` before pushing to `http://loki:3100/loki/api/v1/push`.

---

## 🔍 Verification & LogQL Runbook

### 1. Test Custom vs. Auto-Generated `X-Request-ID`
```bash
# Auto-generated 32-character hex ID
curl -k -I https://home.lab | grep -i x-request-id

# Custom client-supplied ID
curl -k -I -H "X-Request-ID: custom-trace-01" https://home.lab | grep -i x-request-id
```

### 2. Useful Grafana Loki Queries (`Explore → Loki`)
* **Trace a single request across NPM and Navidrome:**
  ```logql
  {container=~"nginx-proxy-manager|navidrome"} |= "<X-Request-ID>"
  ```
* **List all recent Navidrome audio streams (to grab a `requestId`):**
  ```logql
  {container="navidrome"} |= "Streaming file" | logfmt
  ```
* **Inspect NPM edge access logs with parsed JSON fields (`status`, `uri`, `request_time`):**
  ```logql
  {container="nginx-proxy-manager"} | json
  ```
* **Find slow upstream requests (> 500ms) or HTTP errors:**
  ```logql
  {container="nginx-proxy-manager"} | json | status >= 400 or request_time > 0.5
  ```

### Reference
https://blog.holtzweb.com/posts/grafana-alloy-loki-docker-monitoring-and-alerts/
