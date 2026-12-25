## Validation & Testing Depth (The 4-Layer Pipeline)

Every pull request passes through four progressive validation stages—from fast static analysis at the base to live container verification at the peak—before it can be merged to `main` and reconciled by Doco-CD:

```text
                    /\
                   /  \
                  / 4. \      Ephemeral Integration & Smoke Tests
                 /------\     (Auth, DNS, VPN runtime verification)
                /   3.   \    Compose Config Dry-Runs
               /----------\   (Variable interpolation & merge validation)
              /     2.     \  Policy-as-Code (OPA / Conftest)
             /--------------\ (Custom architectural & ADR enforcement)
            /       1.       \ Static Linting & Security Scanning
           /------------------\ (Syntax, secrets, CVEs, CIS benchmarks)
```

### 1. Static & Supply-Chain Scanning *(Base)*
`yamllint`, `compose-lint`, Gitleaks, and Trivy verify YAML syntax, generic CIS Docker container hardening, secret leaks, and image CVEs in seconds.

### 2. Policy-as-Code (`Conftest` / `Rego`) *(Architectural Guardrails)*
Evaluates all Compose files under `apps/` against custom architectural policies in `policy/` that generic linters cannot express:
* **Zero-Trust Port Matrix:** Only `wg-easy`, `blocky`, and `nginx-proxy-manager` may map host ports.
* **Micro-Segmentation:** `redis` must only attach to `authelia-internal`.
* **Socket Proxy Isolation:** Only `socket-proxy` may mount `/var/run/docker.sock`.
* **NAS Storage Compliance:** Host mounts must target `/Volume1/` or relative paths, and `read_only` services must mount `tmpfs` for `/tmp`.

### 3. Compose Config Dry-Run *(Compilation Check)*
Generates `.env.ci` with dummy values and runs `docker compose config --quiet` to verify variable interpolation and YAML merges without decrypting SOPS files.

### 4. Ephemeral Smoke & Integration Tests *(Runtime Proof)*
Breaking the three words down makes the concept clear:
* **Ephemeral (Temporary / Disposable):** The test runs inside a fresh, throwaway virtual machine (like GitHub's `ubuntu-latest` runner) that is created just for your pull request and completely wiped out a few minutes later. Nothing touches your real TerraMaster NAS.
* **Smoke Tests ("Does it catch fire on startup?"):** Quick, basic checks to prove the containers actually start without crashing—such as verifying `docker compose up` succeeds and hitting Authelia's `/api/health` endpoint to make sure the web server is alive.
* **Integration Tests ("Do the pieces work together?"):** Checks that verify multiple containers can communicate across your Docker networks as designed—such as confirming Authelia successfully connects to Redis over `authelia-internal`, or running `dig` to prove Blocky DNS actually answers queries on port `53`.

Specifically, we create temporary `/Volume1/DockerAppsData/` stub directories on the runner and boot core perimeter services to verify:
* **Auth & Session Store:** Authelia `/api/health` responds cleanly with Redis connected over `authelia-internal`.
* **DNS Resolution:** Blocky resolves internal rewrites and sinkholes blocked domains on port `53`.
* **VPN Interface:** WireGuard (`wg-easy`) initializes `wg0` cleanly against the runner kernel.

---

### Running Policy Checks Locally
You can validate Compose changes against `policy/` locally using Docker before pushing:

```bash
docker run --rm -v "\$(pwd):/project" openpolicyagent/conftest test /project/apps/tnas/docker-compose.yml -p /project/policy/
```
