#!/usr/bin/env bats
# shellcheck disable=SC2154 # karakuri, herdr_fanout, agent_slot and root come from helpers.bash
# The command line: karakuri's subcommands, and the aliases herdr-fanout and agent-slot under their own names.

setup() {
	load helpers
	export AGENT_SLOT_DIR=$BATS_TEST_TMPDIR/slots
}

@test "karakuri --help names every command and the aliases" {
	run "${karakuri[@]}" --help
	[ "$status" -eq 0 ]
	[[ ${lines[0]} == "Usage: karakuri <command> [arguments]" ]]
	[[ $output == *"  done      "* && $output == *"  fanout    "* && $output == *"  handoff   "* && $output == *"  msg       "* && $output == *"  resume    "* && $output == *"  session-label  "* && $output == *"  slot      "* && $output == *"  trust-clone  "* ]]
	[[ $output == *"herdr-fanout and agent-slot are aliases"* ]]
}

@test "karakuri without a command shows the usage and fails" {
	run "${karakuri[@]}"
	[ "$status" -eq 2 ]
	[[ ${lines[0]} == "Usage: karakuri <command> [arguments]" ]]
}

@test "an unknown command fails" {
	run "${karakuri[@]}" bogus
	[ "$status" -eq 2 ]
	[ "$output" = "karakuri: unknown command bogus (see --help)" ]
}

@test "karakuri fanout and herdr-fanout: the same help under each name" {
	run "${karakuri[@]}" fanout --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: karakuri fanout [options] [<effort>]" ]
	own=$(tail -n +2 <<<"$output")
	run "${herdr_fanout[@]}" --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: herdr-fanout [options] [<effort>]" ]
	help=$(tail -n +2 <<<"$output")
	[ "$help" = "$own" ]
}

@test "karakuri fanout and herdr-fanout: errors under each name" {
	run "${karakuri[@]}" fanout --bogus acme/widgets#1
	[ "$status" -eq 1 ]
	[ "$output" = "karakuri fanout: unknown option --bogus (see --help)" ]
	run "${herdr_fanout[@]}" --bogus acme/widgets#1
	[ "$status" -eq 1 ]
	[ "$output" = "herdr-fanout: unknown option --bogus (see --help)" ]
}

@test "karakuri resume: its help, and an error before it asks GitHub" {
	run "${karakuri[@]}" resume --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: karakuri resume [options]" ]
	run "${karakuri[@]}" resume --bogus
	[ "$status" -eq 1 ]
	[ "$output" = "karakuri resume: unknown argument --bogus (see --help)" ]
}

@test "karakuri session-label: its help, and nothing outside a herdr terminal" {
	run "${karakuri[@]}" session-label --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: karakuri session-label < <Claude Code hook input>" ]
	# Never this run's own terminal, when it runs in one.
	run env -u HC_TERMINAL_ID -u HC_TERMINAL_SOCKET "${karakuri[@]}" session-label <<<'{"hook_event_name": "SessionStart", "session_id": "s", "cwd": "/"}'
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "karakuri slot and agent-slot: the usage under each name" {
	run "${karakuri[@]}" slot
	[ "$status" -eq 2 ]
	[ "${lines[0]}" = "karakuri slot: shared semaphore for the heavy jobs of the coding agents on this machine." ]
	[ "${lines[1]}" = "  karakuri slot run [-l <label>] -- <cmd> [args...]   wait for a free slot, run cmd holding it, return its exit code" ]
	run "${agent_slot[@]}"
	[ "$status" -eq 2 ]
	[ "${lines[0]}" = "agent-slot: shared semaphore for the heavy jobs of the coding agents on this machine." ]
	[ "${lines[1]}" = "  agent-slot run [-l <label>] -- <cmd> [args...]   wait for a free slot, run cmd holding it, return its exit code" ]
}

@test "the jobs a slot runs inherit neither the name nor the scripts' folder" {
	for cmd in "karakuri" "agent_slot"; do
		if [ "$cmd" = karakuri ]; then c=("${karakuri[@]}" slot); else c=("${agent_slot[@]}"); fi
		# shellcheck disable=SC2016 # expanded by the job's shell
		run "${c[@]}" run -- sh -c 'echo "${KARAKURI_PROG-unset} ${KARAKURI_LIBEXEC-unset}"'
		[ "$status" -eq 0 ]
		[ "$output" = "unset unset" ]
	done
}

@test "karakuri msg: its help, and its usage on misuse" {
	run "${karakuri[@]}" msg --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: karakuri msg <orchestrator|resources|<terminal>> <text>..." ]
	run "${karakuri[@]}" msg orchestrator
	[ "$status" -eq 2 ]
	[ "${lines[0]}" = "Usage: karakuri msg <orchestrator|resources|<terminal>> <text>..." ]
	run env -u HC_TERMINAL_ID "${karakuri[@]}" msg resources "hello"
	[ "$status" -eq 1 ]
	# shellcheck disable=SC2016 # the message names the variable
	[ "$output" = 'karakuri msg: not in a herdr terminal (no $HC_TERMINAL_ID): nothing sent' ]
}

@test "karakuri done: its help, and its refusals outside herdr and on misuse" {
	run "${karakuri[@]}" "done" --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: karakuri done [<report>...]" ]
	run "${karakuri[@]}" "done" --bogus
	[ "$status" -eq 2 ]
	[ "$output" = "karakuri done: unknown option --bogus (see --help)" ]
	run env -u HC_TERMINAL_ID "${karakuri[@]}" "done" "the pull request is open"
	[ "$status" -eq 1 ]
	# shellcheck disable=SC2016 # the message names the variable
	[ "$output" = 'karakuri done: not in a herdr terminal (no $HC_TERMINAL_ID): nothing ended' ]
}

@test "karakuri handoff: its help, and its refusals outside herdr and on misuse" {
	run "${karakuri[@]}" handoff --help
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = "Usage: karakuri handoff <summary file> [--name <tab name>]" ]
	run "${karakuri[@]}" handoff
	[ "$status" -eq 2 ]
	[ "${lines[0]}" = "Usage: karakuri handoff <summary file> [--name <tab name>]" ]
	run "${karakuri[@]}" handoff --bogus
	[ "$status" -eq 2 ]
	[ "$output" = "karakuri handoff: unknown option --bogus (see --help)" ]
	echo "carry on" >"$BATS_TEST_TMPDIR/summary.md"
	run env -u HC_TERMINAL_ID "${karakuri[@]}" handoff "$BATS_TEST_TMPDIR/summary.md"
	[ "$status" -eq 1 ]
	# shellcheck disable=SC2016 # the message names the variable
	[ "$output" = 'karakuri handoff: not in a herdr terminal (no $HC_TERMINAL_ID): nothing handed off' ]
}
