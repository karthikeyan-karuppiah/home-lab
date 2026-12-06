# ADR-006: Upgrade `wg-easy` to v15 for Stateful Credential Management

* **Status:** Accepted
* **Date:** 2026-12-06
* **Related ADRs:** [ADR-002](ADR-002-sops-age-secret-encryption.md), [ADR-003](ADR-003-wireguard-zero-trust-perimeter.md)

## Context

In `wg-easy` v14, administrative authentication and default tunnel settings (`WG_PASSWORD_HASH`, `WG_HOST`, `WG_DEFAULT_DNS`, and `WG_ALLOWED_IPS`) were configured via environment variables injected from a SOPS-encrypted file (`docker-compose.enc.env`).

During automated CI security scanning (`compose-lint`), this pattern triggered **HIGH CL-0020**:
* Passing credentials through `env_file` exposes decrypted values inside container metadata (`docker inspect`), `/proc/<pid>/environ`, and `docker compose config`.
* Any process or observability collector with access to the Docker daemon socket can read these environment variables in plain text, violating **OWASP Docker Security Cheat Sheet Rule #12**.
* Furthermore, `wg-easy` v14 does not natively support the `*_FILE` convention for Docker Secrets without overriding the container's default `entrypoint` with custom shell wrappers.

## Decision

We will upgrade `wg-easy` from **v14** to **v15** (`ghcr.io/wg-easy/wg-easy:15`) and remove `docker-compose.enc.env` from the WireGuard stack entirely.

* **Web-Managed Credentials & Config:** `wg-easy` v15 deprecates `PASSWORD_HASH`, `WG_HOST`, `WG_DEFAULT_DNS`, and `WG_ALLOWED_IPS` environment variables in favor of a browser-based first-time setup wizard that stores hashed credentials and network settings inside `/etc/wireguard`.
* **Reverse Proxy Compatibility:** Because Nginx Proxy Manager (`proxy` bridge network) terminates TLS externally on port `8443` and forwards internal HTTP traffic to `wg-easy:51821`, `INSECURE=true` is set to allow session cookies over the internal bridge network.
* **Kernel & Capability Alignment:** Added a read-only bind mount for `/lib/modules:/lib/modules:ro` and the `NET_RAW` capability required by v15's firewall and interface management.

## Consequences

### Positive
* **Eliminates Secret Exposure (`CL-0020`):** No credentials exist in container environment metadata, `docker inspect`, or Git-tracked `.env` files for WireGuard.
* **Preserves Disaster Recovery:** Administrative credentials and peer configurations reside in `/Volume1/DockerAppsData/Wireguard`, which is already included in daily client-side AES-256 **Restic** snapshots to Backblaze B2.
* **Active Upstream Support:** Moves off the deprecated v14 release line onto the actively maintained v15 branch tracked by **Renovate**.

### Negative / Trade-offs
* **Manual Migration Step:** Upgrading from v14 to v15 requires exporting `wg0.json` from the v14 UI and re-importing it during the v15 setup wizard rather than an in-place container restart.
* **Stateful UI Configuration:** Hostname (`WG_HOST`), DNS, and split-tunnel `AllowedIPs` defaults are now persisted in the SQLite database rather than declared in Git YAML, making Restic volume backups critical for bare-metal recovery.
