# CI/CD Infrastructure & Automation

This monorepo uses a multi-stage, zero-trust pipeline that validates every change before it can reach the live TerraMaster NAS cluster. Reusable logic is cleanly split between:
- **External shared DevSecOps composite actions** (`karthikeyan-karuppiah/devsecops-actions`) for standardized commit linting, static analysis, and Trivy security scanning across repositories.
- **Local reusable workflows** (`.github/workflows/policy-check.yaml` and `.github/workflows/smoke-test.yaml`) for home-lab-specific OPA/Conftest architectural guardrails and TerraMaster NAS runtime smoke tests.

```text
[ Pull Request / Push ]
         │
         ├──► (Pipeline 3) PR Title Linter (pr-lint.yaml) ──► Semantic PR Title Check
         └──► (Pipeline 1) CI Orchestrator (ci.yaml)
                   │
                   ▼
         [ Gate 1: Actions Lockfile (gh-actions-lock) ]
                   │
       ┌───────────┼───────────┬───────────┬──────────────────┬──────────────────┐
       ▼           ▼           ▼           ▼                  ▼                  ▼
  Commit Lint   Static     Secret Scan  Trivy Scan     Policy-as-Code      Smoke Tests
  (push only)  Linting     (Gitleaks)   (CVE/SBOM)   (policy-check.yaml) (smoke-test.yaml)
   [Shared]    [Shared]                  [Shared]       [Local Workflow]    [Local Workflow]
       │           │           │           │                  │                  │
       └───────────┴───────────┴───────────┴──────────────────┴──────────────────┘
                                           │
                                           ▼
                              [ Gate 2: CI Gatekeeper ]
                                           │
                                    [ Merge to main ]
                                           │
                                           ▼
                        (Pipeline 2) Release Management (release.yaml)
                                           │
                                           ▼
                          Google Release Please Automation
```

---

## 1. Continuous Integration (`.github/workflows/ci.yaml`)

`ci.yaml` acts as the central orchestrator on every push and pull request to `main`. It enforces a two-gate zero-trust architecture (`Verify Actions Lockfile` → parallel validation → `CI Gatekeeper`), combining **shared DevSecOps composite actions** (`karthikeyan-karuppiah/devsecops-actions@v1.2.1`) with **local reusable workflows** (`workflow_call`).

| Stage / Check | Source / Tool | Purpose |
|---------------|---------------|---------|
| **Supply-Chain Lockfile Gate** | `gh-actions-lock` (`actions.lock`) | Verifies all external GitHub Actions (including `devsecops-actions`, `gitleaks-action`, and `checkout`) match pinned digests before downstream jobs run |
| **Commit Message Validation** | Shared Action: `devsecops-actions/validate-push-commit@v1.2.1` (push only) | Enforces Conventional Commits formatting on direct branch pushes |
| **Static Analysis & Linting** | Shared Action: `devsecops-actions/lint-containers@v1.2.1` (`yamllint`, `compose-lint`, `Hadolint`) | Validates YAML formatting (`.yamllint.yml`), Compose best practices, and Dockerfile hygiene |
| **Secret Detection** | `gitleaks/gitleaks-action@v2.3.9` | Full git history and PR diff scan to prevent credential or SOPS key leaks |
| **Container Image & IaC Scanning** | Shared Action: `devsecops-actions/trivy-security@v1.2.1` (`v0.76.1`) | Scans filesystem, IaC/Compose misconfigurations, and container images for CVEs while generating CycloneDX SBOMs |
| **Policy-as-Code Guardrails** | Local Reusable Workflow: `.github/workflows/policy-check.yaml` (OPA / Conftest `v0.71.1`) | Runs Rego unit tests and enforces custom NAS architectural & security ADRs across all Compose manifests |
| **Dry-Run & Runtime Smoke Tests** | Local Reusable Workflow: `.github/workflows/smoke-test.yaml` (Docker Compose) | Compiles every Compose file and boots core stacks (Authelia, Redis, Blocky, Observability, Nginx) to verify live health |
| **CI Gatekeeper** | `ci-status` aggregator | Single consolidated status check required by branch protection rules |

---

## 2. Shared DevSecOps Actions (`karthikeyan-karuppiah/devsecops-actions`)

