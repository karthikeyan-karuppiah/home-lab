# CI/CD Infrastructure & Automation

This monorepo uses a multi-stage, zero-trust pipeline that validates every change before it can reach the live cluster.

```text
[ Pull Request Opened ]
         │
         ├──► (Pipeline 3) PR Title Linter  ──► Checks Semantic Compliance
         └──► (Pipeline 1) CI Engine        ──► Lint · Secrets · Compose Security · Image CVE/SBOM
                                   │
                            [ Merge to main ]
                                   │
                                   ▼
                     (Pipeline 1) CI Success Gate
                                   │
                    (Artifact Transit Upload)
                                   │
                                   ▼
                 (Pipeline 2) Release Management (CD)
                                   │
                                   ▼
                   Google Release Please Automation
```

---

## 1. Continuous Integration (`.github/workflows/ci.yaml`)

Runs on every push and pull request. Designed to fail fast on bad configuration.

| Check | Tool | Purpose |
|-------|------|---------|
| **Secret Detection** | Gitleaks + Trivy FS | Full history + filesystem scan for credential leaks |
| **Compose Security** | compose-lint | Enforces CIS/OWASP Docker practices (no privileged, no dangerous capabilities, resource limits, etc.) |
| **Container Image Scanning** | Trivy | CRITICAL/HIGH CVE detection + CycloneDX SBOM generation |
| **Static Analysis** | Hadolint + Yamllint | Dockerfile best practices and YAML quality |
| **Compose Validation** | `docker compose config` | Structural integrity of every Compose file |
| **Artifact Packaging** | GitHub Actions | Verified metadata packaged for the release pipeline |

---

## 2. Release Management (`.github/workflows/release.yaml`)

Triggered only after a successful CI run on the `main` branch (`workflow_run`).

- Verifies the integrity of the artifact produced by CI
- Runs **Google Release Please** to:
  - Parse Conventional Commits
  - Generate changelog entries
  - Cut versioned GitHub Releases

---

## 3. PR Title Linter (`.github/workflows/pr-lint.yml`)

Enforces [Conventional Commits](https://www.conventionalcommits.org/) on pull request titles (`feat:`, `fix:`, `chore:`, etc.).

This keeps the git history clean and prevents the release automation from breaking.

---

## Dependency Management

[Renovate](https://renovatebot.com) runs daily and is configured with a clear risk hierarchy:

| Update Type | Behaviour |
|-------------|-----------|
| Digest / Pin / Patch | Auto-merged after CI passes |
| Minor | Requires manual review |
| Major | Requires Dependency Dashboard approval |
| Critical perimeter services (WireGuard, Authelia, NPM, Blocky, Doco-CD) | Never auto-merged |

Image digests are pinned to immutable `@sha256` references for supply-chain integrity.

---

## Related Documents

- [SECURITY.md](../SECURITY.md) — threat model and vulnerability reporting
- [Architecture Decision Records](adr/) — why these tooling choices were made
