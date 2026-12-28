## Validation & Testing Depth (The 4-Layer Pipeline)

Every pull request passes through four progressive validation stages—from fast static analysis at the base to live container verification at the peak—before it can be merged to `main` and reconciled by Doco-CD:

```mermaid
flowchart BT
    L1["<b>1. Static Linting & Security Scanning</b><br/>Syntax, secrets, CVEs, CIS benchmarks"]
    L2["<b>2. Policy-as-Code (OPA / Conftest)</b><br/>Custom architectural & ADR enforcement"]
    L3["<b>3. Compose Config Dry-Runs</b><br/>Variable interpolation & merge validation"]
    L4["<b>4. Ephemeral Integration & Smoke Tests</b><br/>Auth, DNS, Reverse Proxy & Observability runtime verification"]
    MAIN(["🚀 Merge to main & Doco-CD Reconcile"])

    L1 --> L2 --> L3 --> L4 --> MAIN
```

### 1. Static & Supply-Chain Scanning *(Base)*
`yamllint`, `compose-lint`, Gitleaks, and Trivy verify YAML syntax, generic CIS Docker container hardening, secret leaks, and image CVEs in seconds.

### 2. Policy-as-Code (`Conftest` / `Rego`) *(Architectural Guardrails)*

> **New to Policy-as-Code? Here is how the three pieces fit together:**
> * **Open Policy Agent (OPA):** The core decision engine ("the brain") that evaluates rules against structured data.
> * **Rego:** The declarative query language used to write those rules (similar to how SQL queries a database, Rego queries JSON/YAML structures).
> * **Conftest:** The CLI wrapper built on OPA that parses configuration files (`docker-compose.yml`, Terraform, Kubernetes) and runs our `.rego` rules against them in CI.

Think of **Conftest** as an automated security bouncer for your configuration files. While generic linters check for basic Docker typos, Conftest reads your `docker-compose.yml` like a checklist and blocks any pull request that violates our specific architectural rules (ADRs)—before a single container ever boots.

#### How It Works Under the Hood
1. **YAML-to-JSON Translation:** Conftest parses each `docker-compose.yml` under `apps/` into a structured JSON object and injects it into the OPA engine as a global `input` variable.
2. **Rule Evaluation (`deny` sets):** Conftest loads all `.rego` policies in `policy/` (under `package main`) and evaluates every `deny` rule against `input`.
   * **Rego Mental Model:** Unlike normal code where you write what *should* happen, in Conftest you write **`deny` rules describing what is forbidden**. Every line inside `{ ... }` acts as a logical `AND`—if all lines match a bad configuration, an error message is added to the `deny` set. If the `deny` set stays empty, the check passes!
3. **CI Gatekeeping:** If the `deny` set contains even a single message, Conftest prints the violation and exits with a non-zero error code, immediately blocking the pull request.
4. **Policy Unit Testing (`conftest verify`):** Because policies are code, `policy/` also contains `*_test.rego` files. In CI, `conftest verify` runs before `conftest test`—using fake, mocked Compose snippets (`with input as {...}`) to prove our Rego rules catch bad configs without blocking valid ones.

#### The Conftest + Rego Execution Pipeline

```mermaid
flowchart TD
    subgraph W1 ["Workflow 1: Policy Validation ($ conftest test apps/**/docker-compose.yml)"]
        direction TB
        YAML["apps/**/docker-compose.yml"] --> CLI1["Conftest CLI"]
        CLI1 -- "Parses YAML to JSON" --> INPUT["JSON input Object"]
        REGO["policy/*.rego<br/>(deny rules)"] --> OPA1["OPA Rego Engine"]
        INPUT --> OPA1
        OPA1 -- "deny set empty" --> PASS1(["✅ PASS (Exit 0)<br/>1 passed, 0 failed"])
        OPA1 -- "deny set populated" --> FAIL1(["❌ FAIL (Exit 1)<br/>Prints error strings"])
    end

    subgraph W2 ["Workflow 2: Policy Unit Testing ($ conftest verify -p policy/)"]
        direction TB
        TEST["policy/*_test.rego<br/>(test_* rules + mocked input)"] --> CLI2["Conftest CLI"]
        REGO2["policy/*.rego"] --> OPA2["OPA Rego Engine"]
        CLI2 -- "Evaluates test_* rules" --> OPA2
        OPA2 -- "All test_* true" --> PASS2(["✅ PASS (Exit 0)"])
        OPA2 -- "Any test_* false" --> FAIL2(["❌ FAIL (Exit 1)"])
    end

    W2 --> W1
```

