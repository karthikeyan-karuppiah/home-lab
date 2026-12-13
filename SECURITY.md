# Security Policy

## Scope & Threat Model

This repository declaratively manages an on-premise **TerraMaster F4-424 Pro** infrastructure cluster using GitOps (**Doco-CD**). While the repository is public to share architectural patterns and DevSecOps automation, the live cluster operates under a **Split-Tunnel Zero-Trust Perimeter** ([ADR-003](docs/adr/003-wireguard-only-zero-trust-perimeter.md)):

* **Single Public Edge Port:** Only authenticated WireGuard UDP traffic (`51820/udp`) is exposed at the network perimeter.
* **Zero Direct Socket Exposure:** Application and telemetry containers are prohibited from mounting `/var/run/docker.sock`; read-only discovery is mediated via `wollomatic/socket-proxy` ([ADR-007](docs/adr/007-wollomatic-socket-proxy.md)).
* **Encrypted Secrets at Rest:** All sensitive credentials, TLS keys, and user hashes are encrypted in Git using **Mozilla SOPS + `age`** ([ADR-002](docs/adr/002-mozilla-sops-age-encryption.md)).

---

## Automated Security Controls & Patching Cadence

| Control Layer | Tooling | Enforcement & Cadence |
| :--- | :--- | :--- |
| **Secret Leak Prevention** | Gitleaks & Trivy FS | Runs on every pull request and push to `main` (blocks merge on detection). |
| **Compose & CIS Hardening** | `compose-lint` | Enforces `no-new-privileges`, `cap_drop: [ALL]`, `read_only` root filesystems, and digest pinning. |
| **Container Vulnerability & SBOM** | Trivy | Scans referenced images for `CRITICAL` and `HIGH` CVEs and generates CycloneDX SBOM artifacts. |
| **Dependency & Digest Updates** | Renovate Bot | Runs daily (`01:30 Europe/Stockholm`) to pin and update immutable `@sha256` image digests and GitHub Actions. |

### Remediation SLAs
* **Critical / High CVEs (`CRITICAL` / `HIGH`):** Triaged and patched via Renovate or manual digest bump within **48 hours** of upstream fix availability.
* **Suspected Secret or Key Exposure:** Immediate revocation and rotation of the affected `age` keypair, WireGuard peer keys, and Authelia session/JWT secrets.

---

## Reporting a Vulnerability

If you discover a security misconfiguration, accidental secret exposure, or CI/CD vulnerability in this repository:

1. **Do not open a public GitHub Issue** containing sensitive details or exploit payloads.
2. Report the finding privately via **GitHub Private Vulnerability Reporting** under the repository's **Security → Advisories** tab.
3. Include the affected file path, workflow, or Compose stack along with steps to reproduce.

You will receive an acknowledgment within **48 hours** and an update once remediation has been verified and merged.
