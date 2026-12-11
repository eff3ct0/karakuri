#!/usr/bin/env bash
# Script test of the own-tab pass of `karakuri resume` (libexec/resume.sh, which runs libexec/fanout.sh --own-offers,
# then fanout.sh --resume) and of `karakuri fanout`, against a real herdr-core started in scratch folders (its own
# HC_SESSION, HOME and XDG paths), with a fake gh. The tabs are a person's own: zsh, in which a stand-in `claude`
# (standin-claude.sh) runs the real `karakuri session-label` hook, so the labels the pass reads are the hook's. Claudes
# are lost with SIGKILL, which runs no hook, or with a restart of the core, and one is suspended with Ctrl+Z. The cases
# are those of the prototype's run2.log (C), run3.log (E) and run4.log (F). Never touches a live core: the scratch
# core's socket is checked to be under the scratch folder before anything runs.
#   own-tabs.sh <libexec folder> <herdr-core> <hook command...>
# shellcheck disable=SC2312,SC2310,SC2016 # each check compares the output of what it runs: a command that fails fails the
# check; text in single quotes is meant literally
set -euo pipefail
libexec=$1
core=$2
shift 2
hook=("$@")
zsh=$(command -v zsh)

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config,state,data,home,bin,work}
chmod 700 "$T/run"
# zsh is the shell of every own tab and of the core's recovery shells, as on a machine whose person uses it.
E=(env -i HOME="$T/home" PATH="$T/bin:$PATH" SHELL="$zsh" TERM=dumb
	XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
	HC_SESSION=owntabstest STANDIN_DIR="$T" KARAKURI_HOOK="${hook[*]}")
# kcov, when it measures this test's coverage, follows the scripts bash runs through BASH_ENV, BASH_XTRACEFD and its
# KCOV_ variables: they go to the scripts this test runs, not to the core, whose terminals cannot reach kcov's pipe.
K=()
for v in BASH_ENV BASH_XTRACEFD $(env | sed -n 's/^\(KCOV_[A-Za-z0-9_]*\)=.*/\1/p'); do
	[[ -z ${!v:-} ]] || K+=("$v=${!v}")
done
stop() {
	"${E[@]}" "$core" server stop --json >/dev/null 2>&1 || true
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

# The shells' startup files: this test's PATH, which the machine's own startup files may have set anew, a plain prompt,
# and no first-run menu.
printf 'export PATH=%q\n' "$T/bin:$PATH" >"$T/home/.zshenv"
printf 'PS1="$ "\nsetopt HIST_IGNORE_SPACE\n' >"$T/home/.zshrc"
printf 'export PATH=%q\nPS1="$ "\n' "$T/bin:$PATH" >"$T/home/.bashrc"

# gh: GitHub answers rate_limit, unless gh-down exists, and holds the map acme/widgets#1 with nothing on its frontier.
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
set +x
echo "gh $*" >>"$STANDIN_DIR/gh.log"
if [[ -e $STANDIN_DIR/gh-down ]]; then
  echo "error connecting to api.github.com" >&2
  exit 1
fi
case "$1 $2" in
  "api rate_limit") echo '{}' ;;
  "api repos/acme/widgets/issues/1") echo '{"number": 1, "html_url": "https://github.com/acme/widgets/issues/1", "labels": [{"name": "wayfinder:map"}]}' ;;
  "api repos/acme/widgets/issues/1/sub_issues") ;;
  *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