#### Concrete Example: How a Rule Reads Your Compose File
Suppose a developer accidentally exposes `authelia` directly to the host in `docker-compose.yml`:

```yaml
# apps/tnas/docker-compose.yml (Becomes `input` inside Rego)
services:
  authelia:
    image: authelia/authelia:latest
    ports:
      - "9091:9091" # ❌ Violation: Only gateway services may map host ports!
```

Our Rego rule in `policy/` inspects `input.services` and catches it:

```rego
package main
import rego.v1

# Allowlist of gateway services permitted to bind host ports
allowed_port_services := {"wg-easy", "blocky", "traefik"}

deny contains msg if {
    # 1. Loop through every service in `input.services`
    some name, service in input.services

    # 2. Check if the service maps at least 1 host port
    count(service.ports) > 0

    # 3. Check if the service name is NOT in our allowlist
    not name in allowed_port_services

    # 4. All 3 lines above were true -> trigger failure with this message
    msg := sprintf("Service '%s' exposes host ports, violating the zero-trust port matrix", [name])
}
```

When Conftest runs, it outputs:
`FAIL - apps/tnas/docker-compose.yml - main - Service 'authelia' exposes host ports, violating the zero-trust port matrix`

#### Enforced Architectural Guardrails
Evaluates all Compose files under `apps/` against custom architectural policies in `policy/` that generic linters cannot express:
* **Zero-Trust Port Matrix:** Only `wg-easy`, `blocky`, and `traefik` may map host ports (`ports:`). All other services must communicate strictly over internal Docker networks.
* **Micro-Segmentation:** `redis` must only attach to `authelia-internal` so session data is never exposed to the general proxy network.
* **Socket Proxy Isolation:** Only `socket-proxy` may mount `/var/run/docker.sock`, preventing compromised containers from gaining root-equivalent control over the Docker daemon.
* **NAS Storage Compliance:** Host bind mounts must target `/Volume1/` or relative paths, and `read_only: true` services must mount `tmpfs` for `/tmp` so apps don't crash on startup.

---

### 3. Compose Config Dry-Run *(Compilation Check)*
Before starting any containers, CI discovers every `docker-compose*.yml` and `compose*.yml` file across `apps/` and runs `docker compose config --quiet` using `.env.ci`. This acts like a compiler check—catching broken YAML anchors, invalid syntax, or missing environment variables across the entire repository without needing real SOPS decryption keys.

---

### 4. Ephemeral Smoke & Integration Tests *(Runtime Proof)*
Think of this stage as a full **"dress rehearsal"** of your homelab on a brand-new, disposable cloud server before any change touches your real TerraMaster NAS.

Breaking the three words down makes the concept clear:
* **Ephemeral (Temporary / Disposable):** The test runs inside a fresh, throwaway virtual machine (`ubuntu-latest` on GitHub Actions) created just for your pull request and completely wiped out a few minutes later. Nothing touches your real TerraMaster NAS.
* **Smoke Tests ("Does it catch fire on startup?"):** Quick, basic checks to prove the containers actually start without crashing—such as verifying `docker compose up -d` succeeds and hitting internal health endpoints.
* **Integration Tests ("Do the pieces work together?"):** Checks that verify multiple containers can communicate across your Docker networks as designed—such as confirming Authelia connects to Redis over `authelia-internal`, or Traefik connects to `socket-proxy`.

#### How the Runner Builds a "Fake NAS" Environment
Because a blank Ubuntu VM in GitHub Actions does not have your NAS hard drives, LAN IP address, or SOPS private `age` key, the workflow (`.github/workflows/compose-smoke-tests.yaml`) prepares a safe mock environment first:

