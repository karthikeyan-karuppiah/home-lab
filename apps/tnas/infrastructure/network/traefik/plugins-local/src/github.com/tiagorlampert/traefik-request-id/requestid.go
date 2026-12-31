// Package traefik_request_id provides a zero-dependency local Traefik v3 middleware
// that generates or propagates an X-Request-ID correlation header across requests
// and responses.
//
// ============================================================================
// MIDDLEWARE EXECUTION FLOW (Runs on every HTTPS request via `websecure`)
// ============================================================================
//
//   Client / Browser
//         │
//         ▼  1. Incoming HTTPS Request (e.g., GET https://karthikeyan-home-lab.com)
//   ┌──────────────────────────────────────────────────────────────────────┐
//   │  requestIDMiddleware.ServeHTTP(rw, req)                              │
//   │                                                                      │
//   │  Step A: Read incoming `X-Request-ID` header from `req`              │
//   │          ├─ Missing OR `override: true` ──► Generate new UUIDv4      │
//   │          └─ Present AND `override: false` ► Keep existing ID         │
//   │                                                                      │
//   │  Step B: Stamp `X-Request-ID` onto incoming `req` headers            │
//   │          (So Traefik JSON logs, Authelia, & backend apps see it)     │
//   │                                                                      │
//   │  Step C: If `addToResponse: true`, pre-write `X-Request-ID` onto     │
//   │          outgoing `rw` response headers BEFORE calling `next`        │
//   │          (Ensures ID is returned even on 302 Authelia redirects)     │
//   └──────────────────────────────────────────────────────────────────────┘
//         │
//         ▼  2. Pass `req` & `rw` to `m.next.ServeHTTP(rw, req)`
//   [secure-headers@file] ──► [authelia@file ForwardAuth] ──► [Backend App]
//         │
//         ▼  3. Outgoing HTTP Response (includes `X-Request-ID` header)
//   Client / Browser
//
// ============================================================================
package traefik_request_id

import (
	"context"     // Passed by Traefik during plugin lifecycle initialization
	"crypto/rand" // Cryptographically secure random number generator for UUIDv4
	"fmt"         // Formats raw random bytes into standard 8-4-4-4-12 UUID hex string
	"net/http"    // Standard Go HTTP handler, request, and response interfaces
)

// Config defines the YAML settings read from `config/dynamic.yml`.
// Traefik automatically maps the YAML keys under `plugin.request-id` into these fields.
type Config struct {
	// HeaderName is the HTTP header key to read and write (default: "X-Request-ID").
	HeaderName string `json:"headerName,omitempty"`

	// Override forces generating a new UUID even if the client already sent one.
	// When false, existing incoming IDs are preserved for end-to-end tracing.
	Override bool `json:"override,omitempty"`

	// AddToResponse echoes the correlation ID back in the HTTP response headers
	// so browsers, curl, and CI smoke tests can inspect it.
	AddToResponse bool `json:"addToResponse,omitempty"`
}

// CreateConfig is called by Traefik first to establish default configuration values
// before applying any overrides defined in `config/dynamic.yml`.
func CreateConfig() *Config {
	return &Config{
		HeaderName:    "X-Request-ID",
		Override:      false,
		AddToResponse: true,
	}
}

// requestIDMiddleware holds the compiled runtime state for each router/entrypoint
// instance created by Traefik.
type requestIDMiddleware struct {
	next          http.Handler // The next middleware or backend service in Traefik's chain
	name          string       // Internal middleware instance name assigned by Traefik
	headerName    string       // Resolved HTTP header name (guaranteed non-empty)
	override      bool         // Whether to replace existing incoming request IDs
	addToResponse bool         // Whether to attach the request ID to outgoing responses
}

// New is called once by Traefik when loading or reloading dynamic configuration.
// It validates the user's Config and wraps `next` with our requestIDMiddleware.
func New(ctx context.Context, next http.Handler, config *Config, name string) (http.Handler, error) {
	// Fall back to "X-Request-ID" if headerName was omitted or left empty in YAML.
	headerName := config.HeaderName
	if headerName == "" {
		headerName = "X-Request-ID"
	}

	return &requestIDMiddleware{
		next:          next,
		name:          name,
		headerName:    headerName,
		override:      config.Override,
		addToResponse: config.AddToResponse,
	}, nil
}

// ServeHTTP executes on every single HTTP request passing through this middleware.
func (m *requestIDMiddleware) ServeHTTP(rw http.ResponseWriter, req *http.Request) {
	// 1. Check if the incoming request already carries a correlation ID.
	reqID := req.Header.Get(m.headerName)

	// 2. Generate a fresh UUIDv4 if no ID exists OR if override mode is enabled.
	if reqID == "" || m.override {
		reqID = newUUIDv4()
		// Write the ID onto the incoming request so downstream middlewares
		// (Authelia, backend apps, and Traefik's JSON access logger) receive it.
		req.Header.Set(m.headerName, reqID)
	}

	// 3. Pre-write the ID onto the outgoing response headers BEFORE calling `next`.
	//    WHY: In Go's net/http, response headers must be set before any downstream
	//    handler (such as Authelia ForwardAuth returning a 302 redirect) writes a
	//    status code and flushes headers to the client.
	if m.addToResponse {
		rw.Header().Set(m.headerName, reqID)
	}

	// 4. Hand control to the next middleware or target container in the chain.
	m.next.ServeHTTP(rw, req)
}

// newUUIDv4 generates a random RFC 4122 Version 4 UUID using only Go's standard
// library (`crypto/rand`), avoiding external dependencies in a read-only container.
func newUUIDv4() string {
	var b [16]byte

	// Read 16 cryptographically random bytes from the OS kernel.
	if _, err := rand.Read(b[:]); err != nil {
		// Safe fallback if kernel entropy read ever fails (should never happen on Linux).
		return "00000000-0000-4000-8000-000000000000"
	}

	// Set the 4 most significant bits of byte 6 to `0100` (UUID Version 4).
	b[6] = (b[6] & 0x0f) | 0x40

	// Set the 2 most significant bits of byte 8 to `10` (RFC 4122 Variant 1).
	b[8] = (b[8] & 0x3f) | 0x80

	// Format the 16 bytes into the canonical 36-character UUID string: 8-4-4-4-12.
	return fmt.Sprintf("%08x-%04x-%04x-%04x-%012x",
		b[0:4], b[4:6], b[6:8], b[8:10], b[10:16])
}
