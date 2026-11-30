# Docker & Homelab NAS Security Hardening Runbook

## 1. Security Rationale ("Why")

Container security relies on isolating the container from the host kernel and limiting the blast radius if a container is compromised. Default Docker configurations often prioritize ease of use over security (e.g., running as root, privileged mode, shared namespaces). When running homelab containers on a NAS storing sensitive personal documents, hardening is critical to prevent container breakouts, Denial of Service (resource exhaustion), unauthorized host access, supply-chain vulnerabilities, and lateral movement or ransomware encryption across personal storage pools.

---

## 2. Service-by-Service Configuration Matrix

### Runtime & Container Controls

| Vector / Control | Insecure Default | Hardened Configuration | Security Rationale |
| :--- | :--- | :--- | :--- |
| **User Privileges** | Runs as root (`UID 0`) | Use `USER nonroot` or specify `--user 3000:3000` | Prevents root-level access to the host if the container is breached. |
| **Privileged Mode** | `--privileged` enabled | Do not use; apply granular `--cap-add` / `--cap-drop` | Privileged mode disables all kernel namespaces and Cgroup protections. |
| **Privilege Escalation** | Processes can gain new privileges (`setuid`/`setgid`) | Enforce `--security-opt=no-new-privileges:true` | Blocks binaries inside the container from escalating privileges during runtime. |
| **Root Filesystem** | Read-Write (`/` is mutable) | Run with `--read-only` and mount specific `/tmp` volumes | Prevents malicious payloads or malware from persisting on disk. |
| **Syscall Filtering** | Default Seccomp profile or `unconfined` | Apply custom or default strict Seccomp and AppArmor/SELinux profiles | Restricts dangerous kernel system calls that could lead to container escape. |
| **Resource Limits** | Unlimited CPU / Memory | Enforce `--memory="512m" --cpus="1.0"` | Mitigates Denial of Service (DoS) via resource starvation. |
| **PID Limits** | Unlimited processes inside container | Set `--pids-limit=100` (adjust per workload) | Prevents fork-bomb Denial of Service attacks from exhausting host process tables. |
| **Logging** | Unbounded `json-file` | Use `syslog`, `journald`, or set `max-size` | Prevents disk-fill DoS attacks from runaway application logs. |

### Images, Secrets & Host Isolation

| Vector / Control | Insecure Default | Hardened Configuration | Security Rationale |
| :--- | :--- | :--- | :--- |
| **Base Images** | Full OS images (`ubuntu`, `debian`) with `:latest` tag | Use minimal/distroless images (`alpine`, `distroless`) pinned by SHA256 digest | Reduces attack surface by removing shells, package managers, and unverified updates. |
| **Secrets Management** | Passed via `ENV` variables or baked into `Dockerfile` | Use Docker Secrets (`/run/secrets`) or an external vault | Prevents credentials from leaking via `docker inspect`, logs, or image layers. |
| **Network Mode** | `--net=host` or default bridge | Use custom user-defined bridge networks | Prevents sniffing traffic across unrelated containers. |
| **Inter-Container Traffic** | Containers on default bridge can communicate freely | Set `"icc": false` in `daemon.json` and use explicit networks | Stops lateral movement if a single container on the host is compromised. |
| **User Namespaces** | Container `root` maps directly to Host `root` | Enable user namespace remapping (`userns-remap`) in `daemon.json` | Ensures container `root` is an unprivileged high-UID user on the host OS. |
| **Docker Socket** | Mounting `/var/run/docker.sock` inside containers | Never mount the Docker socket; use a restricted API proxy | Mounting the socket grants effective `root` control over the entire host machine. |

---

## 3. Memory & CPU Resource Constraints

Unbounded containers can consume all host RAM or CPU cycles, triggering the Linux kernel Out-of-Memory (OOM) killer to terminate critical host processes or starving neighboring containers.

### Granular Resource Control Matrix

