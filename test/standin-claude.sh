#!/usr/bin/env bash
# The stand-in Claude Code of the tests, which copy it as `claude` onto their scratch PATH: it runs the hook named in
# KARAKURI_HOOK (`karakuri session-label`, split on spaces) the way Claude Code runs its hooks, and reports its state to
# herdr-core the way an agent does.
#   claude [--dangerously-skip-permissions] [-p] [--resume <session>] [<message>]
# Interactive (a tty, no -p), it runs SessionStart, says it is idle, takes a message as a first turn (UserPromptSubmit,
# working), then one event per line typed into it: `turn` (UserPromptSubmit), `stop` (Stop), `fail` (StopFailure),
# `clear` (SessionEnd clear, then SessionStart with a new session), `child` (a stand-in started with no tty, as a Bash
# tool starts `claude -p`) and `/exit` (SessionEnd prompt_input_exit). A SIGTERM or SIGHUP (a kill, or a stop of the
# core) ends it with SessionEnd other; a SIGKILL runs no hook. In print mode (-p) or with no tty, it runs one turn and
# ends with SessionEnd other. A --resume of a session listed in $STANDIN_DIR/missing fails as Claude Code does.
# Each hook gets its input on stdin, CLAUDE_PID and CLAUDE_CODE_ENTRYPOINT (sdk-cli in print mode). In STANDIN_DIR it
# writes its folder and arguments (args-<terminal>, ending in ---), its pid and session (claude-<terminal>), each hook
# run with its exit code (hooks-<terminal>) and the hook's stderr (stderr). Under kcov, HOOK_BASH_ENV has the hook write
# its trace into the file trace.
# shellcheck disable=SC2154 # STANDIN_DIR, KARAKURI_HOOK, HC_TERMINAL_ID and the HOOK_ variables come from the test and herdr-core
set +x
{
	printf '%s\n' "$PWD" "$@"
	echo ---
} >>"$STANDIN_DIR/args-$HC_TERMINAL_ID"
print=""
message=""
session=$(</proc/sys/kernel/random/uuid)
while (($#)); do
	case $1 in
	-p) print=1 ;;
	--resume)
		session=$2
		shift
		;;
	-*) ;;
	*) message=$1 ;;
	esac
	shift
done
if grep -qxF -- "$session" "$STANDIN_DIR/missing" 2>/dev/null; then
	echo "No conversation found with session ID: $session"
	exit 1
fi
[[ -t 0 ]] || print=${print:-notty}
entry=cli
[[ $print != 1 ]] || entry=sdk-cli
read -r -a hook <<<"$KARAKURI_HOOK"
run_hook() { # <event> [<reason>]
	local input rc
	input=$(jq -cn --arg e "$1" --arg s "$session" --arg cwd "$PWD" --arg r "${2:-}" \
		'{hook_event_name: $e, session_id: $s, cwd: $cwd} + (if $r == "" then {} else {reason: $r} end)')
	if [[ -n ${HOOK_BASH_ENV:-} ]]; then
		CLAUDE_PID=$$ CLAUDE_CODE_ENTRYPOINT=$entry BASH_ENV=$HOOK_BASH_ENV BASH_XTRACEFD=9 KCOV_BASH_XTRACEFD=9 \
			${HOOK_DEBUG_TRAP:+KCOV_BASH_USE_DEBUG_TRAP=1} "${hook[@]}" <<<"$input" 9>>"$STANDIN_DIR/trace" 2>>"$STANDIN_DIR/stderr"
	else
		CLAUDE_PID=$$ CLAUDE_CODE_ENTRYPOINT=$entry "${hook[@]}" <<<"$input" 2>>"$STANDIN_DIR/stderr"
	fi
	rc=$?
	echo "$1 ${2:--} $rc ${print:-tty} $session" >>"$STANDIN_DIR/hooks-$HC_TERMINAL_ID"
}
state() { [[ -n $print ]] || printf '\e]7501;state=%s\a' "$1"; }
start() {
	echo "$$ $session" >"$STANDIN_DIR/claude-$HC_TERMINAL_ID"
	run_hook SessionStart
	state idle
}
if [[ -n $print ]]; then
	start
	run_hook UserPromptSubmit
	run_hook Stop
	run_hook SessionEnd other
	exit 0
fi
trap 'run_hook SessionEnd other; exit 143' TERM
trap 'run_hook SessionEnd other; exit 129' HUP
start
if [[ -n $message ]]; then
	run_hook UserPromptSubmit
	state working
fi
while read -r line; do
	case $line in
	turn)
		run_hook UserPromptSubmit
		state working
		;;
	stop | fail)
		if [[ $line == stop ]]; then run_hook Stop; else run_hook StopFailure; fi
		state idle
		;;
	clear)
		run_hook SessionEnd clear
		session=$(</proc/sys/kernel/random/uuid)
		start
		;;
	child) setsid -w "$0" --resume "child-of-$session" </dev/null >/dev/null 2>&1 ;;
	/exit)
		run_hook SessionEnd prompt_input_exit
		exit 0
		;;
	*) ;;
	esac
done
