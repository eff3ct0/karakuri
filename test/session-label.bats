#!/usr/bin/env bats
# shellcheck disable=SC2154 # karakuri and root come from helpers.bash
# `karakuri session-label`, the Claude Code hook, through test/session-label.sh: a stand-in claude runs it inside the
# terminals of a real herdr-core, the one on the PATH, started in scratch folders.

setup() {
	load helpers
}

@test "karakuri session-label in the terminals of a scratch herdr-core" {
	core=$(command -v herdr-core)
	run bash "$root/test/session-label.sh" "$core" "${karakuri[@]}" session-label
	echo "$output"
	[ "$status" -eq 0 ]
}
