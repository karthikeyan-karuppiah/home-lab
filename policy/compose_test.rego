# ==============================================================================
# Unit Tests for Docker Compose Security & Architecture Policy (`conftest verify`)
# ==============================================================================
package main

import rego.v1

# Helper valid service fixture so unrelated rules do not interfere with individual tests
valid_image := "ghcr.io/0xerr0r/blocky:v0.39.0@sha256:2cf3aef8dded3d5d834685641ed87858abdca5057d54e138a397a67897bfbdd2"

# ------------------------------------------------------------------------------
# 1. Zero-Trust Port Matrix Tests
# ------------------------------------------------------------------------------
test_allow_gateway_ports if {
	count(deny) == 0 with input as {"services": {
		"blocky": {"image": valid_image, "ports": ["53:53/udp"]},
		"wg-easy": {"image": valid_image, "ports": ["51820:51820/udp"]},
		"nginx-proxy-manager": {"image": valid_image, "ports": ["80:80", "443:443"]},
	}}
}

test_deny_non_gateway_ports if {
	msgs := deny with input as {"services": {
		"grafana": {"image": valid_image, "ports": ["3000:3000"]},
	}}
	count(msgs) == 1
}

# ------------------------------------------------------------------------------
# 2. Micro-segmentation Tests
# ------------------------------------------------------------------------------
test_allow_redis_internal_network if {
	count(deny) == 0 with input as {"services": {
		"redis": {"image": valid_image, "networks": ["authelia-internal"]},
	}}
}

test_deny_redis_exposed_network if {
	msgs := deny with input as {"services": {
		"redis": {"image": valid_image, "networks": ["authelia-internal", "proxy"]},
	}}
	count(msgs) == 1
}

test_deny_redis_exposed_network_map_syntax if {
	msgs := deny with input as {"services": {
		"redis": {"image": valid_image, "networks": {"proxy": {"aliases": ["cache"]}}},
	}}
	count(msgs) == 1
}

# ------------------------------------------------------------------------------
# 3. NAS Storage Strategy Tests
# ------------------------------------------------------------------------------
test_allow_volume1_and_relative_mounts if {
	count(deny) == 0 with input as {"services": {
		"authelia": {
			"image": valid_image,
			"volumes": [
				"/Volume1/DockerAppsData/authelia/config:/config",
				"./local-file.yml:/app/file.yml:ro",
				{"type": "bind", "source": "/Volume1/DockerAppsData/authelia/redis", "target": "/data"},
			],
		},
		"socket-proxy": {
			"image": valid_image,
			"volumes": ["/var/run/docker.sock:/var/run/docker.sock:ro"],
		},
	}}
}

test_deny_non_volume1_mount if {
	msgs := deny with input as {"services": {
		"navidrome": {"image": valid_image, "volumes": ["/etc/passwd:/passwd:ro"]},
	}}
	count(msgs) == 1
}

# ------------------------------------------------------------------------------
# 4. Supply-Chain Image Digest Pinning Tests
# ------------------------------------------------------------------------------
test_allow_sha256_pinned_image if {
	count(deny) == 0 with input as {"services": {
		"authelia": {"image": valid_image},
	}}
}

test_deny_unpinned_tag_only_image if {
	msgs := deny with input as {"services": {
		"authelia": {"image": "authelia/authelia:4.39"},
	}}
	count(msgs) == 1
}

test_deny_latest_image if {
	msgs := deny with input as {"services": {
		"authelia": {"image": "authelia/authelia:latest"},
	}}
	count(msgs) == 1
}

# ------------------------------------------------------------------------------
# 5. Privileged Container Hardening Tests
# ------------------------------------------------------------------------------
test_allow_non_privileged_service if {
	count(deny) == 0 with input as {"services": {
		"authelia": {"image": valid_image, "privileged": false},
	}}
}

test_deny_privileged_service if {
	msgs := deny with input as {"services": {
		"wireguard": {"image": valid_image, "privileged": true},
	}}
	count(msgs) == 1
}
