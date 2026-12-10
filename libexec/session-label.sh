#!/usr/bin/env bash
# karakuri session-label: the Claude Code hook that keeps a herdr terminal labelled with the Claude session in its
# foreground, so that a session lost to a reboot or a killed process can be found and brought back. One hook for
# five events, SessionStart, UserPromptSubmit, Stop, StopFailure and SessionEnd, with Claude Code's hook input on
# stdin; karakuri's NixOS module runs it from Claude Code's managed settings (karakuri.claudeCode.sessionLabels).
#
# The labels, on the hook's own terminal (HC_TERMINAL_ID):
#   karakuri.claude.session  the session id, from SessionStart (startup, resume, clear, compact, fork)
#   karakuri.claude.cwd      the folder Claude runs in, from SessionStart
#   karakuri.claude.bypass   1 when Claude's own command line has --dangerously-skip-permissions, from SessionStart;
#                            removed otherwise
#   karakuri.claude.turn     working from UserPromptSubmit; idle from SessionStart, Stop and StopFailure
#   karakuri.claude.proc     <boot id>/<pid>/<start time> of the Claude process, from SessionStart
# SessionStart also removes karakuri.claude.offered and karakuri.claude.stuck, which the resume step writes.
# A SessionEnd the person caused (prompt_input_exit: /exit, Ctrl-C twice, Ctrl-D twice; logout) removes them all; any
# other reason (a signal, a crash, a stop of the core) leaves them. So a terminal that keeps them while the process
# karakuri.claude.proc names no longer exists held a Claude that was lost; one suspended with Ctrl+Z still exists.
#
# It never fails Claude: no errexit (exit 2 from UserPromptSubmit would block the prompt), and exit 0 whatever
# happens.

case ${1:-} in
-h | --help)
	echo "Usage: ${KARAKURI_PROG:-karakuri session-label} < <Claude Code hook input>"
	cat <<'EOF'

The Claude Code hook for SessionStart, UserPromptSubmit, Stop, StopFailure and SessionEnd that labels
the herdr terminal it runs in (karakuri.claude.*) with the Claude session in its foreground. It acts
only for the terminal's own interactive Claude, never starts a herdr-core, and always exits 0.
EOF
	exit 0
	;;
esac

[[ -n ${HC_TERMINAL_ID:-} ]] || exit 0
# Print mode (claude -p) is no session to bring back.
[[ ${CLAUDE_CODE_ENTRYPOINT:-} != sdk-cli ]] || exit 0
# A core that is gone (stopped, or stopping at shutdown) is never started again from here: any herdr-core call would
# start one.
[[ -S ${HC_TERMINAL_SOCKET:-} ]] || exit 0
# The declared core, as `karakuri fanout` runs it.
hc_bin=$(command -v herdr-core) || exit 0

input=$(cat)
me=${CLAUDE_PID:-$PPID}

# Only the terminal's own Claude: in the foreground process group of the terminal's own tty. The kernel says so at
# once; herdr-core's foreground field lags behind a new program by a moment. A Claude started under the terminal's
# own (claude -p from a Bash tool) inherits HC_TERMINAL_ID but has no tty.
stat_of() { # <pid>: prints "tty_nr tpgid pgrp starttime", fields 7, 8, 5 and 22 of proc(5)
	local s f
	s=$(<"/proc/$1/stat") || return 1
	read -r -a f <<<"${s##*) }"
	echo "${f[4]} ${f[5]} ${f[2]} ${f[19]}"
}
record=$("$hc_bin" get "$HC_TERMINAL_ID" --json 2>/dev/null)
root=$(jq -r '.pid // empty' <<<"$record" 2>/dev/null)
mine=$(stat_of "$me" 2>/dev/null) || exit 0
read -r tty tpgid pgrp start <<<"$mine"
theirs=$(stat_of "${root:-0}" 2>/dev/null) || theirs=x
read -r root_tty _ <<<"$theirs"
[[ $tty != 0 && $tty == "$root_tty" && $tpgid == "$pgrp" ]] || exit 0

fields=$(jq -r '[.hook_event_name, .session_id, .cwd, (.reason // "-")] | @tsv' <<<"$input" 2>/dev/null) || exit 0
IFS=$'\t' read -r event session cwd reason <<<"$fields"
case $event in
SessionStart)
	bypass=
	mapfile -d '' -t argv <"/proc/$me/cmdline"
	for arg in "${argv[@]}"; do
		[[ $arg != --dangerously-skip-permissions ]] || bypass=1
	done
	"$hc_bin" label "$HC_TERMINAL_ID" "karakuri.claude.session=$session" "karakuri.claude.cwd=$cwd" \
		"karakuri.claude.bypass=$bypass" karakuri.claude.turn=idle \
		"karakuri.claude.proc=$(</proc/sys/kernel/random/boot_id)/$me/$start" \
		karakuri.claude.offered= karakuri.claude.stuck=
	;;
UserPromptSubmit) "$hc_bin" label "$HC_TERMINAL_ID" karakuri.claude.turn=working ;;
Stop | StopFailure) "$hc_bin" label "$HC_TERMINAL_ID" karakuri.claude.turn=idle ;;
SessionEnd)
	case $reason in
	prompt_input_exit | logout)
		"$hc_bin" label "$HC_TERMINAL_ID" karakuri.claude.session= karakuri.claude.cwd= karakuri.claude.bypass= \
			karakuri.claude.turn= karakuri.claude.proc=
		;;
	*) ;;
	esac
	;;
*) ;;
esac >/dev/null 2>&1
exit 0
