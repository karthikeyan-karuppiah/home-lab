# ADR-0009: Split-Horizon DNS with Public Wildcard TLS (`karthikeyan-home-lab.com`)

- **Status:** Accepted
- **Date:** 2026-12-16
- **Deciders:** Karthikeyan Karuppiah
- **Related Components:** Blocky DNS, Nginx Proxy Manager (future Traefik), Authelia, ntfy, WireGuard (`wg-easy`)

---

## 1. Context & Problem Statement

Previously, internal homelab services were exposed over TLS using a private pseudo-TLD (`*.home.lab:8443`) backed by self-signed certificates. While functional on desktop browsers after manual trust overrides, this architecture caused critical usability and security failures—especially across a household of iOS devices:

1. **In-App WebView & OAuth/2FA Redirect Failures:** Native iOS apps (such as `ntfy`) rely on `ASWebAuthenticationSession` and `WKWebView` when redirected to Authelia for Two-Factor Authentication (2FA). Unlike mobile Safari, iOS WebViews enforce strict TLS validation and silently drop connections or cross-subdomain redirects (`ntfy.home.lab` → `auth.home.lab`) when presented with self-signed certificates.
2. **Apple TLS Leaf Certificate Constraints:** Modern iOS versions enforce strict Subject Alternative Name (SAN) matching, basic constraints, and short certificate lifespans (≤ 398 days), creating ongoing manual PKI maintenance overhead for self-signed setups.
3. **Lack of Public CA Support for Private TLDs:** Public Certificate Authorities (Let's Encrypt) will never issue certificates for non-routable internal suffixes like `.home.lab` or `.local`.
4. **Multi-Device Household Onboarding (iOS Family Ecosystem):** The homelab serves multiple family members on iPhones and iPads (alongside Android devices). Requiring non-technical family members to manually install custom root CA profiles, enable Full Trust toggles in iOS Settings, and re-verify trust across OS updates is fragile and creates unsustainable support overhead.

At the same time, migrating to a public domain introduces a potential privacy risk: publishing DNS records pointing to a residential IP exposes the home network perimeter to automated scanners, and committing DDNS domains into a public GitOps repository can leak residential IP addresses.

---

## 2. Decision

We will migrate all internal service endpoints from `*.home.lab:8443` to **`*.karthikeyan-home-lab.com:8443`** using a **Split-Horizon DNS + Let's Encrypt DNS-01 Wildcard Certificate** architecture, while keeping the WireGuard VPN perimeter isolated on a separate DDNS domain (`*.duckdns.org`):

1. **Dedicated Public Domain (`karthikeyan-home-lab.com`) with Empty Public DNS:**
   - Register `karthikeyan-home-lab.com` on Cloudflare Registrar.
   - Maintain **zero public `A` / `AAAA` records** for `karthikeyan-home-lab.com` so external DNS queries return `NXDOMAIN` and never disclose the residential IP address.
   - Keep `*.duckdns.org` strictly isolated (and excluded from public Git history) for WireGuard (`51820/udp`) remote ingress.
2. **Automated Wildcard TLS via DNS-01 Challenge:**
   - Issue a publicly trusted Let's Encrypt wildcard certificate (`*.karthikeyan-home-lab.com`, `karthikeyan-home-lab.com`) using the **Cloudflare DNS-01 challenge** via a scoped `Zone:DNS:Edit` API token (encrypted at rest via SOPS + age).
   - Because DNS-01 validates domain ownership over outbound API calls, zero HTTP/HTTPS ports (`80`/`443`/`8443`) need to be opened on the home router.
3. **Local Split-Horizon Resolution via Blocky DNS:**
   - Configure Blocky (`customDNS.mapping`) to resolve `karthikeyan-home-lab.com` (and all subdomains) directly to the TerraMaster NAS LAN IP (`192.168.1.110`) for both LAN clients (via router DHCP DNS) and authenticated WireGuard peers.

---

## 3. Alternatives Considered

### Option A: Custom Private Root CA Installed on Client Devices
- **Pros:** Free; works with `.home.lab`.
- **Cons:** High operational friction across family iPhones/iPads; iOS still rejects leaf certificates if SAN/lifespan rules drift; WebViews and third-party apps frequently ignore user-installed profiles during OIDC/Authelia 2FA redirects.
- **Verdict:** Rejected due to poor mobile reliability and family onboarding friction.

### Option B: Public DNS `A` Record Pointing to Residential IP (`karthikeyan-home-lab.com` → WAN IP)
- **Pros:** Simple DNS resolution without split-horizon overrides.
- **Cons:** Exposes home residential IP and ISP details directly in public DNS and GitHub lookups; causes hairpin NAT issues on consumer routers when accessing services from inside the LAN.
- **Verdict:** Rejected to preserve zero-trust perimeter privacy and avoid NAT hairpinning.

### Option C: Free DuckDNS Subdomain for Internal HTTPS (`*.tnas-lab.duckdns.org`)
- **Pros:** Zero cost ($0/year).
- **Cons:** Slower DNS-01 propagation timeouts during automated renewals; relies on third-party dynamic DNS availability; less clean for long-term declarative Traefik automation.
- **Verdict:** Rejected in favor of a dedicated domain on Cloudflare Registrar with wholesale flat-rate renewal and fast API-driven DNS-01 validation.

---

## 4. Consequences

### Positive
- **Zero-Touch Family Onboarding (iOS & Android):** All family iPhones, iPads, Macs, and Android devices natively trust Let's Encrypt certificates out of the box—requiring zero profile installations or device-level trust toggles.
- **Seamless 2FA & In-App WebViews:** Authelia SSO redirects (`WKWebView` / `ASWebAuthenticationSession`) work cleanly across native apps like `ntfy` and Navidrome clients.
- **Zero Public Attack Surface:** Only WireGuard (`51820/udp`) remains exposed at the router perimeter; public DNS lookups for `*.karthikeyan-home-lab.com` reveal no IP address.
- **Subdomain Privacy in CT Logs:** Using a wildcard certificate (`*.karthikeyan-home-lab.com`) prevents individual internal service names (`ntfy`, `auth`, `grafana`, `prometheus`) from being enumerated in public Certificate Transparency logs.
- **Traefik-Ready:** The Cloudflare DNS-01 setup directly supports the planned migration from Nginx Proxy Manager to declarative Traefik routing.

### Negative / Trade-offs
- **Recurring Domain Cost:** Introduces a minor recurring infrastructure cost (~$11.17/year wholesale via Cloudflare Registrar).
- **iCloud+ Private Relay Bypass:** Apple devices with iCloud+ Private Relay ("Limit IP Address Tracking") enabled on the home Wi-Fi network will bypass local DHCP DNS (Blocky) and query Apple's oblivious DNS relays, resulting in `NXDOMAIN` for internal hosts. Family iOS devices must disable **Limit IP Address Tracking** specifically for the home Wi-Fi SSID (or connect via WireGuard).
- **WebAuthn / Passkey Re-registration:** Because WebAuthn credentials are cryptographically bound to the Relying Party domain, existing `home.lab` passkeys in Authelia must be re-enrolled under `karthikeyan-home-lab.com`.
- **DNS Dependency:** Local and VPN clients must use Blocky (`192.168.1.110`) as their DNS resolver; falling back to public DNS (`1.1.1.1` / `8.8.8.8`) will fail to resolve internal hosts.

---

## 5. Verification Criteria

- Public DNS resolution (`dig @1.1.1.1 karthikeyan-home-lab.com`) returns `NXDOMAIN`.
- Internal & VPN DNS resolution (`dig @192.168.1.110 karthikeyan-home-lab.com`) returns `192.168.1.110`.
- Wildcard TLS certificate covers `*.karthikeyan-home-lab.com` and `karthikeyan-home-lab.com` with valid Let's Encrypt chain.
- Family iOS devices (with Limit IP Address Tracking disabled on home Wi-Fi) and Android devices complete `ntfy` + Authelia 2FA WebView login flows with zero TLS warnings.