| Resource Control | Flag / Setting | Hardened Configuration | Security & Stability Rationale |
| :--- | :--- | :--- | :--- |
| **Hard Memory Limit** | `--memory` (`-m`) | `--memory="512m"` | Caps maximum physical RAM a container can use before triggering a container-level OOM kill. |
| **Memory + Swap Limit** | `--memory-swap` | Set equal to `--memory` (e.g., `--memory="512m" --memory-swap="512m"`) | Disables swap usage so containers cannot degrade host disk I/O or bypass RAM caps. |
| **Soft Memory Limit** | `--memory-reservation` | `--memory-reservation="256m"` | Guarantees baseline RAM while allowing bursts up to `--memory` when the host has spare capacity. |
| **OOM Killer Protection** | `--oom-kill-disable` | Never enable (keep `false`) | Disabling OOM killer on a container risks crashing the entire host OS if memory fills up. |
| **CPU Quota (Cores)** | `--cpus` | `--cpus="1.5"` | Caps container usage to 1.5 CPU cores, preventing single-threaded or multi-threaded CPU starvation. |
| **CPU Relative Weight** | `--cpu-shares` | `--cpu-shares=512` (default is `1024`) | Prioritizes critical system containers over lower-priority workloads during CPU contention. |
| **CPU Core Pinning** | `--cpuset-cpus` | `--cpuset-cpus="0,1"` | Restricts noisy or latency-sensitive workloads to specific host CPU cores. |

---

## 4. NAS & Homelab Storage Isolation Checklist

When running Docker on a NAS (e.g., TrueNAS / TNAS) that holds personal files, isolate storage and network paths to eliminate ransomware and data-leak risks:

| Layer | Action Item | Details & Rationale | Priority |
| :--- | :--- | :--- | :--- |
| **Storage Datasets** | Separate personal docs and Docker volumes into distinct datasets | Keep personal files in `/mnt/pool/personal-docs` and container data in `/mnt/pool/docker-appdata`. Never mount `/mnt/pool` directly. | **Critical** |
| **NAS ACLs** | Block the Docker service UID/GID from personal datasets | Create a dedicated non-admin user (`UID 3000`) for containers and explicitly deny it read/write access to personal document shares. | **Critical** |
| **Read-Only Mounts** | Mount shared media/document folders with `:ro` | Use `/mnt/pool/shared-media:/media:ro` so a breached container cannot modify, encrypt, or delete files. | **Critical** |
| **Ransomware Recovery** | Enable automated ZFS snapshots + 3-2-1 offsite backups | Schedule hourly/daily snapshots with retention locks, plus encrypted offsite backups (e.g., Restic to Backblaze B2). | **Critical** |
| **Remote Access** | Eliminate router port forwarding; use a Mesh VPN | Never expose the NAS Web UI, SSH, or SMB to the internet. Use **Tailscale** or **WireGuard** for remote access. | **High** |
| **Port Binding** | Bind container ports to your NAS LAN or VPN IP | Use `192.168.1.50:3000:3000` instead of `0.0.0.0:3000:3000` so Docker cannot bypass host firewall rules. | **High** |
| **Socket Protection** | Use a Docker Socket Proxy for dashboards/monitoring | Route tools like Homepage or Portainer through `tecnativa/docker-socket-proxy` with read-only flags instead of mounting `/var/run/docker.sock`. | **High** |
---

## 5. Hardened `daemon.json` Baseline

Configure the Docker daemon (`/etc/docker/daemon.json`) to enforce secure defaults across all containers on the host:

```json
{
  "icc": false,
  "userns-remap": "default",
  "no-new-privileges": true,
  "live-restore": true,
  "userland-proxy": false,
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
```
*Note: Restart the Docker daemon (`sudo systemctl restart docker`) after applying changes.*

---

## 6. Image Build & Supply Chain Best Practices

* **Multi-Stage Builds:** Compile code and install build dependencies in a builder stage, then copy only the compiled binary into a clean runtime image.
* **Vulnerability Scanning:** Scan every image in your CI/CD pipeline or homelab before deployment using tools like **Trivy** or **Grype** (`trivy image --severity HIGH,CRITICAL <image_name>`).
* **`.dockerignore` File:** Always include a `.dockerignore` file excluding `.git`, `.env`, SSH keys, and local credentials so they are never accidentally copied into image layers.
* **Content Trust:** Enable Docker Content Trust (`export DOCKER_CONTENT_TRUST=1`) to verify cryptographic signatures on pulled images.

---

## 7. Master Hardened Homelab & NAS `docker-compose.yml` Template

