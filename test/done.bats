#!/usr/bin/env bats
# shellcheck disable=SC2154 # root comes from helpers.bash
# `karakuri done` through test/done.sh: libexec/done.sh against a real herdr-core, the one on the PATH, started in
# scratch folders, with the real libexec/msg.sh beside it and a stand-in for libexec/fanout.sh.

setup() {
	load helpers
}

@test "karakuri done against a scratch herdr-core" {
	core=$(command -v herdr-core)
	run bash "$root/test/done.sh" "$root/libexec/done.sh" "$root/libexec/msg.sh" "$core"
	echo "$output"
	[ "$status" -eq 0 ]
}
