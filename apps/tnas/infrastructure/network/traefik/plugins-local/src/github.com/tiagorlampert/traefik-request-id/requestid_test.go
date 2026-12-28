package traefik_request_id

import (
	"context"
	"net/http"
	"net/http/httptest"
	"regexp"
	"testing"
)

var uuidV4Regex = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`)

func TestRequestID_GeneratesUUIDWhenMissing(t *testing.T) {
	cfg := CreateConfig()

	var capturedUpstreamID string
	next := http.HandlerFunc(func(rw http.ResponseWriter, req *http.Request) {
		capturedUpstreamID = req.Header.Get("X-Request-ID")
		rw.WriteHeader(http.StatusOK)
	})

	handler, err := New(context.Background(), next, cfg, "request-id-test")
	if err != nil {
		t.Fatalf("unexpected error creating middleware: %v", err)
	}

	req := httptest.NewRequest(http.MethodGet, "https://karthikeyan-home-lab.com", nil)
	rec := httptest.NewRecorder()

	handler.ServeHTTP(rec, req)

	// 1. Verify upstream request received a valid UUIDv4
	if !uuidV4Regex.MatchString(capturedUpstreamID) {
		t.Errorf("expected valid UUIDv4 on upstream request, got %q", capturedUpstreamID)
	}

	// 2. Verify client response received the exact same UUIDv4
	respID := rec.Header().Get("X-Request-ID")
	if respID != capturedUpstreamID {
		t.Errorf("expected response X-Request-ID %q to match upstream %q", respID, capturedUpstreamID)
	}
}

func TestRequestID_PreservesExistingWhenOverrideFalse(t *testing.T) {
	cfg := CreateConfig()
	cfg.Override = false

	const existingID = "upstream-trace-12345"
	var capturedUpstreamID string
	next := http.HandlerFunc(func(rw http.ResponseWriter, req *http.Request) {
		capturedUpstreamID = req.Header.Get("X-Request-ID")
		rw.WriteHeader(http.StatusOK)
	})

	handler, err := New(context.Background(), next, cfg, "request-id-test")
	if err != nil {
		t.Fatalf("unexpected error creating middleware: %v", err)
	}

	req := httptest.NewRequest(http.MethodGet, "https://karthikeyan-home-lab.com", nil)
	req.Header.Set("X-Request-ID", existingID)
	rec := httptest.NewRecorder()

	handler.ServeHTTP(rec, req)

	if capturedUpstreamID != existingID {
		t.Errorf("expected upstream ID %q to be preserved, got %q", existingID, capturedUpstreamID)
	}
	if rec.Header().Get("X-Request-ID") != existingID {
		t.Errorf("expected response ID %q to be preserved, got %q", existingID, rec.Header().Get("X-Request-ID"))
	}
}

func TestRequestID_ReplacesExistingWhenOverrideTrue(t *testing.T) {
	cfg := CreateConfig()
	cfg.Override = true

	const untrustedID = "spoofed-client-id"
	var capturedUpstreamID string
	next := http.HandlerFunc(func(rw http.ResponseWriter, req *http.Request) {
		capturedUpstreamID = req.Header.Get("X-Request-ID")
		rw.WriteHeader(http.StatusOK)
	})

	handler, err := New(context.Background(), next, cfg, "request-id-test")
	if err != nil {
		t.Fatalf("unexpected error creating middleware: %v", err)
	}

	req := httptest.NewRequest(http.MethodGet, "https://karthikeyan-home-lab.com", nil)
	req.Header.Set("X-Request-ID", untrustedID)
	rec := httptest.NewRecorder()

	handler.ServeHTTP(rec, req)

	if capturedUpstreamID == untrustedID || !uuidV4Regex.MatchString(capturedUpstreamID) {
		t.Errorf("expected spoofed ID %q to be replaced with UUIDv4, got %q", untrustedID, capturedUpstreamID)
	}
}

func TestRequestID_OmitsResponseHeaderWhenAddToResponseFalse(t *testing.T) {
	cfg := CreateConfig()
	cfg.AddToResponse = false

	var capturedUpstreamID string
	next := http.HandlerFunc(func(rw http.ResponseWriter, req *http.Request) {
		capturedUpstreamID = req.Header.Get("X-Request-ID")
		rw.WriteHeader(http.StatusOK)
	})

	handler, err := New(context.Background(), next, cfg, "request-id-test")
	if err != nil {
		t.Fatalf("unexpected error creating middleware: %v", err)
	}

	req := httptest.NewRequest(http.MethodGet, "https://karthikeyan-home-lab.com", nil)
	rec := httptest.NewRecorder()

	handler.ServeHTTP(rec, req)

	if capturedUpstreamID == "" {
		t.Error("expected upstream request to still receive X-Request-ID")
	}
	if respID := rec.Header().Get("X-Request-ID"); respID != "" {
		t.Errorf("expected no X-Request-ID in response when addToResponse=false, got %q", respID)
	}
}