Cross-repository security and linting standards are maintained centrally in [`karthikeyan-karuppiah/devsecops-actions`](https://github.com/karthikeyan-karuppiah/devsecops-actions) and pinned via `actions.lock`:

- **`validate-push-commit@v1.2.1`**: Validates commit messages on direct pushes to `main` against Conventional Commits rules.
- **`lint-containers@v1.2.1`**: Wraps `yamllint` (using `.yamllint.yml`), `docker compose config`, `compose-lint`, and `Hadolint` into a single standardized lint step.
- **`trivy-security@v1.2.1`**: Runs Trivy (`v0.76.1`) across repository files, Compose configs, and container images, uploading SARIF findings to the GitHub Security tab.

---

## 3. Local Reusable Workflow: Policy-as-Code (`.github/workflows/policy-check.yaml`)

Triggered by `ci.yaml` via `workflow_call` after the lockfile gate passes. Uses **Open Policy Agent (OPA) / Conftest** (`v0.71.1`) to run `conftest verify` (unit tests in `policy/*_test.rego`) and `conftest test` against every Compose manifest under `apps/`.

| Enforced Guardrail | Rule Behavior |
|--------------------|---------------|
| **Zero-Trust Port Matrix** | Restricts host `ports:` bindings strictly to approved edge/gateway services (`wg-easy`, `blocky`, `nginx-proxy-manager`, `nginx`) |
| **Redis Micro-Segmentation** | Ensures `redis` attaches exclusively to the isolated `authelia-internal` network |
| **NAS Storage Strategy** | Requires bind mounts (both short and long Compose syntax) to stay under `/Volume1/` or relative `./` paths (excluding `socket-proxy` and `wg-easy`) |
| **Immutable Digest Pinning** | Requires every container `image:` reference to pin an immutable `@sha256:<64-hex-chars>` digest |
| **Least-Privilege Runtime** | Forbids `privileged: true` across all container definitions |

---

## 4. Local Reusable Workflow: Dry-Run & Runtime Smoke Tests (`.github/workflows/smoke-test.yaml`)

Triggered by `ci.yaml` via `workflow_call` after the lockfile gate passes. Because GitHub-hosted Ubuntu runners lack TerraMaster NAS `/Volume1/` mounts and SOPS/age private decryption keys, this workflow constructs an isolated rehearsal environment before booting containers:

1. **Mocked NAS Paths & Permissions:** Creates `/Volume1/DockerAppsData/...` and `/Volume1/homes/ci_user/...` directories, seeds checked-in configurations, and sets writable permissions for non-root containers (`grafana` UID `472`, `prometheus` UID `65534`).
2. **SOPS Secret Substitution:** Replaces `users_database.enc.yml` with a temporary plaintext CI user fixture and substitutes `ENC[...]` values in `*.enc.env` and `.env.ci` with 36-character dummy strings so startup schema and minimum secret length checks pass without exposing production secrets.
3. **Static Config Compilation:** Runs `docker compose --project-directory <app-dir> config --quiet` across every Compose file in `apps/` to catch syntax errors, broken YAML anchors, or missing variable interpolations.
4. **Host Runner Networking:** Disables `systemd-resolved`'s stub listener (`127.0.0.53:53`) to free host port `53` for Blocky and pre-creates external bridge networks (`proxy`, `monitoring`).
5. **Staged Startup & Live Health Probes:** Boots services in dependency order and verifies live endpoints:
   - **Stage 1 (Core Perimeter):** `authelia-redis` + `authelia` (`/api/health`) and `blocky` (`dig @127.0.0.1 -p 53 example.com`)
   - **Stage 2 (Observability):** `prometheus` (`/-/ready`), `grafana` (`/api/health`), and alerting services
   - **Stage 3 (Edge Proxy):** `nginx` (`nginx -t` config and upstream resolution check)

---

## 5. Release Management (`.github/workflows/release.yaml`)

Triggered only after a successful CI run on the `main` branch (`workflow_run`).

- Verifies the integrity of the metadata artifact produced by CI
- Runs **Google Release Please** to:
  - Parse Conventional Commits
  - Generate changelog entries
  - Cut versioned GitHub Releases

---

## 6. PR Title Linter (`.github/workflows/pr-lint.yaml`)

Enforces [Conventional Commits](https://www.conventionalcommits.org/) on pull request titles (`feat:`, `fix:`, `chore:`, `ci:`, etc.).

This keeps the git history clean and prevents the release automation from breaking.

---

## Dependency Management

[Mend Renovate](https://www.mend.io/renovate/) runs daily and is configured with a clear risk hierarchy:

| Update Type | Behaviour |
|-------------|-----------|
| Digest / Pin / Patch | Auto-merged after CI passes |
| Minor | Requires manual review |
| Major | Requires Dependency Dashboard approval |
| Critical perimeter services (WireGuard, Authelia, NPM, Blocky, Doco-CD) | Never auto-merged |

Image digests are pinned to immutable `@sha256` references for supply-chain integrity—enforced both by Renovate configuration and by the Conftest Rego policy in `policy-check.yaml`.

---

## Related Documents

- [SECURITY.md](../SECURITY.md) — threat model and vulnerability reporting
- [Architecture Decision Records](adr/) — why these tooling choices were made
