# ADR-010: Runtime Docker Engine Audit Logging & Alerting

* **Status:** Accepted
* **Date:** 2026-12-19
* **Deciders:** Karthikeyan Karuppiah
* **Related ADRs:** ADR-001 (Docker Compose on TerraMaster TOS), ADR-007 (Socket Proxy Isolation)

---

## Context

The repository enforces strong build-time, supply-chain, and static configuration security controls:
* **CI/CD Supply-Chain Scanning:** Trivy CVE/SBOM checks, Gitleaks secret scanning, `yamllint`, and `compose-lint` (OWASP / CIS Docker Benchmark enforcement).
* **Runtime Isolation:** Non-root execution where supported, `read_only: true` root filesystems, `cap_drop: ALL`, `no-new-privileges:true`, and zero direct `/var/run/docker.sock` mounts via `wollomatic/socket-proxy` (`ADR-007`).
* **Application Telemetry:** Grafana Alloy tails container `stdout`/`stderr` JSON logs into Loki for centralized debugging and request tracing.

However, **runtime threat detection** remains a blind spot. Standard container console logs do not capture Docker daemon control-plane mutations—such as an attacker or operator running `docker exec` inside a running container, spawning unauthorized containers outside Doco-CD reconciliation, or modifying container networks and volumes.

While kernel-level eBPF runtime security engines (such as **Cilium Tetragon** or **Falco**) provide deep syscall visibility and enforcement, running custom eBPF probes on **TerraMaster TOS** introduces kernel compatibility and stability risks prior to our planned migration to **Talos Linux Kubernetes** (`ADR-001`).

---

## Decision

We will implement lightweight, kernel-independent **Docker Engine runtime audit logging and alerting** on the TerraMaster NAS (`192.168.1.110`) by:

1. **Deploying a Hardened `docker-event-watcher` Sidecar:** Run a minimal, unprivileged `docker:27-cli` container (`user: "65534:65534"`, `read_only: true`, `cap_drop: ALL`, `no-new-privileges:true`) executing `docker events --format '{{json .}}'` against `tcp://socket-proxy:2375`.
2. **Enforcing Strict Socket Proxy Allowlisting (`ADR-007`):** Authorize `docker-event-watcher` in `wollomatic/socket-proxy` (`-allowfrom=alloy,traefik,docker-event-watcher`) with read-only access strictly limited to `/_ping`, `/version`, and `/events` (blocking `/logs`, `/archive`, `/exec`, and all mutating HTTP verbs).
3. **Reusing Existing Alloy -> Loki -> Grafana Alerting Pipeline:** Stream single-line JSON events to container `stdout` so Grafana Alloy automatically ingests them into Loki (`{container="docker-event-watcher", host="tnas"}`), triggering provisioned Grafana LogQL alerts (`security-alerts.yaml`) routed to mobile push notifications via `grafana-ntfy` -> `ntfy`.
4. **Suppressing GitOps Noise via Metadata Filtering:** Filter container `create` alerts to trigger only when `com.docker.compose.project` is empty (and exclude ephemeral `renovate.*` utility containers) so legitimate Doco-CD stack deployments remain silent while ad-hoc `docker run` commands trigger alerts. Match `exec_start` (ignoring the paired `exec_create` event) so each `docker exec` invocation produces a single notification.
5. **Deferring eBPF Syscall Enforcement to Talos Linux:** Re-evaluate **Cilium Tetragon** or **Falco** once workloads migrate from TerraMaster TOS to Talos Linux Kubernetes (`ADR-001`), where modern eBPF kernel support is guaranteed out of the box.

---

## Consequences

### Positive
* **Zero Kernel or Host Dependencies:** Requires no kernel modules, privileged containers, or host `auditd` modifications on TerraMaster TOS.
* **Immediate Detection of High-Risk Actions:** Alerts within 60 seconds whenever `exec_start` runs inside any container or an unmanaged container is spawned outside Docker Compose / Doco-CD workflows.
* **Low False-Positive Rate During Deployments:** Excluding Compose-labeled containers (`com.docker.compose.project`) and Renovate runs prevents alert fatigue during routine GitOps updates without requiring manual container allowlists.
* **Zero Direct Socket Exposure:** Preserves `ADR-007`'s single-socket boundary by routing all Docker Engine API calls through `wollomatic/socket-proxy`.
* **100% Declarative GitOps:** Alert rules (`security-alerts.yaml`) and service definitions are version-controlled in Git and reconciled by Doco-CD.

### Negative / Trade-Offs
* **Control-Plane Visibility Only (No Syscall Inspection):** Captures Docker daemon API events (`exec`, `create`, `start`, `die`, `oom`, `mount`), but cannot detect in-container process execution or file tampering that occurs without invoking the Docker Engine API (e.g., an exploit inside an already-running web process).
* **Compose Label Trust Boundary:** Filtering out containers with `com.docker.compose.project` assumes an unauthorized actor does not manually spoof Compose project labels when invoking the Docker API (though `docker exec` detection remains unconditional).
* **Ephemeral 12-Hour Log Retention:** Because Loki runs on a 12-hour `tmpfs` RAM buffer (`256M`), historical Docker audit events older than 12 hours are purged automatically unless captured in mobile alert notifications.
* **Alert Noise During Manual Maintenance:** Legitimate `docker exec` debugging sessions or manual restarts will trigger critical alerts unless temporarily muted via a Grafana Silence.

---

## Alternatives Considered

| Alternative | Why Rejected |
| :--- | :--- |
| **Cilium Tetragon / Falco (eBPF)** | Requires modern, predictable Linux kernel headers/BTF support; risky on TerraMaster TOS vendor kernels. Deferred until Talos Linux migration (`ADR-001`). |
| **Mounting `/var/run/docker.sock` directly** | Violates `ADR-007` and CIS Docker Benchmark rule `CL-0001` by granting unrestricted root-equivalent host access. |
| **Host `auditd` Log Forwarding** | TerraMaster TOS resets or lacks standard `auditd` packages across OS updates, breaking bare-metal reproducibility. |
