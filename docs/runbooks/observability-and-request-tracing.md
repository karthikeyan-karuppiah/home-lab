# Runbook: Observability, Ephemeral Logging & End-to-End Request Tracing

This runbook documents the telemetry and request-correlation architecture deployed on the **TerraMaster F4-424 Pro NAS (`192.168.1.110`)** across `apps/tnas/observability/monitoring/` and `apps/tnas/infrastructure/network/nginx/`.

---

## 🎯 Architectural Overview

The stack combines persistent metrics (**Prometheus**) with an ephemeral log aggregation and tracing pipeline (**Grafana Alloy → Grafana Loki → Grafana**). 

* **Nginx Proxy Manager (`:8443`)**: Maps or preserves `X-Request-ID` (`$trace_id`), logs structured JSON to `/data/logs/trace_access.log`, and forwards headers to upstreams.
* **Authelia (`:9091`)**: Logs authentication decisions to `stdout` in JSON (without native `X-Request-ID` fields).
* **Navidrome (`:4533`)**: Emits stream events containing `requestId=<trace_id>` to `stdout`.
* **Grafana Alloy (`:12345`)**: Tails NPM log files and Docker container streams via socket, dropping entries older than 12 hours (`stage.drop`).
* **Grafana Loki (`:3100`)**: Stores TSDB chunks in a 256MB in-memory `tmpfs` volume with a 12-hour retention limit.

---

## 🧠 Core Engineering Decisions & Workarounds

1. **Ephemeral RAM Storage for Loki**: Loki's `/loki` data directory is mounted on a `256M` `tmpfs` volume to prevent constant NAS disk writes, paired with a 12-hour compaction retention limit.
2. **`X-Request-ID` Handling**: A global `map` directive checks for an incoming `$http_x_request_id`; if present, it preserves it, otherwise it generates a 32-character hexadecimal `$request_id`.
3. **NPM `http_top.conf` Staging**: Docker Compose mounts configuration files as read-only, which causes NPM boot failures when trying to `chown` inside `/data/nginx/custom/`. The fix stages the file at `/tmp/http_top.conf` and uses a custom container entrypoint to copy it prior to initialization.
4. **File-Based NPM Tailing**: Because NPM's internal Node subshells and unprivileged worker processes cannot reliably read `/dev/stdout`, access logs are written to `/data/logs/trace_access.log` using a custom `json_trace` format and tailed via Alloy.
5. **Authelia Logging Behavior**: Authelia does not parse or output incoming `X-Request-ID` headers in its JSON logs, and suppresses `200 OK` auth-request checks at `info` level to reduce noise. Correlation relies on matching timestamps, `remote_ip`, and target URLs across services.

---

# 🛠️ Configuration Reference

## 1. Nginx Proxy Manager (`apps/tnas/infrastructure/network/nginx/`)

### A. Global HTTP Config (`http_top.conf`)

