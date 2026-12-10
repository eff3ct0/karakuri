#!/usr/bin/env bats
# shellcheck disable=SC2154 # karakuri and root come from helpers.bash
# The own-tab pass of `karakuri resume` and `karakuri fanout`, through test/own-tabs.sh: libexec/resume.sh and
# libexec/fanout.sh against a real herdr-core, the one on the PATH, started in scratch folders, with a fake gh and a
# stand-in claude that runs the real `karakuri session-label` hook in zsh tabs. The scripts run as bash runs them, not
# through the package, whose PATH would put the real gh ahead of the fake one.

setup() {
	load helpers
}

@test "karakuri resume brings back the Claude sessions of own tabs" {
	core=$(command -v herdr-core)
	run bash "$root/test/own-tabs.sh" "$root/libexec" "$core" "${karakuri[@]}" session-label
	echo "$output"
	[ "$status" -eq 0 ]
}
