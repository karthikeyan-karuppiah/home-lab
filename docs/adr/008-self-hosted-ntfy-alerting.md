# ADR-008: Adopt Self-Hosted `ntfy` and `grafana-ntfy` for Zero-Trust Mobile Alerting

* **Status:** Accepted
* **Date:** 2026-12-15
* **Deciders:** karthikeyan-karuppiah
* **Related ADRs:** ADR-004 (Planned Migration: NPM $\rightarrow$ Traefik v3)

## Context

The observability stack (**Prometheus**, **Loki**, and **Grafana**) requires real-time mobile push notifications when infrastructure thresholds or SLO burn rates breach. Delivering alerts from a zero-trust home lab behind a WireGuard-only perimeter introduces strict privacy, reliability, and supply-chain constraints:

1. **Credential & Identity Exposure:** Traditional SMTP alerting requires storing personal email addresses or third-party relay API keys on the NAS and exposes infrastructure metadata to external mail providers.
2. **DMARC & Deliverability Friction:** Relaying `@gmail.com` sender addresses through third-party SMTP providers (such as Brevo) triggers strict DMARC spam filtering or rejections unless a custom domain is configured.
3. **Payload Formatting Mismatch:** Grafana's Alertmanager webhook emits nested JSON payloads that render as unreadable raw text if posted directly to a generic HTTP push endpoint without middleware translation.
4. **Hardening & Secret Compliance:** All new containers must satisfy `compose-lint` (`read_only: true`, `cap_drop: [ALL]`, `no-new-privileges: true`) and SOPS file-mounted secrets (`CL-0020`) without exposing credentials in `docker inspect`.

## Options Considered

1. **External SMTP Relays (Brevo / Gmail Direct SMTP)**
   * *Pros:* Native Grafana Email contact point support with zero additional containers.
   * *Cons:* Requires storing personal or burner email credentials on the host, introduces external SaaS dependencies for local NAS alerts, and suffers from DMARC spam classification on `@gmail.com` addresses.

2. **Public Cloud Push Brokers (`ntfy.sh` Public Server / Telegram / Discord)**
   * *Pros:* Zero server maintenance and instant mobile push delivery via Google FCM / Apple APNs.
   * *Cons:* Relies on third-party cloud availability and exposes alert content/metadata to external servers (or anyone who guesses a public topic name).

3. **Self-Hosted `binwiederhier/ntfy` + `academo/grafana-ntfy` Bridge**
   * *Pros:* 100% self-contained behind the WireGuard tunnel with SQLite offline caching, topic-level access control lists (`deny-all`), and clean Alertmanager JSON-to-push formatting.
   * *Cons:* Requires managing two additional lightweight containers, trusting the internal `*.home.lab` Root CA on mobile devices, and keeping a persistent WebSocket listener active on Android.

## Decision

We will deploy **`binwiederhier/ntfy`** paired with **`academo/grafana-ntfy`** under `apps/tnas/infrastructure/telemetry/ntfy/` to handle all Grafana mobile alert notifications.

* **Zero-Trust Perimeter & Ingress:** Expose `ntfy` exclusively over the WireGuard tunnel (`https://home.lab`) via Blocky DNS and Nginx Proxy Manager with WebSocket support enabled.
* **Authelia ForwardAuth Exception:** Bypass Authelia ForwardAuth on the `ntfy.home.lab` proxy host because native mobile `ntfy` clients authenticate via HTTP Basic/Bearer headers and cannot complete interactive web SSO redirects. Compensate with `NTFY_AUTH_DEFAULT_ACCESS=deny-all` and strict per-user topic ACLs.
* **Least-Privilege Service Account (`grafana-bot`):** Create a dedicated non-admin `grafana-bot` user restricted strictly to `write-only` access on the `grafana-alerts` topic, authenticated via a SOPS-encrypted password mounted read-only at `/run/secrets/ntfy_password` (`CL-0020`).
* **Network Micro-Segmentation:** Isolate `grafana-ntfy` $\rightarrow$ `ntfy` traffic on a dedicated `ntfy-internal` bridge network while attaching `grafana-ntfy` to `proxy` for internal Grafana webhook delivery.

## Consequences

### Positive
* **Zero External SaaS Dependency:** Alert payloads, credentials, and push streams remain entirely inside the WireGuard VPN boundary and function even if outbound internet relays are degraded.
* **Offline Resilience:** Alerts generated while mobile devices are disconnected from WireGuard are queued in `/Volume1/DockerAppsData/ntfy/cache/cache.db` (backed up via Restic) and delivered immediately upon tunnel reconnection.
* **Strict Secret & Privilege Hygiene:** `grafana-bot` cannot read alerts or administer users, and its password is injected into process memory from RAM rather than Compose environment variables.

### Negative / Trade-Offs
* **Client Certificate Trust Requirement:** Because `*.home.lab` uses an internal CA, mobile devices must install and trust the local Root CA certificate for the native `ntfy` app to establish WebSocket streams.
* **Android Background Delivery:** Using a self-hosted server bypasses Google Firebase Cloud Messaging (FCM), requiring the Android `ntfy` client to enable "Instant delivery" (persistent WebSocket) with battery optimization disabled.

## References

* [ntfy Self-Hosting & Access Control Documentation](https://ntfy.sh): Configuration reference for `deny-all` authentication and topic-level ACLs.
* [academo/grafana-ntfy](https://github.com): Webhook middleware translating Grafana Alertmanager JSON payloads into formatted `ntfy` notifications.