Defines the `$trace_id` map (preserving client-supplied `X-Request-ID` or falling back to Nginx's 32-character `$request_id`) and the single-line `json_trace` log format:

```nginx
# Preserve client-supplied X-Request-ID if present; otherwise generate $request_id
map $http_x_request_id $trace_id {
    default   $http_x_request_id;
    ""        $request_id;
}

# Structured JSON access log format including $trace_id
log_format json_trace escape=json '{'
  '"time":"$time_iso8601",'
  '"request_id":"$trace_id",'
  '"remote_addr":"$remote_addr",'
  '"host":"$host",'
  '"method":"$request_method",'
  '"uri":"$request_uri",'
  '"status":$status,'
  '"upstream_status":"$upstream_status",'
  '"request_time":$request_time'
'}';

# Write to /data/logs/trace_access.log so non-TTY nginx -t subshells succeed
access_log /data/logs/trace_access.log json_trace;
```

### B. Docker Compose Entrypoint Workaround (`docker-compose.yml`)

Stages `http_top.conf` in `/tmp` and copies it as a writable file into `/data/nginx/custom/` before `/init` runs so NPM's startup `chown` succeeds:

```yaml
    entrypoint:
      - /bin/sh
      - -c
      - |
        mkdir -p /data/nginx/custom
        cp /tmp/http_top.conf /data/nginx/custom/http_top.conf
        exec /init

    configs:
      - source: npm_http_top
        target: /tmp/http_top.conf
```

### C. NPM UI Proxy Host — Authelia-Protected (`music.home.lab` → Advanced Tab)

Because NPM stores individual Proxy Host rules in `/Volume1/DockerAppsData/nginx-proxy/data/database.sqlite` rather than Git, paste this exact block into **Edit → Advanced** when creating or restoring protected hosts:

```nginx
location /internal/authelia/authz {
    internal;
    proxy_pass http://authelia:9091/api/authz/auth-request;

    ## Headers required by Authelia v4.39+ auth-request
    proxy_set_header X-Original-Method $request_method;
    proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
    proxy_set_header X-Forwarded-Method $request_method;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Host $http_host;
    proxy_set_header X-Forwarded-URI $request_uri;
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_set_header X-Request-ID $trace_id;
    proxy_set_header Content-Length "";
    proxy_set_header Connection "";

    proxy_pass_request_body off;
    proxy_http_version 1.1;
}

location / {
    access_log /data/logs/trace_access.log json_trace;
    auth_request /internal/authelia/authz;

    auth_request_set $user $upstream_http_remote_user;
    auth_request_set $groups $upstream_http_remote_groups;
    auth_request_set $name $upstream_http_remote_name;
    auth_request_set $email $upstream_http_remote_email;

    proxy_set_header Remote-User $user;
    proxy_set_header Remote-Groups $groups;
    proxy_set_header Remote-Name $name;
    proxy_set_header Remote-Email $email;

    proxy_set_header Host $http_host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Forwarded-Host $http_host;
    proxy_set_header X-Forwarded-Port 8443;
    proxy_set_header X-Request-ID $trace_id;
    add_header X-Request-ID $trace_id always;

    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $http_connection;
    proxy_cache_bypass $http_upgrade;

    auth_request_set $target_url $scheme://$http_host$request_uri;
    error_page 401 =302 https://home.lab;

    proxy_pass $forward_scheme://$server:$port;
}
```

### D. NPM UI Proxy Host — Direct / Unprotected (`auth.home.lab` → Advanced Tab)

Use this snippet on direct hosts so login and 2FA requests also write `"request_id"` entries to `trace_access.log`:

```nginx
location / {
    access_log /data/logs/trace_access.log json_trace;

    proxy_set_header Host $http_host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Request-ID $trace_id;
    add_header X-Request-ID $trace_id always;

    proxy_http_version 1.1;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $http_connection;

    proxy_pass $forward_scheme://$server:$port;
}
```

## 2. Monitoring Stack Services (`apps/tnas/observability/monitoring/`)

* **Prometheus (`:9090`):** Persistent bind mount at `/Volume1/DockerAppsData/prometheus/data`.
* **Grafana (`:3000`):** Persistent bind mount at `/Volume1/DockerAppsData/grafana`.
* **Grafana Loki (`:3100`):** In-memory `tmpfs` storage (`/loki:size=256M`) with `retention_period: 12h` and `volume_enabled: true`.
* **Grafana Alloy (`:12345`):** Mounts `/var/run/docker.sock:ro`, `/var/lib/docker/containers:ro`, and `/Volume1/DockerAppsData/nginx-proxy/data/logs:/var/log/npm:ro`. Uses `tail_from_end = true` on `loki.source.file.npm_trace` and `stage.drop { older_than = "12h" }` before pushing to Loki.

---

# 🔍 Verification & LogQL Quickstart

## 1. Test Auto-Generated vs. Custom `X-Request-ID` Injection

```bash
# Auto-generated 32-character hex ID
curl -k -I --resolve music.home.lab:8443:127.0.0.1 https://music.home.lab | grep -i x-request-id

# Custom client-supplied ID
curl -k -I --resolve music.home.lab:8443:127.0.0.1 -H "X-Request-ID: trace-test-01" https://music.home.lab | grep -i x-request-id
```

## 2. Essential LogQL Queries (Grafana → Explore → Loki)

* **Correlate a single request across NPM and Navidrome:**
  ```logql
  {container=~"nginx-proxy-manager|navidrome"} |= "<paste-request-id-here>"
  ```

* **List recent Navidrome audio streams (to grab a `requestId`):**
  ```logql
  {container="navidrome"} |= "Streaming file" | logfmt
  ```

* **Inspect NPM edge access logs with parsed JSON fields:**
  ```logql
  {container="nginx-proxy-manager"} | json
  ```

* **Filter HTTP errors (`>= 400`) or slow upstream responses (`> 500ms`):**
  ```logql
  {container="nginx-proxy-manager"} | json | status >= 400 or request_time > 0.5
  ```

* **View all three layers chronologically (including Authelia auth decisions):**
  ```logql
  {container=~"nginx-proxy-manager|authelia|navidrome"}
  ```
