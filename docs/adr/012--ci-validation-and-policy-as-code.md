# ADR-00X: Policy-as-Code and Ephemeral Runtime Validation in CI

* **Status:** Accepted
* **Date:** 2026-12-22
* **Deciders:** Karthikeyan Karuppiah
* **Related:** `ARCHITECTURE.md`, `docs/validation-and-delivery.md`

---

## Context & Problem Statement

Our GitOps workflow relies on **Doco-CD** to automatically reconcile changes merged into `main` directly onto the live **TerraMaster F4-424 Pro** NAS. While our initial CI pipeline enforced strong static hygiene (`yamllint`, `compose-lint`, Gitleaks, Trivy, and SHA-256 digest pinning), it lacked **architectural guardrail enforcement** and **runtime validation**:

1. **Generic linters lack architectural context:** `compose-lint` validates CIS Docker benchmarks, but cannot enforce project-specific invariants such as our zero-trust host port matrix, `authelia-internal` network isolation for Redis, or `/Volume1/` storage conventions.
2. **Encrypted secrets hide configuration errors:** Because secrets are encrypted at rest with SOPS + `age`, missing `.env` variables, broken YAML anchors, or invalid volume paths can pass static linting and fail only when Doco-CD attempts deployment on the NAS.
3. **No runtime proof of critical paths:** Static YAML checks cannot verify that core perimeter components (Authelia, Redis, Blocky DNS, and WireGuard) start cleanly and communicate across Docker bridge networks.

We needed a validation strategy that catches architectural drift and runtime regressions in GitHub Actions **before** Doco-CD reconciles changes onto production hardware.

---

## Considered Alternatives

### 1. Policy-as-Code Engine (Architectural Guardrails)

| Option | Pros | Cons | Verdict |
| :--- | :--- | :--- | :--- |
| **Rely solely on `compose-lint` + PR reviews** | Zero extra tooling or maintenance overhead. | Cannot express custom network, port, or NAS storage rules; relies on human vigilance during Renovate PRs. | **Rejected** |
| **Custom Python / Bash validation scripts** | Familiar syntax; no external binary required. | Imperative YAML parsing becomes brittle as rules grow; poor error reporting compared to dedicated policy engines. | **Rejected** |
| **Kyverno CLI** | Rich YAML policy model; familiar in Kubernetes ecosystems. | Primarily designed around Kubernetes resource schemas; awkward fit for standalone Docker Compose files. | **Rejected** |
| **OPA / Conftest (Rego)** | Native support for arbitrary YAML/JSON; declarative rules; fast single-binary execution in CI; industry standard. | Requires learning basic Rego syntax. | **Selected** |

### 2. Runtime & Integration Testing Strategy

| Option | Pros | Cons | Verdict |
| :--- | :--- | :--- | :--- |
| **Decrypt real SOPS secrets in CI** | Tests against exact production values. | Exposes an `age` decryption key to GitHub Actions runners; unnecessary risk for pull requests. | **Rejected** |
| **Self-hosted runner on the TerraMaster NAS** | Direct access to `/Volume1` paths and hardware. | Security risk running untrusted PR workflows on the NAS; creates resource contention and disk wear. | **Rejected** |
| **Dedicated staging NAS / VM** | Full hardware parity. | High cost, power draw, and maintenance overhead for a single-node home lab. | **Rejected** |
| **Ephemeral GitHub Runner + Mocked Paths/Env** | Zero extra hardware; protects production `age` keys; validates `docker compose config` and core container health in ~45 seconds. | Requires maintaining a lightweight `.env.ci` mock and stubbing `/Volume1` directories in CI. | **Selected** |

---

## Decision

We will implement a **four-layer validation pipeline** in GitHub Actions:

1. **Static & Security Linting (`yamllint`, `compose-lint`, Trivy, Gitleaks):** Retained as fast-fail checks for syntax, CVEs, secrets, and CIS hardening.
2. **Policy-as-Code (`OPA / Conftest`):** Added in `policy/` to enforce repository-specific architectural invariants (host port allowlist, Redis network micro-segmentation, socket-proxy exclusivity, and `/Volume1/` + `tmpfs` storage rules).
3. **Compose Config Dry-Run:** Runs `docker compose --env-file .env.ci config --quiet` using mocked environment variables to validate interpolation and file merges without exposing SOPS keys.
4. **Ephemeral Critical-Path Smoke Tests:** Stubs `/Volume1/DockerAppsData/` on `ubuntu-latest` and boots core perimeter containers (`authelia`, `redis`, `blocky`, `wg-easy`) to verify healthchecks, DNS resolution (`dig`), and Auth health endpoints (`curl`).

---

## Consequences

### Positive
* **Safe autonomous GitOps:** Doco-CD only reconciles configurations that have proven they compile and pass architectural policies.
* **Guardrails for Renovate:** Automated dependency PRs cannot silently introduce unexpected host ports, unpinned images, or broken container startup behavior.
* **Zero secret exposure:** Production `age` keys remain strictly offline/on-NAS; CI never needs decryption access.
* **Executable documentation:** Rego rules in `policy/` act as machine-verified enforcement of `ARCHITECTURE.md`.

### Negative & Mitigations
* **CI runtime increase (~30–60s):** Pulling images and running smoke tests slows down PR feedback slightly. *Mitigation:* Static checks and Conftest run in a separate parallel job so syntax/policy failures fail within seconds.
* **Mock drift:** Adding new environment variables or NAS bind mounts requires updating CI mocks. *Mitigation:* CI dynamically generates dummy keys from `.env` templates and creates required stub paths automatically before running `docker compose`.
