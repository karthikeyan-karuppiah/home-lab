# ==============================================================================
# Unit Tests for Docker Compose Security & Architecture Policy
# ==============================================================================
# Purpose:
#   Verifies that every guardrail in `package main` passes valid configurations
#   and catches violations across both short and long Docker Compose syntaxes.
#
# Usage:
#   docker run --rm -v $(pwd):/project openpolicyagent/conftest \
#     verify -p /project/policy/
# ==============================================================================

package main

import rego.v1

# ------------------------------------------------------------------------------
# 1. Zero-Trust Port Matrix Tests
# ------------------------------------------------------------------------------
test_allowed_gateway_ports_pass if {
	count(deny) == 0 with input as {"services": {
		"nginx-proxy-manager": {"ports": ["80:80", "443:443"]},
		"wg-easy": {"ports": ["51820:51820/udp"]},
		"internal-app": {"image": valid_image},
	}}
}


test_unauthorized_service_ports_fail if {
	violations := deny with input as {"services": {
		"authelia": {"ports": ["9091:9091"]},
	}}
	count(violations) == 1
}

# ------------------------------------------------------------------------------
# 2. Micro-segmentation (Redis) Tests
# ------------------------------------------------------------------------------
test_redis_isolated_network_passes if {
	count(deny) == 0 with input as {"services": {
		"redis": {"networks": ["authelia-internal"]},
	}}
}

test_redis_extra_network_fails if {
	violations := deny with input as {"services": {
		"redis": {"networks": ["authelia-internal", "proxy-net"]},
	}}
	count(violations) == 1
}

# ------------------------------------------------------------------------------
# 3. NAS Storage Strategy Tests (Short & Long Syntax)
# ------------------------------------------------------------------------------
test_valid_storage_mounts_pass if {
	count(deny) == 0 with input as {"services": {
		# Standard NAS path (short & long syntax)
		"jellyfin": {"volumes": [
			"/Volume1/media:/media:ro",
			{"type": "bind", "source": "/Volume1/config/jellyfin", "target": "/config"},
		]},
		# Relative paths and named Docker volumes should also pass
		"authelia": {"volumes": [
			"./config:/config",
			{"type": "volume", "source": "authelia_data", "target": "/data"},
		]},
		# Exempted infrastructure containers
		"socket-proxy": {"volumes": ["/var/run/docker.sock:/var/run/docker.sock:ro"]},
		"wg-easy": {"volumes": [{"type": "bind", "source": "/lib/modules", "target": "/lib/modules"}]},
	}}
}

test_invalid_short_syntax_volume_fails if {
	violations := deny with input as {"services": {
		"sonarr": {"volumes": ["/mnt/external/downloads:/downloads"]},
	}}
	count(violations) == 1
}

test_invalid_long_syntax_volume_fails if {
	violations := deny with input as {"services": {
		"radarr": {"volumes": [
			{"type": "bind", "source": "/opt/appdata/radarr", "target": "/config"},
		]},
	}}
	count(violations) == 1
}
