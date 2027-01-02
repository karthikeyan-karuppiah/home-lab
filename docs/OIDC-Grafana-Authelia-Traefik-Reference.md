# OIDC Single Sign-On Reference
## Grafana ↔ Authelia ↔ Traefik (Home-Lab Architecture)

**Document purpose**
A self-contained reference explaining *what* OpenID Connect (OIDC) is doing, *why* each step exists, and *how* the pieces interact in a Docker + Traefik v3 + Authelia + Grafana OSS deployment.

**Environment assumptions** (matching the lab):
- Public domain: `*.karthikeyan-home-lab.com:8443`
- Authelia: `https://auht.karthikeyan-home-lab.com:8443`
- Grafana: `https://grafana.karthikeyan-home-lab.com:8443`
- Traefik terminates TLS and routes both services on the shared `proxy` network.
- Grafana is configured with pure Generic OAuth (OIDC) — **not** the Auth Proxy header method.
- Authelia is the OpenID Connect 1.0 Provider (IdP). Grafana is the Relying Party (RP / Client).

---

## 1. Core OIDC Concepts (What / Why)

| Concept | What it is | Why it exists |
|---------|------------|---------------|
| **OpenID Connect (OIDC)** | An identity layer built on top of OAuth 2.0 | Lets an application obtain a verified identity (“who is this user?”) in addition to an access token. |
| **Authorization Code Flow + PKCE** | The only flow recommended for confidential web clients | Prevents interception of the authorization code and keeps the client secret off the browser. |
| **Authorization Code** | Short-lived, single-use opaque string | Acts as a temporary “ticket” that can be exchanged for real tokens only by the legitimate client. |
| **PKCE (Proof Key for Code Exchange)** | `code_verifier` (random) → SHA-256 → `code_challenge` | Binds the authorization request to the later token request so a stolen code is useless. |
| **ID Token** | JWT signed by Authelia containing claims about the user | Provides the Relying Party with a cryptographically verifiable identity statement. |
| **Access Token** | Opaque (or JWT) token | Used by Grafana to call the UserInfo endpoint and prove it is allowed to read the profile. |
| **UserInfo Endpoint** | `/api/oidc/userinfo` | Returns the full user profile (preferred_username, email, name, groups …) that may not all fit in the ID Token. |
| **Scopes** | `openid profile email groups` | Tell the IdP which claims the client is allowed to request. |
| **Claims** | Individual pieces of identity data | Mapped by Grafana’s JMESPath rules into Grafana roles (Admin / Editor / Viewer). |
| **Front-channel** | Browser redirects | Carries the user and the session cookie. |
| **Back-channel** | Server-to-server HTTPS calls | Never exposes the client secret or tokens to the browser. |

---

## 2. High-Level Sequence (10 Steps)

```mermaid
sequenceDiagram
    autonumber
    actor User as User (Browser)
    participant G as Grafana
    participant T as Traefik
    participant A as Authelia

    Note over User,A: FRONT-CHANNEL (Browser)

    User->>G: 1. Click “Sign in with Authelia”
    G->>G: 2. Generate code_verifier + S256 challenge<br/>Build authorization request
    G->>User: 302 Redirect → Authelia /api/oidc/authorization<br/>?client_id=grafana&code_challenge=…&redirect_uri=…
    User->>T: 3. HTTPS request to auht.…/api/oidc/authorization
    T->>A: Forward (secure-headers only)
    A->>A: Check authelia_session cookie<br/>(parent domain .karthikeyan-home-lab.com)
    alt No valid session
        A->>User: Login page (1FA + 2FA)
        User->>A: Credentials + TOTP/Passkey
    end
    A->>A: 4. Issue single-use authorization code
    A->>User: 302 Redirect → grafana.…/login/generic_oauth?code=XYZ&state=…
    User->>G: 5. Deliver authorization code to callback

    Note over User,A: BACK-CHANNEL (Container → Container)

    G->>T: 6. POST /api/oidc/token<br/>(Basic Auth: client_id:client_secret)<br/>+ code + code_verifier
    T->>A: Forward
    A->>A: 7. Validate code, secret, PKCE, redirect_uri
    A->>G: Return id_token + access_token (+ refresh_token)
    G->>T: 8. GET /api/oidc/userinfo<br/>Authorization: Bearer <access_token>
    T->>A: Forward
    A->>G: 9. JSON profile (preferred_username, email, name, groups)

    Note over User,A: COMPLETION

    G->>G: 10. Match / JIT-provision user<br/>Map groups → Grafana role<br/>Set grafana_session cookie
    G->>User: Dashboard loaded
```

---

## 3. Detailed Walk-through

### Part 1 – Front-channel (Steps 1-5) – Happens inside the Browser

1. **User clicks “Sign in with Authelia”**
   Grafana’s login page has a button that starts the Generic OAuth flow.
   Traefik is configured with only the `secure-headers@file` middleware (no ForwardAuth) so the request reaches Grafana unimpeded.

2. **Grafana prepares the authorization request**
   - Generates a high-entropy `code_verifier`.
   - Computes `code_challenge = BASE64URL(SHA256(code_verifier))`.
   - Redirects the browser to Authelia’s authorization endpoint with:
     ```
     client_id, redirect_uri, response_type=code,
     scope=openid profile email groups,
     code_challenge, code_challenge_method=S256,
     state (CSRF protection)
     ```

