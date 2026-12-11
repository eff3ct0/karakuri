#!/usr/bin/env bats
# shellcheck disable=SC2154 # root comes from helpers.bash
# `karakuri msg` through test/msg.sh: libexec/msg.sh against a real herdr-core, the one on the PATH, started in scratch
# folders, with stand-in agents.

setup() {
	load helpers
}

@test "karakuri msg against a scratch herdr-core" {
	core=$(command -v herdr-core)
	run bash "$root/test/msg.sh" "$root/libexec/msg.sh" "$core"
	echo "$output"
	[ "$status" -eq 0 ]
}
