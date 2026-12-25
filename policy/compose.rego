# ==============================================================================
# Docker Compose Supply-Chain & Runtime Hardening Policy
# ==============================================================================
package main

import rego.v1

# ------------------------------------------------------------------------------
# 1. Supply-Chain Security: Immutable SHA-256 Image Digest Pinning
# ------------------------------------------------------------------------------
has_valid_digest(image) if {
regex.match(`@sha256:[a-f0-9]{64}$`, image)
}

deny contains msg if {
some name, service in input.services
service.image
not has_valid_digest(service.image)
msg := sprintf("Service '%s' uses unpinned image '%s'; pin an immutable @sha256 digest", [name, service.image])
}

# ------------------------------------------------------------------------------
# 2. Container Hardening: Forbid Privileged Mode
# ------------------------------------------------------------------------------
deny contains msg if {
some name, service in input.services
service.privileged == true
msg := sprintf("Service '%s' sets 'privileged: true', violating container least-privilege", [name])
}