1. **Stubbing `/Volume1/` Directories & Permissions:** Creates empty `/Volume1/DockerAppsData/...` folders and copies version-controlled config files into them. Sets strict rootless ownership (`chown 65534:65534` and `chmod 600` on Traefik's `acme.json`) and writable telemetry folders (`chmod 777` for Grafana/Prometheus) so non-root containers don't crash with `permission denied`.
2. **Replacing Encrypted SOPS Secrets with Dummy Values:** GitHub Actions does not have your private decryption key. The runner swaps encrypted `ENC[...]` strings in `*.enc.env` and `users_database.enc.yml` with dummy 36-character test strings and a dummy admin user so services pass startup validation without exposing real secrets.
3. **Simulating NAS Networking (`192.168.1.110` & Port `53`):**
   * Disables Ubuntu's built-in `systemd-resolved` stub listener on port `53` so **Blocky** can bind port `53`.
   * Adds `192.168.1.110/32` as a temporary loopback IP alias on `lo` so services with explicit NAS LAN IP bindings (**Traefik** on `:8080` / `:8443`) start cleanly.
   * Pre-creates shared external networks (`proxy`, `monitoring-net`) to avoid circular dependencies between Authelia and Traefik.

#### Staged Boot Order & Live Runtime Verification

```mermaid
flowchart TD
    PREP["1. Build Fake NAS Stage<br/>(/Volume1 stubs, dummy SOPS secrets, 192.168.1.110 loopback, free port 53)"]
    DRY["2. Dry-Run All Compose Files<br/>(docker compose config --quiet)"]

    subgraph S1 ["3. Stage 1: Network Owners"]
        direction LR
        SP["socket-proxy<br/>(creates socket-proxy net)"]
        AUTH["authelia + redis<br/>(creates authelia-internal)"]
        OBS["prometheus + loki + grafana<br/>(creates observability_default)"]
    end

    subgraph S2 ["4. Stage 2: Edge & Dependent Stacks"]
        direction LR
        TRF["traefik<br/>(attaches to all networks)"]
        BLK["blocky<br/>(binds port 53)"]
        MON["monitoring<br/>(event-watcher)"]
    end

    WAIT["5. Wait 15s for startup & healthchecks"]

    subgraph CHECKS ["6. Live Smoke & Integration Checks"]
        direction TB
        C1["✅ Authelia: wget localhost:9091/api/health (verifies Redis link)"]
        C2["✅ Blocky: dig @127.0.0.1 -p 53 example.com (verifies DNS)"]
        C3["✅ Prometheus: wget localhost:9090/-/ready"]
        C4["✅ Grafana: wget localhost:3000/api/health"]
        C5["✅ Traefik: traefik healthcheck --ping --ping.entryPoint=metrics"]
    end

    PREP --> DRY --> S1 --> S2 --> WAIT --> CHECKS
```

If any check fails, the workflow automatically dumps the last 50 lines of container logs from every stack into the GitHub Actions console for fast debugging before destroying the runner.

---

### Running Policy Checks Locally
You can validate Compose changes and run policy unit tests locally using Docker before pushing:

```bash
# 1. Verify the Rego policy unit tests themselves pass
docker run --rm -v "$(pwd):/project" openpolicyagent/conftest verify -p /project/policy/

# 2. Test your Docker Compose file against the policies
docker run --rm -v "$(pwd):/project" openpolicyagent/conftest test /project/apps/tnas/docker-compose.yml -p /project/policy/
```

---

### Quick Glossary

| Term / Tool | What It Means in This Repo |
| :--- | :--- |
| **ADR** | *Architectural Decision Record* — documented rules explaining why our infrastructure is designed a certain way (e.g., zero-trust port rules). |
| **Conftest** | The CLI tool that converts YAML/JSON files into `input` and runs Rego policies against them. |
| **OPA** | *Open Policy Agent* — the underlying decision engine that evaluates Rego rules. |
| **Rego** | The declarative policy language used inside `policy/*.rego` to write `deny` rules and `test_*` unit tests. |
| **`input`** | The global variable holding the parsed JSON version of your `docker-compose.yml` during policy evaluation. |
| **`deny`** | A special Rego rule set; if any `deny` rule triggers, Conftest fails the check and blocks the PR. |
| **Ephemeral Runner** | A temporary, disposable cloud VM created by GitHub Actions for a single CI run and destroyed immediately afterward. |