Use this template as your baseline for deploying services on your NAS.

```yaml
# ==============================================================================
# HARDENED HOMELAB & NAS DOCKER COMPOSE TEMPLATE
# ==============================================================================
# Prerequisites on your NAS:
# 1. Create a dedicated non-admin user: UID 3000, GID 3000 (e.g., "docker-apps")
# 2. Ensure UID 3000 has ZERO permissions on /mnt/pool/personal-docs
# 3. Set ownership of /mnt/pool/docker-appdata to 3000:3000
# ==============================================================================

# Reusable YAML anchor for baseline container hardening
x-hardened-base: &hardened-base
  user: "3000:3000"
  read_only: true
  security_opt:
    - no-new-privileges:true
  cap_drop:
    - ALL
  pids_limit: 100
  restart: unless-stopped
  logging:
    driver: "json-file"
    options:
      max-size: "10m"
      max-file: "3"

services:
  # ----------------------------------------------------------------------------
  # 1. DOCKER SOCKET PROXY (Protects host from raw docker.sock exposure)
  # ----------------------------------------------------------------------------
  socket-proxy:
    image: tecnativa/docker-socket-proxy:latest
    container_name: socket-proxy
    read_only: true
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    cap_add:
      - CHOWN
      - SETGID
      - SETUID
    tmpfs:
      - /run
    volumes:
      # Only this proxy mounts the socket as read-only
      - /var/run/docker.sock:/var/run/docker.sock:ro
    environment:
      # Grant read-only container status visibility; block all write/exec actions
      CONTAINERS: 1
      IMAGES: 1
      INFO: 1
      POST: 0
      EXEC: 0
      VOLUMES: 0
      NETWORKS: 0
    networks:
      - socket-net
    deploy:
      resources:
        limits:
          cpus: "0.25"
          memory: 64M
    memswap_limit: 64m

  # ----------------------------------------------------------------------------
  # 2. HOMELAB DASHBOARD (Talks to Socket Proxy instead of raw Docker socket)
  # ----------------------------------------------------------------------------
  homepage:
    <<: *hardened-base
    image: ghcr.io/gethomepage/homepage:latest
    container_name: homepage
    tmpfs:
      - /tmp
      - /app/.next/cache
    volumes:
      # Dedicated appdata dataset only (no access to personal docs)
      - /mnt/pool/docker-appdata/homepage:/app/config:rw
    environment:
      PUID: "3000"
      PGID: "3000"
      DOCKER_HOST: "tcp://socket-proxy:2375"
    ports:
      # Bind only to your NAS LAN or Tailscale IP (replace with your NAS IP)
      - "192.168.1.50:3000:3000"
    networks:
      - socket-net
      - frontend-net
    depends_on:
      - socket-proxy
    deploy:
      resources:
        limits:
          cpus: "0.50"
          memory: 256M
        reservations:
          memory: 128M
    memswap_limit: 256m

  # ----------------------------------------------------------------------------
  # 3. DOCUMENT / MEDIA VIEWER EXAMPLE (Strict Read-Only Mount to NAS Data)
  # ----------------------------------------------------------------------------
  doc-viewer:
    <<: *hardened-base
    image: your-doc-or-media-app:latest
    container_name: doc-viewer
    tmpfs:
      - /tmp
      - /run
    volumes:
      # App config goes to docker-appdata
      - /mnt/pool/docker-appdata/doc-viewer:/config:rw
      # Personal docs/media mounted strictly READ-ONLY (:ro)
      - /mnt/pool/shared-media:/media:ro
    ports:
      - "192.168.1.50:8080:8080"
    networks:
      - frontend-net
      - backend-net
    deploy:
      resources:
        limits:
          cpus: "1.0"
          memory: 512M
        reservations:
          memory: 256M
    memswap_limit: 512m

  # ----------------------------------------------------------------------------
  # 4. INTERNAL DATABASE (Isolated on backend-net with zero external ports)
  # ----------------------------------------------------------------------------
  app-db:
    <<: *hardened-base
    image: postgres:16-alpine
    container_name: app-db
    tmpfs:
      - /tmp
      - /var/run/postgresql
    volumes:
      - /mnt/pool/docker-appdata/postgres:/var/lib/postgresql/data:rw
    environment:
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password
    secrets:
      - db_password
    networks:
      - backend-net
    deploy:
      resources:
        limits:
          cpus: "1.0"
          memory: 512M
    memswap_limit: 512m

# ==============================================================================
# SECRETS (Stored as chmod 600 files owned by 3000:3000 on NAS)
# ==============================================================================
secrets:
  db_password:
    file: /mnt/pool/docker-appdata/secrets/db_password.txt

# ==============================================================================
# SEGMENTED NETWORKS
# ==============================================================================
networks:
  socket-net:
    driver: bridge
    internal: true
  frontend-net:
    driver: bridge
  backend-net:
    driver: bridge
    internal: true
```
---

