# ADR-007: Adopt `wollomatic/socket-proxy` for Granular Docker API Access

* **Status:** Accepted
* **Date:** 2026-12-09
* **Deciders:** karthikeyan-karuppiah
* **Related ADRs:** ADR-004 (Planned Migration: NPM $\rightarrow$ Traefik v3)

## Context

Several infrastructure services require read-only access to the Docker Engine API to function dynamically:
1. **Grafana Alloy** currently mounts `/var/run/docker.sock:ro` directly while running as root (`0:0`) to perform container service discovery and stdout log scraping.
2. **Traefik v3** (planned under ADR-004) requires Docker API access to watch container lifecycle events and parse routing labels.

Mounting `/var/run/docker.sock` with the `:ro` option does not restrict API commands. Because Unix domain sockets rely on `send()` and `recv()` system calls rather than filesystem `write()` calls, a read-only bind mount only prevents deleting or modifying the socket file itself—any process with access can still issue full read and write commands to the Docker daemon.

Furthermore, the Docker Engine API does not cleanly separate safe and unsafe operations by HTTP verb. Even if write methods (`POST`, `PUT`, `DELETE`) are blocked, broad `GET` access still exposes sensitive endpoints such as `/containers/{id}/archive`, allowing an attacker to exfiltrate TLS certificates or secrets from running containers. Additionally, all container images in this repository undergo strict CI enforcement via `compose-lint` (OWASP / CIS Docker Benchmark) and Trivy CVE scanning.

## Options Considered

1. **Direct Read-Only Socket Mounts (`/var/run/docker.sock:ro`)**
   * *Pros:* Zero additional containers or network hops.
   * *Cons:* Security theater; POSIX socket semantics allow unrestricted `send()` calls over `:ro` bind mounts, exposing the entire Docker daemon API (`exec`, volumes, secrets, images) if a consumer container is compromised.

2. **`Tecnativa/docker-socket-proxy`**
   * *Pros:* Widely adopted; simple boolean environment variable configuration (`CONTAINERS=1`).
   * *Cons:* Built on Alpine Linux with HAProxy, introducing an underlying OS attack surface, shell binaries, and potential Trivy CVE noise. Coarse endpoint grouping exposes all read endpoints within an enabled category (including `/archive` when `CONTAINERS=1` is set) rather than restricting to specific paths.

3. **`wollomatic/socket-proxy`**
   * *Pros:* Minimal `from-scratch` Go binary with zero OS dependencies, no shell, and memory safety. Supports strict Go regular expression filtering per HTTP method and per-client IP allowlisting (`-allowfrom`).
   * *Cons:* Requires explicit regex configuration rather than simple boolean flags.

## Decision

We will deploy **`wollomatic/socket-proxy`** on an isolated, internal-only bridge network (`socket-proxy`) to mediate all read-only Docker API requests for **Grafana Alloy** and the upcoming **Traefik v3** ingress controller.

* **Least-Privilege Regex Filtering:** Configure `wollomatic/socket-proxy` to allow only `GET` requests matching exact required paths (`/v1\.[0-9]+/(containers/json|events|version|info)`), explicitly blocking all `POST`, `PUT`, `DELETE`, `/exec`, and `/archive` endpoints.
* **Client Isolation:** Restrict proxy access via `-allowfrom` to the static internal IP addresses/hostnames of `alloy` and `traefik`.
* **GitOps Exception (`Doco-CD`):** `doco-cd` requires full lifecycle write permissions (`POST`/`DELETE`) to reconcile Compose stacks and will retain its isolated, direct socket mount rather than routing destructive write operations over TCP.

## Consequences

### Positive
* **True API Boundary:** Replaces ineffective `:ro` filesystem mounts with strict HTTP path-level authorization, blocking container archive exfiltration and write operations.
* **Zero-Dependency Security & Clean CI:** The `from-scratch` image natively satisfies `read_only: true`, `cap_drop: [ALL]`, and `no-new-privileges: true` in `compose-lint` while eliminating OS-level package vulnerabilities in Trivy scans.
* **Eliminated Root Socket Exposure:** Removes direct `/var/run/docker.sock` mounts from `alloy` and prevents future direct mounts in `traefik`.
* **Auditability:** Built-in request logging provides clear visibility into exact API calls made by downstream consumers during debugging.

### Negative
* **Configuration Overhead:** Upgrading consumer services (e.g., major Traefik or Alloy versions) may occasionally require updating regex patterns if new Docker API endpoints are queried.
* **Static Topology Trust:** Authorization relies on internal network IP/hostname isolation rather than cryptographic client identity.

## References

* [Docker Socket Myths — Adam Faris (2026)](https://github.io): Technical analysis of POSIX Unix socket `send()` behavior on `:ro` bind mounts and `GET /containers/{id}/archive` exfiltration risks.
