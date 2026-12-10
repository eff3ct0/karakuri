#!/usr/bin/env bats
# shellcheck disable=SC2154 # karakuri, herdr_fanout, agent_slot and root come from helpers.bash
# `karakuri fanout` through test/fanout.sh: libexec/fanout.sh against a real herdr-core, the one on the PATH (the declared
# core, which the flake's checks and devenv put there), started in scratch folders, with fake gh, grove and agent. The script runs as bash runs it, not through the package, whose PATH
# would put the real gh ahead of the fake one.

setup() {
	load helpers
}

@test "karakuri fanout against a scratch herdr-core" {
	core=$(command -v herdr-core)
	run bash "$root/test/fanout.sh" "$root/libexec/fanout.sh" "$core"
	echo "$output"
	[ "$status" -eq 0 ]
}