## 8. Lessons Learned from Troubleshooting

* **Read-only Root Filesystem Issues (`--read-only`):** Many legacy applications attempt to write PID files, cache, or logs to `/var` or `/tmp` upon startup.
  * **Fix:** Mount a `tmpfs` volume specifically to those paths (e.g., `--tmpfs /run --tmpfs /tmp`).
* **Non-Root User Permission Denials:** Switching from root to a custom UID often breaks access to mounted bind directories owned by root on the host.
  * **Fix:** Ensure host directory ownership matches the container UID/GID via `chown -R 3000:3000` prior to mounting.
* **Capabilities Dropping (`--cap-drop=ALL`):** Dropping all capabilities often breaks networking tools (like `ping` requiring `CAP_NET_RAW`) or user switching inside entrypoint scripts (`CHOWN`, `SETUID`, `SETGID`).
  * **Fix:** Iteratively add back only required capabilities using `--cap-add=NET_BIND_SERVICE`, etc.
* **Container Exits with Code `137` (SIGKILL):** The container exceeded its `--memory` limit and was terminated by the kernel OOM killer.
  * **Fix:** Inspect memory usage patterns via `docker stats` and adjust `--memory` or tune application heap limits (e.g., JVM `-Xmx` or Node.js `--max-old-space-size`).
* **Application Throttling / High Latency:** Setting `--cpus` too low causes the Linux Completely Fair Scheduler (CFS) to throttle container threads mid-request.
  * **Fix:** Check throttling metrics in `/sys/fs/cgroup/cpu.stat` (`nr_throttled`) and raise `--cpus` or use `--cpu-shares` for bursty workloads.

---

## 9. Verification Commands

Run the following commands to audit and verify your Docker daemon and running containers:

### Check for Privileged Containers
```bash
docker ps -q | xargs docker inspect --format '{{.Name}}: Privileged={{.HostConfig.Privileged}}'
```

### Inspect Container Capabilities
```bash
docker inspect --format '{{.Name}}: CapAdd={{.HostConfig.CapAdd}} CapDrop={{.HostConfig.CapDrop}}' <container_name>
```

### Verify Running User
```bash
docker exec -it <container_name> id
```

### Check for Exposed Docker Sockets
```bash
docker ps -q | xargs docker inspect --format '{{.Name}}: Mounts={{range .Mounts}}{{.Source}} {{end}}' | grep docker.sock
```

### Verify `no-new-privileges` and Security Options
```bash
docker inspect --format '{{.Name}}: SecurityOpt={{.HostConfig.SecurityOpt}}' <container_name>
```

### Check Live CPU & Memory Usage
```bash
docker stats --no-stream
```

### Inspect Configured Resource Limits
```bash
docker inspect --format '{{.Name}}: Memory={{.HostConfig.Memory}} Swap={{.HostConfig.MemorySwap}} CPUs={{.HostConfig.NanoCpus}}' <container_name>
```

### Check if a Container Was OOM-Killed
```bash
docker inspect --format '{{.Name}}: OOMKilled={{.State.OOMKilled}} ExitCode={{.State.ExitCode}}' <container_name>
```

### Scan Running Image for CVEs (using Trivy)
```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock aquasec/trivy image <image_name>
```

### Audit Docker Daemon Security Benchmarks
Use the open-source **Docker Bench for Security** script to automatically audit host and daemon configurations against CIS benchmarks:

```bash
git clone https://github.com
cd docker-bench-security
sudo sh docker-bench-security.sh
```
