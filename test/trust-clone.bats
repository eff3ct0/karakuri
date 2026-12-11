#!/usr/bin/env bats
# shellcheck disable=SC2154 # karakuri, herdr_fanout, agent_slot and root come from helpers.bash
# `karakuri trust-clone` through test/trust-clone.sh, as the command runs it (this checkout's, or the package's), with
# the herdr-core on the PATH (the declared core, which the flake's checks and devenv put there) and the claude on the
# PATH: the clone trusted, the session pinned, the locked claude past its dialog.

setup() {
	load helpers
}

@test "karakuri trust-clone" {
	core=$(command -v herdr-core)
	claude=$(command -v claude)
	run bash "$root/test/trust-clone.sh" "$core" "$claude" "${karakuri[@]}" trust-clone
	echo "$output"
	[ "$status" -eq 0 ]
}
