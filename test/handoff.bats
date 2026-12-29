#!/usr/bin/env bats
# shellcheck disable=SC2154 # root comes from helpers.bash
# `karakuri handoff` through test/handoff.sh: libexec/handoff.sh against a real herdr-core, the one on the PATH, started
# in scratch folders, with the real libexec/msg.sh and libexec/fanout.sh beside it and stand-in agents.

setup() {
	load helpers
}

@test "karakuri handoff against a scratch herdr-core" {
	core=$(command -v herdr-core)
	run bash "$root/test/handoff.sh" "$root/libexec/handoff.sh" "$root/libexec/msg.sh" "$root/libexec/fanout.sh" "$core"
	echo "$output"
	[ "$status" -eq 0 ]
}