esac
EOF
sed "1s|.*|#!$(command -v bash)|" "${BASH_SOURCE[0]%/*}/standin-claude.sh" >"$T/bin/claude"
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T/bin/gh"
chmod +x "$T"/bin/*

# A herdr-core that refuses to write one label, for the runs given REFUSE=<label>: every other call goes to the real core.
# Only the scripts this test runs reach it (first on their PATH); the core's terminals, and the hook in them, do not.
mkdir "$T/refuse"
cat >"$T/refuse/herdr-core" <<EOF
#!$(command -v bash)
if [[ \$1 == label ]]; then
  for arg in "\$@"; do
    [[ \$arg != "\$REFUSE="* ]] || { echo "refused: \$arg" >&2; exit 1; }
  done
fi
exec $(printf '%q' "$core") "\$@"
EOF
chmod +x "$T/refuse/herdr-core"
R=()
refusing() { # <label> <resume or fanout> [<arguments>...]: the run, its herdr-core refusing that label
	local rc=0
	R=(PATH="$T/refuse:$T/bin:$PATH" REFUSE="$1")
	shift
	"$@" || rc=$?
	R=()
	return "$rc"
}

hc() { "${E[@]}" "$core" "$@"; }
resume() { "${E[@]}" "${K[@]}" "${R[@]}" KARAKURI_USER_NAME=Alice KARAKURI_RESUME_WATCH=5 bash "$libexec/resume.sh" "$@"; }
fanout() { "${E[@]}" "${K[@]}" "${R[@]}" KARAKURI_USER_NAME=Alice KARAKURI_RESUME_WATCH=5 bash "$libexec/fanout.sh" "$@"; }
label() { hc get "$1" --json | jq -r --arg k "karakuri.claude.$2" '.labels[$k] // ""'; }
fg_pid() { hc get "$1" --json | jq -r '.foreground.pid // ""'; }
pid_of() { hc get "$1" --json | jq -r .pid; }
claude_pid() { cut -d' ' -f1 "$T/claude-$1"; }
session_of() { cut -d' ' -f2 "$T/claude-$1"; }
# How many times claude started in a terminal, and the arguments it got the last time, one per line.
starts() { grep -c '^---$' "$T/args-$1" 2>/dev/null || echo 0; }
last_args() { awk -v RS='---\n' 'NF { last = $0 } END { printf "%s", last }' "$T/args-$1"; }
# Waits up to 10 s (30 s after a restart) for a condition, given as a command.
until_ok() {
	local _
	for _ in $(seq 150); do
		"$@" && return 0
		sleep 0.2
	done
	return 1
}
shell_in_front() { [[ -n $(fg_pid "$1") && $(fg_pid "$1") == "$(pid_of "$1")" ]]; }
claude_in_front() { [[ -s $T/claude-$1 && $(fg_pid "$1") == "$(claude_pid "$1")" ]]; }
labelled() { [[ $(label "$1" session) == "$(session_of "$1")" && $(label "$1" turn) == "$2" ]]; }
on_prompt() { hc read "$1" | grep -qF -- "$2"; }
# A tab of the person's own, its shell in front.
tab() { # <shell>
	local t
	t=$(hc run --bg --keep --no-parent --json --cwd "$T/work" -- "$1" | jq -r .address)
	until_ok shell_in_front "$t"
	echo "$t"
}
# Starts the stand-in in a tab's shell, and waits for its labels: idle, or working once given a turn.
claude_in() { # <terminal> <turn> [<claude arguments>...]
	local t=$1 turn=$2
	shift 2
	rm -f "$T/claude-$t"
	hc send "$t" " claude $*" >/dev/null
	until_ok claude_in_front "$t" && until_ok labelled "$t" idle || return 1
	[[ $turn == working ]] || return 0
	hc send "$t" turn >/dev/null
	until_ok labelled "$t" working
}
# Loses a tab's Claude the way a crash does: SIGKILL, which runs no hook, then its shell is in front again.
lose() {
	kill -KILL "$(claude_pid "$1")"
	until_ok shell_in_front "$1"
}
the_command() { # <terminal> [bypass]: the resume command the pass offers
	printf 'cd %s && claude%s --resume %s' "$T/work" "${2:+ --dangerously-skip-permissions}" "$(session_of "$1")"
}
own_line="karakuri resumed this session: $(uname -n) restarted or your process was killed during your last turn. If Alice interrupted that turn, or it ended waiting for Alice's answer, say in one line that you were resumed, and wait. Otherwise check the real state before you go on: your worktree (git status, what is pushed), and what you ran in the background or as hc children, your critic included. Start again only what is gone, say in one line that you were resumed, then carry on with what you were doing."

hc server start --json >/dev/null
socket=$(hc server status --json | jq -r '.socket // empty')
[[ -z $socket || $socket == "$T"/* ]] || {
	echo "ABORT: the core answering is not the scratch one ($socket)"
	exit 1
}
[[ -n $(find "$T/run" -type s) ]] || {
	echo "ABORT: no scratch core socket under $T/run"
	exit 1
}

echo "=== C. own tabs: lost while idle, lost while working, ended, a role tab, an unknown session, one running"
idle=$(tab zsh)
check "idle: Claude labelled" claude_in "$idle" idle --dangerously-skip-permissions
check "idle: lost" lose "$idle"
work=$(tab zsh)
check "working: Claude labelled, at work" claude_in "$work" working --dangerously-skip-permissions
check "working: lost" lose "$work"
ended=$(tab zsh)
check "ended: Claude labelled" claude_in "$ended" idle
hc send "$ended" /exit >/dev/null
check "ended: /exit removed its labels" until_ok test "$(label "$ended" session)" = ""
role=$(tab zsh)
hc label "$role" karakuri.role=orchestrator karakuri.claude.session=00000000-0000-0000-0000-000000000000 \
	karakuri.claude.turn=working >/dev/null
unknown=$(tab zsh)
check "unknown: Claude labelled, at work" claude_in "$unknown" working
check "unknown: lost" lose "$unknown"
session_of "$unknown" >"$T/missing"
running=$(tab zsh)
check "running: Claude labelled" claude_in "$running" idle
bash_tab=$(tab bash)
check "in bash: Claude labelled" claude_in "$bash_tab" idle
check "in bash: lost" lose "$bash_tab"

echo "=== karakuri resume --dry-run"
out=$(resume --dry-run --wait 1 2>&1)
echo "$out"
check "would offer the idle one" grep -qxF "$idle: its Claude was lost while idle; would offer its Claude session $(session_of "$idle") on its prompt" <<<"$out"
check "would resume the working ones" test "$(grep -c 'would resume its session' <<<"$out")" = 2
check "offers nothing" test "$(label "$idle" offered)" = ""
check "resumes nothing" test "$(starts "$work")" = 1

echo "=== karakuri resume while GitHub does not answer: the offers only"
touch "$T/gh-down"
set +e
out=$(resume --wait 1 2>&1)
status=$?
set -e
rm "$T/gh-down"
echo "$out"
check "fails, GitHub never answered" test "$status" = 1
check "offers the idle one, before it waits for GitHub" \
	grep -qxF "$idle: its Claude was lost while idle; its Claude session $(session_of "$idle") is offered on its prompt" <<<"$out"
check "its command is on its prompt" until_ok on_prompt "$idle" "$(the_command "$idle" bypass)"
check "once per shell: offered=<its shell's pid>" test "$(label "$idle" offered)" = "$(pid_of "$idle")"
check "the working ones wait for GitHub" test "$(grep -c 'lost while working; resumed once GitHub answers' <<<"$out")" = 2
check "nothing resumed" test "$(starts "$work")$(starts "$unknown")" = 11
check "the shell that is not zsh is not offered, and the report says so" \
	grep -qxF "$bash_tab: its Claude was lost while idle; its Claude session $(session_of "$bash_tab") is not offered, its shell is not zsh" <<<"$out"
check "the ended, role and running tabs are not named" test "$(grep -c "$ended\|$role\|$running" <<<"$out")" = 0

echo "=== karakuri resume: the working ones resumed"
out=$(resume --wait 5 2>&1)
echo "$out"
check "the working one is resumed" grep -qxF "$work: its Claude was lost while working; resumed its session $(session_of "$work")" <<<"$out"
check "in its shell, in its folder, with the bypass flag and the message" \
	test "$(last_args "$work")" = "$T/work
--dangerously-skip-permissions
--resume
$(session_of "$work")
$own_line"
check "it runs: the same session, at work" until_ok labelled "$work" working
check "once per boot: resumed=<boot id>/<session>" \
	test "$(label "$work" resumed)" = "$(</proc/sys/kernel/random/boot_id)/$(session_of "$work")"
check "the app flags it" test "$(hc get "$work" --json | jq -r '.labels["herdr.seen"]')" = 0
check "the unknown session is stuck, and offered" \
	grep -qxF "$unknown: cannot come back, session not found; never tried again; its Claude session $(session_of "$unknown") is offered on its prompt" <<<"$out"
check "labelled karakuri.claude.stuck" test "$(label "$unknown" stuck)" = "session not found"
check "its command is on its prompt" until_ok on_prompt "$unknown" "$(the_command "$unknown")"
check "the idle one is not offered again" test "$(grep -c "^$idle:" <<<"$out")" = 0
check "own tabs come first, then the role tabs' report" test "$(tail -n 1 <<<"$out")" = "karakuri resume: 1 agent(s) resumed"
check "the running one is left alone" test "$(starts "$running")" = 1

echo "=== karakuri fanout: the own-tab pass first, and nothing new"
out=$(fanout acme/widgets#1 2>&1)
echo "$out"
check "the stuck one is listed, not tried" \
	grep -qxF "$unknown: left as it is, its Claude session $(session_of "$unknown") could not come back (session not found)" <<<"$out"
check "before the effort's frontier" test "$(tail -n 1 <<<"$out")" = "karakuri fanout: nothing on the frontier of https://github.com/acme/widgets/issues/1"
check "nothing started: the stuck one tried once, the idle one never" test "$(starts "$work")$(starts "$unknown")$(starts "$idle")" = 221

echo "=== E. lost again in the same boot after its resume"
check "the resumed one is lost again" lose "$work"
out=$(resume --wait 5 2>&1)
echo "$out"
check "stuck, and offered" \
	grep -qxF "$work: cannot come back, lost again after its resume in this boot; never tried again; its Claude session $(session_of "$work") is offered on its prompt" <<<"$out"
check "not resumed again" test "$(starts "$work")" = 2
out=$(resume --wait 5 2>&1)
check "the next run leaves it" grep -qxF "$work: left as it is, its Claude session $(session_of "$work") could not come back (lost again after its resume in this boot)" <<<"$out"

echo "=== F. Ctrl+Z: a suspended Claude still exists"
fidle=$(tab zsh)
check "idle: Claude labelled" claude_in "$fidle" idle --dangerously-skip-permissions
fwork=$(tab zsh)
check "working: Claude labelled, at work" claude_in "$fwork" working --dangerously-skip-permissions
for t in "$fidle" "$fwork"; do
	hc keys "$t" ctrl+z >/dev/null
	check "$t: the shell in front" until_ok shell_in_front "$t"
	check "$t: its Claude is stopped" until_ok test "$(awk '{ print $3 }' "/proc/$(claude_pid "$t")/stat")" = T
done
out=$(resume --wait 5 2>&1)
echo "$out"
check "neither is offered nor resumed" test "$(grep -c "^$fidle:\|^$fwork:" <<<"$out")" = 0
check "nothing started" test "$(starts "$fidle")$(starts "$fwork")" = 11
hc send "$fidle" fg >/dev/null
check "fg brings the same Claude back" until_ok claude_in_front "$fidle"
kill -KILL "$(claude_pid "$fwork")"
check "the suspended working one, killed, is lost" until_ok shell_in_front "$fwork"
out=$(resume --wait 5 2>&1)
echo "$out"
check "and resumed" grep -qxF "$fwork: its Claude was lost while working; resumed its session $(session_of "$fwork")" <<<"$out"
check "the idle one, running again, is left alone" test "$(grep -c "^$fidle:" <<<"$out")" = 0

echo "=== G. a mark that cannot be written: nothing is typed, the run fails, the next run tries again"
gwork=$(tab zsh)
check "working: Claude labelled, at work" claude_in "$gwork" working
check "working: lost" lose "$gwork"
set +e
out=$(refusing karakuri.claude.resumed resume --wait 5 2>&1)
status=$?
set -e
echo "$out"
check "karakuri.claude.resumed refused: the run fails" test "$status" = 1
check "and says the next run tries again" \
	grep -qxF "$gwork: its Claude was lost while working; cannot mark its resume, the next run tries again" <<<"$out"
check "nothing typed: not resumed" test "$(starts "$gwork")" = 1
check "not marked" test "$(label "$gwork" resumed)$(label "$gwork" turn)" = working
out=$(resume --wait 5 2>&1)
check "the next run resumes it" \
	grep -qxF "$gwork: its Claude was lost while working; resumed its session $(session_of "$gwork")" <<<"$out"
check "once" test "$(starts "$gwork")" = 2

gmiss=$(tab zsh)
check "unknown: Claude labelled, at work" claude_in "$gmiss" working
check "unknown: lost" lose "$gmiss"
session_of "$gmiss" >>"$T/missing"
set +e
out=$(refusing karakuri.claude.stuck resume --wait 5 2>&1)
status=$?
set -e
echo "$out"
check "karakuri.claude.stuck refused: the run fails" test "$status" = 1
check "and says the next run tries again" \
	grep -qxF "$gmiss: cannot come back, session not found; cannot mark it stuck, the next run tries again" <<<"$out"
check "its resume was tried once" test "$(starts "$gmiss")" = 2
check "nothing offered while it is not marked" test "$(label "$gmiss" stuck)$(label "$gmiss" offered)" = ""
check "its shell in front" until_ok shell_in_front "$gmiss"
sleep 1
screen=$(hc read "$gmiss")
check "nothing on its prompt" test "$(grep -cF -- "print -z" <<<"$screen" || true)" = 0
out=$(resume --wait 5 2>&1)
echo "$out"
check "the next run marks it stuck, and offers it" \
	grep -qxF "$gmiss: cannot come back, lost again after its resume in this boot; never tried again; its Claude session $(session_of "$gmiss") is offered on its prompt" <<<"$out"
check "without a second resume" test "$(starts "$gmiss")" = 2
check "labelled stuck" test "$(label "$gmiss" stuck)" = "lost again after its resume in this boot"

echo "=== H. karakuri fanout while GitHub does not answer: the own-tab pass first"
hidle=$(tab zsh)
check "idle: Claude labelled" claude_in "$hidle" idle
check "idle: lost" lose "$hidle"
hwork=$(tab zsh)
check "working: Claude labelled, at work" claude_in "$hwork" working
check "working: lost" lose "$hwork"
touch "$T/gh-down"
set +e
out=$(fanout acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/gh-down"
echo "$out"
check "fails: the effort cannot be read" test "$status:$(tail -n 1 <<<"$out")" = "1:karakuri fanout: cannot read acme/widgets#1"
check "the idle one is offered first" \
	grep -qxF "$hidle: its Claude was lost while idle; its Claude session $(session_of "$hidle") is offered on its prompt" <<<"$out"
check "on its prompt" until_ok on_prompt "$hidle" "$(the_command "$hidle")"
check "the working one is resumed first" \
	grep -qxF "$hwork: its Claude was lost while working; resumed its session $(session_of "$hwork")" <<<"$out"
check "and runs" test "$(starts "$hwork")" = 2

echo "=== C, after a restart: the core stopped and started, as a reboot does"
hc server stop --json >/dev/null
hc server start --json >/dev/null
for t in "$idle" "$running" "$unknown"; do
	check "$t: a recovery shell" until_ok shell_in_front "$t"
done
out=$(resume --wait 5 2>&1)
echo "$out"
check "the idle one, in its new shell, is offered again" \
	grep -qxF "$idle: its Claude was lost while idle; its Claude session $(session_of "$idle") is offered on its prompt" <<<"$out"
check "on its prompt" until_ok on_prompt "$idle" "$(the_command "$idle" bypass)"
check "the one that was running, lost while idle, is offered" \
	grep -qxF "$running: its Claude was lost while idle; its Claude session $(session_of "$running") is offered on its prompt" <<<"$out"
check "the stuck one stays stuck" grep -qF "$unknown: left as it is" <<<"$out"
check "the ended and role tabs are not named" test "$(grep -c "^$ended:\|^$role:" <<<"$out")" = 0

echo "=== misuse"
out=$(fanout --own-offers acme/widgets#1 2>&1 || true)
check "--own-offers takes no effort" test "$out" = "karakuri fanout: --own-offers takes no effort: it offers in every own tab"

echo "=== what the hook wrote on stderr"
cat "$T/stderr" 2>/dev/null || true

echo "=== $fails failure(s)"
((fails == 0))
