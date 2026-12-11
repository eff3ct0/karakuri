#!/usr/bin/env bats
# shellcheck disable=SC2154 # root comes from helpers.bash
# `karakuri resume`, and the resume step of `karakuri fanout`, through test/resume.sh: libexec/resume.sh and
# libexec/fanout.sh against a real herdr-core, the one on the PATH, started in scratch folders and restarted, with fake
# gh, claude, codex and trust-clone. The scripts run as bash runs them, not through the package, whose PATH would put
# the real gh ahead of the fake one.

setup() {
	load helpers
}

@test "karakuri resume against a scratch herdr-core, across a restart" {
	core=$(command -v herdr-core)
	run bash "$root/test/resume.sh" "$root/libexec" "$core"
	echo "$output"
	[ "$status" -eq 0 ]
}
