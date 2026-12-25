# ==============================================================================
# Unit Tests for Supply-Chain & Runtime Hardening Policy (`conftest verify`)
# ==============================================================================
# Purpose:
#   Verifies the two rules in `policy/compose.rego` using OPA's built-in test
#   runner (`conftest verify -p policy/`).
#
# How `with input as ...` works in Rego tests:
#   OPA evaluates ALL `deny` rules in `package main` (from both `homelab.rego`
#   and `compose.rego`) against the mock YAML/JSON structure passed via `with input`.
#   Using `valid_image` in our mock services ensures the digest-pinning rule
#   stays satisfied while we isolate and test each condition independently.
# ==============================================================================

package main

import rego.v1

# Reusable valid SHA-256 pinned image fixture so mock services in the privilege
# tests do not accidentally fail the image-digest rule.
valid_image := "ghcr.io/0xerr0r/blocky:v0.39.0@sha256:2cf3aef8dded3d5d834685641ed87858abdca5057d54e138a397a67897bfbdd2"

# ------------------------------------------------------------------------------
# Test Suite 1: Immutable SHA-256 Image Digest Pinning
# ------------------------------------------------------------------------------

# PASS case: Image includes both a semantic version tag and a 64-char SHA-256 digest.
test_allow_sha256_pinned_image if {
	count(deny) == 0 with input as {"services": {
		"authelia": {"image": valid_image},
	}}
}

# FAIL case: Image specifies a version tag (`:4.39`) without an immutable `@sha256:` digest.
test_deny_unpinned_tag_only_image if {
	msgs := deny with input as {"services": {
		"authelia": {"image": "authelia/authelia:4.39"},
	}}
	count(msgs) == 1
}

# ------------------------------------------------------------------------------
# Test Suite 2: Privileged Container Hardening
# ------------------------------------------------------------------------------

# PASS case: Service uses a pinned image and explicitly sets `privileged: false`.
test_allow_non_privileged_service if {
	count(deny) == 0 with input as {"services": {
		"authelia": {"image": valid_image, "privileged": false},
	}}
}

# FAIL case: Service sets `privileged: true`, which must trigger exactly 1 violation.
test_deny_privileged_service if {
	msgs := deny with input as {"services": {
		"wireguard": {"image": valid_image, "privileged": true},
	}}
	count(msgs) == 1
}
