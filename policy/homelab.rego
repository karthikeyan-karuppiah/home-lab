# ==============================================================================
# Docker Compose Security & Architecture Policy
# ==============================================================================
# Purpose:
#   Validates `docker-compose.yml` against home-lab/NAS security guardrails
#   before deployment using Conftest (Open Policy Agent).
#
# Enforced Guardrails:
#   1. Zero-Trust Ports: Restricts host port binding strictly to ingress/gateway
#      containers (`wg-easy`, `blocky`, `nginx-proxy-manager`).
#   2. Network Isolation: Keeps `redis` isolated on the `authelia-internal` network.
#   3. Storage Paths: Enforces `/Volume1/` or relative `./` paths for bind mounts
#      in both short and long Docker Compose volume formats (excluding
#      `socket-proxy` and `wg-easy`).
#
# Usage:
#   docker run --rm -v $(pwd):/project openpolicyagent/conftest \
#     test /project/apps/tnas/docker-compose.yml -p /project/policy/
# ==============================================================================

# Conftest looks for rules inside `package main` by default
package main

# Enables modern OPA v1 Rego syntax (requires `if` and `contains` keywords)
import rego.v1

# ------------------------------------------------------------------------------
# 1. Zero-Trust Port Matrix
# ------------------------------------------------------------------------------
# Define a Set (unique list) of gateway services allowed to bind ports to the host.
allowed_port_services := {"wg-easy", "blocky", "nginx-proxy-manager"}

# `deny contains msg` builds a set of error messages. If this set is non-empty,
# Conftest fails the test (exit code 1).
deny contains msg if {
	# Iterate over all entries in `services:` (name = service key, service = config block)
	some name, service in input.services

	# Trigger if the service defines a `ports:` list with at least 1 entry
	count(service.ports) > 0

	# Trigger if the service name is NOT in our allowlist above
	not name in allowed_port_services

	# Format the failure message returned to the CLI
	msg := sprintf("Service '%s' exposes host ports, violating the zero-trust port matrix", [name])
}

# ------------------------------------------------------------------------------
# 2. Micro-segmentation
# ------------------------------------------------------------------------------
deny contains msg if {
	# Find the `redis` service definition
	some name, service in input.services
	name == "redis"

	# Loop through every network attached to `redis`
	some net in service.networks

	# Trigger if any attached network is not the dedicated internal network
	net != "authelia-internal"

	msg := sprintf("Redis is attached to '%s'; it must only use 'authelia-internal'", [net])
}

# ------------------------------------------------------------------------------
# 3. NAS Storage Strategy (Short & Long Volume Syntax)
# ------------------------------------------------------------------------------
# Helper functions (`is_invalid_bind_mount`) evaluate to true if a volume entry
# is an absolute host path outside `/Volume1/`. Having two definitions with the
# same name acts as a logical OR in Rego.

# Case A: Short syntax (e.g., "/host/path:/container/path:ro")
is_invalid_bind_mount(volume) if {
	is_string(volume)
	startswith(volume, "/")
	not startswith(volume, "/Volume1/")
}

# Case B: Long syntax (e.g., {type: "bind", source: "/host/path", target: "/container/path"})
is_invalid_bind_mount(volume) if {
	is_object(volume)
	volume.type == "bind"
	startswith(volume.source, "/")
	not startswith(volume.source, "/Volume1/")
}

# Helper to extract the path string cleanly for both short and long syntax
get_mount_path(volume) := volume if is_string(volume)
get_mount_path(volume) := volume.source if is_object(volume)

deny contains msg if {
	some name, service in input.services

	# Exclude infrastructure containers that require host system paths (e.g., /var/run/docker.sock or /lib/modules)
	name != "socket-proxy"
	name != "wg-easy"

	# Iterate through each item under `volumes:`
	some volume in service.volumes

	# Check against both short-syntax and long-syntax helper rules
	is_invalid_bind_mount(volume)

	# Extract the raw string (short) or `source` field (long) for a clean error message
	mount_path := get_mount_path(volume)

	msg := sprintf("Service '%s' mounts '%s', outside standard /Volume1/ storage", [name, mount_path])
}
