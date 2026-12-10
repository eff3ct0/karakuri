#!/usr/bin/env bash
# Script test of `karakuri session-label` (libexec/session-label.sh), the Claude Code hook, against a real herdr-core
# started in scratch folders (its own HC_SESSION, HOME and XDG paths). A stand-in `claude` runs the hook inside the
# core's terminals the way Claude Code does, for the events the test types into it. Never touches a live core: the
# scratch core's socket is checked to be under the scratch folder before anything runs.
#   session-label.sh <herdr-core> <hook command...>
# shellcheck disable=SC2312,SC2310 # each check compares the output of what it runs: a command that fails fails the check
set -euo pipefail
core=$1
shift
hook=("$@")

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config,state,data,home,bin,work}
chmod 700 "$T/run"
E=(env -i HOME="$T/home" PATH="$T/bin:$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=labeltest LABEL_TEST="$T" KARAKURI_HOOK="${hook[*]}")
# kcov, when it measures this test's coverage, reads the trace of the scripts bash runs from a pipe that the core's
# terminals do not inherit: the stand-in has the hook write its trace into a file, which goes into that pipe at the end.
trace_fd=""
if [[ -n ${BASH_ENV:-} && -n ${KCOV_BASH_XTRACEFD:-${BASH_XTRACEFD:-}} ]]; then
	trace_fd=${KCOV_BASH_XTRACEFD:-$BASH_XTRACEFD}
	E+=(HOOK_BASH_ENV="$BASH_ENV" HOOK_DEBUG_TRAP="${KCOV_BASH_USE_DEBUG_TRAP:-}")
fi
stop() {
	"${E[@]}" "$core" server stop --json >/dev/null 2>&1 || true
	if [[ -n $trace_fd && -s $T/trace ]]; then
		cat "$T/trace" >&"$trace_fd" || true
	fi
	case "${T:?}" in
	/tmp/* | "${TMPDIR:-/tmp}"/*) rm -rf "${T:?}" ;;
	*) echo "not removing $T: not a scratch folder" >&2 ;;
	esac
}
trap stop EXIT

fails=0
check() {
	local what=$1
	shift
	if "$@"; then echo "ok: $what"; else
		echo "FAIL: $what"
		fails=$((fails + 1))
	fi
}

# The stand-in Claude Code. Interactive (a tty, no -p), it runs SessionStart, then one event per line typed into it:
# `turn` (UserPromptSubmit), `stop` (Stop), `fail` (StopFailure), `clear` (SessionEnd clear, then SessionStart clear
# with a new session), `child` (a stand-in started with no tty, as a Bash tool starts `claude -p`) and `/exit`
# (SessionEnd prompt_input_exit). A SIGTERM or SIGHUP (a kill, or a stop of the core) ends it with SessionEnd other.
# In print mode (-p) or with no tty, it runs one turn and ends with
# SessionEnd other. Each hook gets its input on stdin and CLAUDE_PID, as Claude Code gives them, and CLAUDE_CODE_ENTRYPOINT
# (sdk-cli in print mode). It writes its pid and session into claude-<terminal>, and each hook run and its exit code
# into hooks-<terminal>.
cat >"$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
set +x
print=""
session=$(</proc/sys/kernel/random/uuid)
while (($#)); do
  case $1 in
    -p) print=1 ;;
    --resume) session=$2; shift ;;
  esac
  shift
done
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
      ${HOOK_DEBUG_TRAP:+KCOV_BASH_USE_DEBUG_TRAP=1} "${hook[@]}" <<<"$input" 9>>"$LABEL_TEST/trace" 2>>"$LABEL_TEST/stderr"
  else
    CLAUDE_PID=$$ CLAUDE_CODE_ENTRYPOINT=$entry "${hook[@]}" <<<"$input" 2>>"$LABEL_TEST/stderr"
  fi
  rc=$?
  echo "$1 ${2:--} $rc ${print:-tty} $session" >>"$LABEL_TEST/hooks-$HC_TERMINAL_ID"
}
start() {
  echo "$$ $session" >"$LABEL_TEST/claude-$HC_TERMINAL_ID"
  run_hook SessionStart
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
while read -r line; do
  case $line in
    turn) run_hook UserPromptSubmit ;;
    stop) run_hook Stop ;;
    fail) run_hook StopFailure ;;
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
  esac
done
EOF
# Its shebang names the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T/bin/claude"
chmod +x "$T/bin/claude"

hc() { "${E[@]}" "$core" "$@"; }
label() { hc get "$1" --json | jq -r --arg k "karakuri.claude.$2" '.labels[$k] // ""'; }
labels() { hc get "$1" --json | jq -c '.labels | with_entries(select(.key | startswith("karakuri.claude.")))'; }
# Waits up to 10 s for a terminal's label to have a value ("" for none).
until_label() { # <terminal> <name> <value>
	local _
	for _ in $(seq 50); do
		[[ $(label "$1" "$2") == "$3" ]] && return 0
		sleep 0.2
	done
	return 1
}
# Waits up to 10 s for the stand-in in a terminal to have run a hook: "<event> <reason>" as hooks-<terminal> logs it.
until_hook() { # <terminal> <event> <reason>
	local _
	for _ in $(seq 50); do
		grep -q "^$2 $3 " "$T/hooks-$1" 2>/dev/null && return 0
		sleep 0.2
	done
	return 1
}
# Waits up to 10 s for the stand-in in a terminal to start a session other than the one given.
until_new_session() { # <terminal> <session>
	local _
	for _ in $(seq 50); do
		[[ $(claude_session "$1") != "$2" ]] && return 0
		sleep 0.2
	done
	return 1
}
claude_pid() { cut -d' ' -f1 "$T/claude-$1"; }
claude_session() { cut -d' ' -f2 "$T/claude-$1"; }
proc_of() { # <pid>: what karakuri.claude.proc should say of it
	local s f
	s=$(<"/proc/$1/stat")
	read -r -a f <<<"${s##*) }"
	echo "$(</proc/sys/kernel/random/boot_id)/$1/${f[19]}"
}
# Runs the hook from here, as from terminal <terminal>, which is not this process's: the input a stand-in gives it.
hook_here() { # <terminal> <event>
	local input
	input=$(jq -cn --arg e "$2" --arg cwd "$T/work" '{hook_event_name: $e, session_id: "by-hand", cwd: $cwd, reason: "other"}')
	if [[ -n $trace_fd ]]; then
		"${E[@]}" HC_TERMINAL_ID="$1" HC_TERMINAL_SOCKET="$core_socket" CLAUDE_PID=$$ CLAUDE_CODE_ENTRYPOINT=cli \
			BASH_ENV="$BASH_ENV" BASH_XTRACEFD=9 KCOV_BASH_XTRACEFD=9 ${KCOV_BASH_USE_DEBUG_TRAP:+KCOV_BASH_USE_DEBUG_TRAP=1} \
			"${hook[@]}" <<<"$input" 9>>"$T/trace"
	else
		"${E[@]}" HC_TERMINAL_ID="$1" HC_TERMINAL_SOCKET="$core_socket" CLAUDE_PID=$$ CLAUDE_CODE_ENTRYPOINT=cli \
			"${hook[@]}" <<<"$input"
	fi
}
# A terminal with an interactive shell in front, as a tab a person opens; the stand-in is typed into it.
shell_tab() {
	local t _
	t=$(hc run --bg --keep --json --cwd "$T/work" -- bash --norc --noprofile -i | jq -r .address)
	for _ in $(seq 50); do
		[[ $(hc get "$t" --json | jq -r '.foreground.pid == .pid') == true ]] && break
		sleep 0.2
	done
	echo "$t"
}
# Waits up to 10 s for the stand-in to be the terminal's foreground, past its SessionStart.
until_started() { # <terminal>
	until_hook "$1" SessionStart - && [[ -s $T/claude-$1 ]]
}
all_exit_0() { ! grep -qv '^[^ ]* [^ ]* 0 ' "$T/hooks-$1"; }

hc server start --json >/dev/null
socket=$(hc server status --json | jq -r '.socket // empty')
[[ -z $socket || $socket == "$T"/* ]] || {
	echo "ABORT: the core answering is not the scratch one ($socket)"
	exit 1
}
core_socket=$(find "$T/run" -type s)
[[ -S $core_socket ]] || {
	echo "ABORT: no scratch core socket under $T/run"
	exit 1
}

echo "=== start, turn, stop, in a person's own tab"
a=$(shell_tab)
hc label "$a" karakuri.claude.offered=1 karakuri.claude.stuck=silent >/dev/null
hc send "$a" " claude --dangerously-skip-permissions" >/dev/null
check "the stand-in started" until_started "$a"
check "SessionStart labels the session" until_label "$a" session "$(claude_session "$a")"
pid=$(claude_pid "$a")
check "its folder" test "$(label "$a" cwd)" = "$T/work"
check "the bypass flag" test "$(label "$a" bypass)" = 1
check "idle" test "$(label "$a" turn)" = idle
check "its process: boot id, pid and start time" test "$(label "$a" proc)" = "$(proc_of "$pid")"
check "the resume step's offered and stuck are gone" test "$(label "$a" offered)$(label "$a" stuck)" = ""
hc send "$a" turn >/dev/null
check "UserPromptSubmit: working" until_label "$a" turn working
hc send "$a" stop >/dev/null
check "Stop: idle" until_label "$a" turn idle
hc send "$a" turn >/dev/null
check "working again" until_label "$a" turn working
hc send "$a" fail >/dev/null
check "StopFailure: idle" until_label "$a" turn idle

echo "=== /clear: the label follows the new session"
old=$(claude_session "$a")
hc send "$a" clear >/dev/null
check "the stand-in ran SessionEnd clear" until_hook "$a" SessionEnd clear
check "and started a new session" until_new_session "$a" "$old"
check "the label took it" until_label "$a" session "$(claude_session "$a")"
check "not the old one" test "$(label "$a" session)" != "$old"

echo "=== a child with no tty, such as claude -p from a Bash tool"
before=$(labels "$a")
hc send "$a" child >/dev/null
check "the child ran its hooks" until_hook "$a" SessionEnd other
check "they did not label the tab" test "$(labels "$a")" = "$before"
check "they ran with no tty" grep -q '^SessionStart - 0 notty child-of-' "$T/hooks-$a"

echo "=== an end by prompt_input_exit (/exit, Ctrl-C or Ctrl-D twice)"
hc send "$a" /exit >/dev/null
check "SessionEnd removes every label" until_label "$a" session ""
check "none is left" test "$(labels "$a")" = '{}'
check "it ran SessionEnd prompt_input_exit" until_hook "$a" SessionEnd prompt_input_exit

echo "=== print mode, typed in front of the shell"
rm "$T/hooks-$a"
hc send "$a" " claude -p" >/dev/null
check "its hooks ran" until_hook "$a" SessionEnd other
check "in print mode" grep -q '^SessionStart - 0 1 ' "$T/hooks-$a"
check "they labelled nothing" test "$(labels "$a")" = '{}'

echo "=== an end by other (a signal), without the bypass flag"
b=$(shell_tab)
hc send "$b" " claude" >/dev/null
check "the stand-in started" until_started "$b"
check "labelled" until_label "$b" session "$(claude_session "$b")"
check "no bypass flag" test "$(label "$b" bypass)" = ""
hc send "$b" turn >/dev/null
check "working" until_label "$b" turn working
before=$(labels "$b")
kill -TERM "$(claude_pid "$b")"
check "SessionEnd other ran" until_hook "$b" SessionEnd other
check "the labels stay, as a lost Claude's" test "$(labels "$b")" = "$before"

echo "=== Claude as the terminal's own program, as a role tab's exec leaves it"
c=$(hc run --bg --keep --json --cwd "$T/work" -- claude --dangerously-skip-permissions | jq -r .address)
check "the stand-in started" until_started "$c"
check "labelled" until_label "$c" session "$(claude_session "$c")"
check "with the bypass flag" test "$(label "$c" bypass)" = 1

echo "=== a stopped core"
hc send "$c" turn >/dev/null
check "working" until_label "$c" turn working
server=$(hc server status --json | jq -r .pid)
before=$(labels "$c")
hc server stop --json >/dev/null
check "the stand-in ran SessionEnd other" until_hook "$c" SessionEnd other
sleep 1
check "no core is running: its process is gone" test ! -e "/proc/$server"
check "no core is running: no socket" test -z "$(find "$T/run" -type s)"
# The core kills its terminals' programs half a second after it signals them, before its socket goes: a hook that
# runs once the socket is gone (Claude Code ending late, at shutdown) is run here by hand.
for event in SessionEnd UserPromptSubmit; do
	check "$event once the socket is gone exits 0" hook_here "$c" "$event"
done
sleep 1
check "and starts no core" test -z "$(find "$T/run" -type s)"
hc server start --json >/dev/null
check "after a start, the labels are still there" until_label "$c" session "$(claude_session "$c")"
check "all of them" test "$(labels "$c")" = "$before"

echo "=== every hook run exited 0"
for t in "$a" "$b" "$c"; do
	check "$t" all_exit_0 "$t"
done

echo "=== what the hook wrote on stderr"
cat "$T/stderr" 2>/dev/null || true

echo "=== $fails failure(s)"
((fails == 0))
