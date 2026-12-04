#!/usr/bin/env bats
# shellcheck disable=SC2154 # karakuri, herdr_fanout, agent_slot and root come from helpers.bash
# `karakuri slot` and its alias agent-slot, through test/slot.sh: contention, exit code, reentrancy, status.

setup() {
	load helpers
}

@test "karakuri slot" {
	run bash "$root/test/slot.sh" "${karakuri[@]}" slot
	echo "$output"
	[ "$status" -eq 0 ]
}

@test "agent-slot, the alias" {
	run bash "$root/test/slot.sh" "${agent_slot[@]}"
	echo "$output"
	[ "$status" -eq 0 ]
}
