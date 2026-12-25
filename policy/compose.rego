# ==============================================================================
# Docker Compose Security & Architecture Policy
# ==============================================================================
# Purpose:
#   Validates `docker-compose.yml` against home-lab/NAS security guardrails
#   before deployment using Conftest (Open Policy Agent).
#
# Enforced Guardrails:
#   1. Zero-Trust Ports: Restricts host port binding strictly to ingress/gateway
#      containers (`wg-easy`, `blocky`, `nginx-proxy-manager`, `nginx`).
#   2. Network Isolation: Keeps `redis` isolated on the `authelia-internal` network.
#   3. Storage Paths: Enforces `/Volume1/` or relative `./` paths for bind mounts
#      in both short and long Docker Compose volume formats (excluding
#      `socket-proxy` and `wg-easy`).
#   4. Supply-Chain Pinning: Requires every service `image:` to pin an immutable
#      SHA-256 digest (`@sha256:<64-hex-chars>`).
#   5. Least-Privilege Runtime: Forbids `privileged: true` across all containers.
# ==============================================================================

package main

import rego.v1

# ------------------------------------------------------------------------------
# 1. Zero-Trust Port Matrix
# ------------------------------------------------------------------------------
allowed_port_services := {"wg-easy", "blocky", "nginx-proxy-manager", "nginx"}

deny contains msg if {
	some name, service in input.services
	count(service.ports) > 0
	not name in allowed_port_services
	msg := sprintf("Service '%s' exposes host ports, violating the zero-trust port matrix", [name])
}

# ------------------------------------------------------------------------------
# 2. Micro-segmentation (Supports both list and map `networks:` syntax)
# ------------------------------------------------------------------------------
attached_networks(service) := {net |
	is_array(service.networks)
	some net in service.networks
}

attached_networks(service) := {net |
	is_object(service.networks)
	some net, _ in service.networks
}

deny contains msg if {
	some name, service in input.services
	name == "redis"
	some net in attached_networks(service)
	net != "authelia-internal"
	msg := sprintf("Redis is attached to '%s'; it must only use 'authelia-internal'", [net])
}

# ------------------------------------------------------------------------------
# 3. NAS Storage Strategy (Short & Long Volume Syntax)
# ------------------------------------------------------------------------------
is_invalid_bind_mount(volume) if {
	is_string(volume)
	startswith(volume, "/")
	not startswith(volume, "/Volume1/")
}

is_invalid_bind_mount(volume) if {
	is_object(volume)
	volume.type == "bind"
	startswith(volume.source, "/")
	not startswith(volume.source, "/Volume1/")
}

get_mount_path(volume) := volume if is_string(volume)
get_mount_path(volume) := volume.source if is_object(volume)

deny contains msg if {
	some name, service in input.services
	name != "socket-proxy"
	name != "wg-easy"
	some volume in service.volumes
	is_invalid_bind_mount(volume)
	mount_path := get_mount_path(volume)
	msg := sprintf("Service '%s' mounts '%s', outside standard /Volume1/ storage", [name, mount_path])
}

# ------------------------------------------------------------------------------
# 4. Supply-Chain Security: Immutable SHA-256 Image Digest Pinning
# ------------------------------------------------------------------------------
# Matches images ending with `@sha256:` followed by 64 lowercase hex characters.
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
# 5. Container Hardening: Forbid Privileged Mode
# ------------------------------------------------------------------------------
deny contains msg if {
	some name, service in input.services
	service.privileged == true
	msg := sprintf("Service '%s' sets 'privileged: true', violating container least-privilege", [name])
}