3. **Browser arrives at Authelia**
   URL: `https://auht.karthikeyan-home-lab.com:8443/api/oidc/authorization?...`
   Authelia looks for a valid `authelia_session` cookie scoped to the parent domain `.karthikeyan-home-lab.com`.
   - Cookie present & valid → silent authentication.
   - Cookie missing/expired → full login (password + 2FA).

4. **Authelia issues the authorization code**
   After successful authentication (and consent if required) Authelia creates a short-lived, single-use authorization code and redirects the browser back to the exact registered `redirect_uri`:
   ```
   https://grafana.karthikeyan-home-lab.com:8443/login/generic_oauth?code=XYZ&state=…
   ```

5. **Browser delivers the code to Grafana**
   Grafana’s callback handler receives the code. The browser never sees the client secret or the final tokens.

### Part 2 – Back-channel (Steps 6-9) – Server-to-Server

6. **Grafana exchanges the code for tokens**
   Grafana makes a direct HTTPS POST to
   `https://auht.karthikeyan-home-lab.com:8443/api/oidc/token`
   using HTTP Basic Authentication (`client_id:client_secret`) and the body parameters:
   ```
   grant_type=authorization_code
   code=XYZ
   redirect_uri=… (must match exactly)
   code_verifier=… (the original random string)
   ```
   This call travels Grafana → Traefik (on the `proxy` network) → Authelia.

7. **Authelia validates everything**
   - Client authentication (Basic Auth).
   - Authorization code is valid, unused, and not expired.
   - PKCE: `SHA256(code_verifier)` matches the earlier `code_challenge`.
   - `redirect_uri` matches the registered value.
   On success Authelia returns a JSON payload containing:
   - `id_token` (JWT signed with the RSA key from the JWKS)
   - `access_token`
   - (optionally) `refresh_token`

8. **Grafana obtains the user profile**
   Grafana calls
   `https://auht.karthikeyan-home-lab.com:8443/api/oidc/userinfo`
   with header `Authorization: Bearer <access_token>`.

9. **Authelia returns claims**
   A JSON object with at least:
   ```json
   {
     "sub": "…",
     "preferred_username": "…",
     "email": "…",
     "name": "…",
     "groups": ["admins", "editors", …]
   }
   ```

### Part 3 – Completion (Step 10)

10. **Grafana finishes the login**
    - Looks up (or JIT-creates) the local user by `preferred_username` / email.
    - Evaluates the JMESPath role mapping, e.g.:
      ```
      contains(groups[*], 'admins') && 'Admin' ||
      contains(groups[*], 'editors') && 'Editor' ||
      'Viewer'
      ```
    - Sets its own `grafana_session` cookie.
    - Redirects the user to the dashboard.

---

## 4. Why the Architecture Looks the Way It Does

| Design Choice | Reason |
|---------------|--------|
| Public HTTPS URLs for token & userinfo endpoints | OIDC specification and Authelia both require the issuer and all endpoints to be reachable via the same public HTTPS origin that appears in the discovery document. |
| Traefik middleware swap (`secure-headers` instead of `authelia-chain`) | The OIDC callback and the subsequent back-channel calls must **not** be intercepted by ForwardAuth; otherwise the flow breaks. |
| Parent-domain session cookie | Enables true SSO: once you are logged into Authelia on any subdomain, other subdomains can authenticate silently. |
| Confidential client + PKCE + `client_secret_basic` | Industry best practice for a server-side web application. The secret never leaves the Grafana container. |
| Claims policy / ID-token hydration | Grafana historically expects certain claims in the ID Token; Authelia’s claims policy makes them available without forcing a UserInfo round-trip for every claim. |

---

## 5. Security Properties Achieved

- **No password ever entered on the Grafana page** – the user only authenticates to Authelia.
- **Authorization code is useless if stolen** – PKCE binds it to the original client.
- **Client secret never reaches the browser**.
- **Tokens are short-lived**; refresh tokens (if issued) can be revoked.
- **All redirects are exact-match** – open-redirect attacks are prevented.
- **TLS everywhere** (front- and back-channel).
- **2FA is enforced by Authelia’s authorization policy** before any token is issued.

---

## 6. Quick Verification Commands

```bash
# Discovery document
curl -sk https://auht.karthikeyan-home-lab.com:8443/.well-known/openid-configuration | jq .

# JWKS (public keys)
curl -sk https://auht.karthikeyan-home-lab.com:8443/api/oidc/jwks | jq .

# From inside the Grafana container – confirm it can reach Authelia
docker exec -it <grafana> curl -sk https://auht.karthikeyan-home-lab.com:8443/.well-known/openid-configuration | head
```

---

## 7. Glossary (Quick Reference)

- **IdP / OP** – Identity Provider / OpenID Provider → Authelia
- **RP / Client** – Relying Party → Grafana
- **Front-channel** – Browser redirects
- **Back-channel** – Direct server-to-server HTTPS
- **JIT provisioning** – Just-In-Time account creation on first login
- **JMESPath** – Query language Grafana uses to extract roles from the groups claim

---

