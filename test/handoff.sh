#!/usr/bin/env bash
# Script test of `karakuri handoff` (libexec/handoff.sh) against a real herdr-core started in scratch folders (its own
# HC_SESSION, HOME and XDG paths), with the real `karakuri msg` and `karakuri fanout` beside it (fanout builds a
# role's task, from a fake gh), a stand-in `karakuri` on the PATH that the new own tabs run (it records its arguments),
# stand-in role templates and agents, and scratch git repos for the working trees a role tab checks. Never touches a live core: the scratch core's socket is checked to be under the scratch
# folder before anything runs.
#   handoff.sh <handoff.sh> <msg.sh> <fanout.sh> <herdr-core>
# shellcheck disable=SC2312,SC2310,SC2016 # each check compares the output of what it runs: a command that fails fails the
# check; backticks in single quotes are text
set -euo pipefail
handoff_sh=$1
msg=$2
fanout=$3
core=$4

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config/herdr-core/templates,state,data,home,bin,got,libexec,plain}
chmod 700 "$T/run"
# HC_READY_MS: how long the scratch core waits for a template's agent to be ready (60 s otherwise), so that a stuck
# agent fails fast. KARAKURI_HANDOFF_WATCH shortens the 60 s a new own-tab agent has to report.
E=(env -i HOME="$T/home" PATH="$T/bin:$(dirname "$core"):$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=handofftest HC_READY_MS=3000 HANDOFF_TEST="$T" HANDOFF_SH="$handoff_sh" KARAKURI_LIBEXEC="$T/libexec"
KARAKURI_HANDOFF_WATCH=5 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1)
# kcov, when it measures this test's coverage, follows the scripts bash runs through BASH_ENV, BASH_XTRACEFD and its
# KCOV_ variables.
for v in BASH_ENV BASH_XTRACEFD $(compgen -e | grep '^KCOV_' || true); do
	[[ -z ${!v:-} ]] || E+=("$v=${!v}")
done
fake_claude=
stop() {
	[[ -z $fake_claude ]] || kill "$fake_claude" 2>/dev/null || true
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

cp "$msg" "$T/libexec/msg.sh"
cp "$fanout" "$T/libexec/fanout.sh"
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T"/libexec/*.sh
chmod +x "$T"/libexec/*.sh

# The `karakuri` an own tab's new terminal runs: it writes its folder and its arguments, NUL-separated, where the test
# reads them, says it is idle, and keeps each line it is sent; with EXIT-NOW in its last argument it exits at once,
# and with SILENT it says nothing, like an agent at a dialog.
cat >"$T/bin/karakuri" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$PWD" >"$HANDOFF_TEST/cwd-$HC_TERMINAL_ID"
printf '%s\0' "$@" >"$HANDOFF_TEST/argv-$HC_TERMINAL_ID"
last=${*: -1}
[[ $last != *EXIT-NOW* ]] || exit 3
[[ $last == *SILENT* ]] || printf '\e]7501;state=idle\a'
while IFS= read -r line; do
  printf '%s\n' "$line" >>"$HANDOFF_TEST/input-$HC_TERMINAL_ID"
done
exec sleep 600
EOF
# gh, as fanout reads the effort: acme/widgets#1, a plain parent issue (not a wayfinder map).
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2" == "api repos/acme/widgets/issues/1" ]] || exit 1
echo '{"number": 1, "html_url": "https://github.com/acme/widgets/issues/1", "labels": [{"name": "plan"}]}'
EOF
# The role agents: fakeagent writes its folder, says it is idle and keeps each line it is sent, its first message among
# them; fakestuck says nothing, like an agent at a dialog.
cat >"$T/bin/fakeagent" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$PWD" >"$HANDOFF_TEST/cwd-$HC_TERMINAL_ID"
printf '\e]7501;state=idle\a'
while IFS= read -r line; do
  printf '%s\n' "$line" >>"$HANDOFF_TEST/input-$HC_TERMINAL_ID"
  printf '\e]7501;state=done\a'
done
exec sleep 600
EOF
cat >"$T/bin/fakestuck" <<'EOF'
#!/usr/bin/env bash
exec sleep 600
EOF
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T"/bin/*
chmod +x "$T"/bin/*
template() {
	printf -- '---\nname: %s\ndescription: test role %s\ncommand: %s %s\n---\nRole: `%s`.\n' "$1" "$1" "$2" "$1" "$1" \
		>"$T/config/herdr-core/templates/$1.md"
}
template implementer fakeagent
template orchestrator fakeagent
template hitl fakestuck

hc() { "${E[@]}" "$core" "$@"; }
g() {
	"${E[@]}" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t \
		GIT_COMMITTER_EMAIL=t@example.invalid git "$@" >/dev/null 2>&1
}
# karakuri handoff, from the terminal given, in the folder given.
from() {
	local me=$1 dir=$2
	shift 2
	(cd "$dir" && "${E[@]}" HC_TERMINAL_ID="$me" bash "$handoff_sh" "$@")
}
# A terminal standing for an agent, in the folder given, with the labels given: it reports a status to the core as
# agents do (OSC 7501), writes each line it is sent to got/<its address>, runs karakuri handoff itself on
# `handoff-here <file>` (its output in inner.out), and exits on `quit`. Kept, so a shell would take its place.
# shellcheck disable=SC2016 # expanded by the terminal's shells
agent() {
	local dir=$1 args=() l
	shift
	for l in "$@"; do args+=(--label "$l"); done
	hc run --bg --keep --no-parent --json --cwd "$dir" "${args[@]}" -- sh -c '"$@"; exec sh -i' sh sh -c '
		printf "\033]7501;state=idle\033\\"
		while IFS= read -r l; do
			[ "$l" = quit ] && exit
			case $l in
			"handoff-here "*)
				bash "$HANDOFF_SH" "${l#handoff-here }" >>"$HANDOFF_TEST/inner.out" 2>&1
				continue
				;;
			esac
			printf "%s\n" "$l" >>"$HANDOFF_TEST/got/$HC_TERMINAL_ID"
		done' | jq -r .address
}
up() {
	local t _
	for t in "$@"; do
		for _ in $(seq 50); do
			[[ $(hc get "$t" --json | jq -r '.status != null') == true ]] && break
			sleep 0.1
		done
	done
}
got() {
	local _
	for _ in $(seq 25); do
		[[ ! -s $T/got/$1 ]] || break
		sleep 0.2
	done
	cat "$T/got/$1" 2>/dev/null || true
}
waitfor() {
	local _
	for _ in $(seq 50); do
		[[ -s $1 ]] && break
		sleep 0.2
	done
}
doc() { echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"herdr-app"}}' | hc connect | jq -c 'select(.id == 1) | .result'; }
# The tabs of a space, as `<tab id>=<name>` lines, in order.
tabs_of() { doc | jq -r --arg s "$1" '.value.spaces[] | select(.id == $s) | .tabs[] | "\(.id)=\(.name)"'; }
# The terminals a tab shows.
shows() { doc | jq -c --arg t "$1" '[.value.spaces[].tabs[] | select(.id == $t) | .. | .terminal? // empty | strings]'; }
# A terminal's labels, as one sorted JSON object, without herdr.seen and where, which the core and the test move.
labels() { hc get "$1" --json | jq -cS '.labels | del(.["herdr.seen"], .where)'; }
label() { hc get "$1" --json | jq -r --arg k "$2" '.labels[$k] // empty'; }
# The terminals the core holds, finished ones too.
terminals() { hc ls --all --json | jq -r '[.terminals[].address] | sort | join(" ")'; }
# The live terminals in a tab named as given, from the document.
tab_terminal() { doc | jq -r --arg n "$1" '[.value.spaces[].tabs[] | select(.name == $n) | .. | .terminal? // empty | strings][0] // empty'; }
gone() {
	local _
	for _ in $(seq 50); do
		hc get "$1" --json >/dev/null 2>&1 || {
			echo gone
			return
		}
		sleep 0.2
	done
	hc get "$1" --json | jq -r .state
}
live() { [[ $(hc get "$1" --json | jq -r .state) == live ]]; }
# Runs karakuri handoff and checks that it fails with the code given, saying what is given. What it printed stays in
# $out.
refused() {
	local code=$1 want=$2 status
	shift 2
	set +e
	out=$(from "$@" 2>&1)
	status=$?
	set -e
	echo "$out"
	check "fails ($code): $want" test "$status" = "$code"
	check "says: $want" grep -qF "$want" <<<"$out"
}
# What a role's agent got as its first message: its template's body, a blank line, its task.
input_is() {
	local _
	for _ in $(seq 50); do
		[[ $(cat "$T/input-$1" 2>/dev/null) == "$2" ]] && return 0
		sleep 0.2
	done
	echo "got: $(cat "$T/input-$1" 2>/dev/null)"
	return 1
}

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

# A worktree with its origin, pushed.
g init --bare -b main "$T/origin.git"
g init -b agent/x "$T/wt"
echo one >"$T/wt/a"
g -C "$T/wt" add a
g -C "$T/wt" commit -m one
g -C "$T/wt" remote add origin "$T/origin.git"
g -C "$T/wt" push -u origin agent/x

# The summary: shell syntax that must reach the new session as it is written, a first line that reads as an option,
# and a trailing newline.
cat >"$T/summary.md" <<'EOF'
- State: `git log` shows $HOME and $(rm -rf /) as text; "quotes" and 'single' & | ; \back\slash
Next: see https://github.com/acme/widgets/pull/9, branch `agent/x`.
EOF
printf ' \n\t\n' >"$T/blank.md"

E1=https://github.com/acme/widgets/issues/1
T2=https://github.com/acme/widgets/issues/2
own=$(agent "$T/plain" herdr.space=spA herdr.tab=tbA karakuri.claude.bypass=1)
next=$(agent "$T/plain" herdr.space=spA herdr.tab=tbB)
loose=$(agent "$T/plain" herdr.space=spA herdr.tab=tbX)
orch=$(agent "$T/plain" herdr.space=spA herdr.tab=tbO karakuri.role=orchestrator "karakuri.effort=$E1" \
	"karakuri.prompt=keep {url} small")
worker=$(agent "$T/wt" herdr.space=spA herdr.tab=tbW karakuri.role=implementer "karakuri.effort=$E1" \
	"karakuri.ticket=$T2" "karakuri.prompt=keep {url} small")
inner=$(agent "$T/wt" herdr.space=spA herdr.tab=tbI karakuri.role=implementer "karakuri.effort=$E1" \
	karakuri.ticket=https://github.com/acme/widgets/issues/6)
stuckrole=$(agent "$T/wt" herdr.space=spA herdr.tab=tbH karakuri.role=hitl "karakuri.effort=$E1" \
	karakuri.ticket=https://github.com/acme/widgets/issues/7)
notemplate=$(agent "$T/wt" herdr.space=spA herdr.tab=tbR karakuri.role=researcher "karakuri.effort=$E1" \
	karakuri.ticket=https://github.com/acme/widgets/issues/8)
nospace=$(agent "$T/plain")
up "$own" "$next" "$loose" "$orch" "$worker" "$inner" "$stuckrole" "$notemplate" "$nospace"

# The document as the app writes it: one tab per terminal, apart from $loose, which no tab shows yet.
block() { jq -nc --arg t "$1" '{type: "block", id: "p\($t)", content: {terminal: $t}}'; }
tab() { jq -nc --arg id "$1" --arg name "$2" --argjson children "[$3]" '{id: $id, name: $name, root: {type: "row", id: $id, children: $children}}'; }
value=$(jq -nc \
	--argjson tA "$(tab tbA notes "$(block "$own")")" \
	--argjson tB "$(tab tbB scratch "$(block "$next")")" \
	--argjson tO "$(tab tbO orchestrator "$(block "$orch")")" \
	--argjson tW "$(tab tbW "#2 widgets" "$(block "$worker")")" \
	--argjson tI "$(tab tbI "#6 inner" "$(block "$inner")")" \
	--argjson tH "$(tab tbH "#7 names" "$(block "$stuckrole")")" \
	--argjson tR "$(tab tbR "#8 research" "$(block "$notemplate")")" '
	{spaces: [{id: "spA", name: "alpha", folder: "/a", tabs: [$tA, $tB, $tO, $tW, $tI, $tH, $tR]}]}')
jq -c --argjson v "$value" -n '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: 0, value: $v}}' | hc connect >/dev/null

echo "=== misuse"
help=$(from "$own" "$T/plain" --help)
check "--help" test "${help%%$'\n'*}" = "Usage: karakuri handoff <summary file> [--name <tab name>]"
for bad in "--bogus" "--name" "$T/summary.md $T/summary.md" ""; do
	set +e
	# shellcheck disable=SC2086 # each case is its words
	from "$own" "$T/plain" $bad >/dev/null 2>&1
	status=$?
	set -e
	check "misuse '${bad:-no arguments}': exit 2" test "$status" = 2
done
before=$(terminals)
out=$(cd "$T/plain" && "${E[@]}" bash "$handoff_sh" "$T/summary.md" 2>&1 || true)
check "outside herdr it refuses" grep -qF 'not in a herdr terminal (no $HC_TERMINAL_ID): nothing handed off' <<<"$out"
refused 1 "cannot read the summary file $T/missing.md: nothing handed off" "$own" "$T/plain" "$T/missing.md"
refused 1 "the summary file $T/blank.md is empty: nothing handed off" "$own" "$T/plain" "$T/blank.md"
refused 1 "herdr-core does not know this terminal (t999)" t999 "$T/plain" "$T/summary.md"
refused 1 "this terminal is in no herdr space" "$nospace" "$T/plain" "$T/summary.md"
# 40000 arrows: 40000 characters, 120000 bytes, over what one argument may hold.
printf '→%.0s' $(seq 40000) >"$T/big.md"
refused 1 "the summary file $T/big.md is over 100000 bytes: nothing handed off" "$own" "$T/plain" "$T/big.md"
child=$(hc run --bg --json --parent "$next" --cwd "$T/plain" --label herdr.space=spA -- sleep 600 | jq -r .address)
refused 1 "this terminal is an hc child of $next, which waits on it: only a tab nobody waits on hands off; nothing handed off" \
	"$child" "$T/plain" "$T/summary.md"
hc kill "$child" >/dev/null && hc rm "$child" >/dev/null
check "no terminal was started" test "$(terminals)" = "$before"

echo "=== an own tab"
out=$(from "$own" "$T/plain" "$T/summary.md")
echo "$out"
new=$(tab_terminal "notes →")
check "a new tab, named after this one" test -n "$new"
check "it says where the work went" test "$out" = "handed off to alpha / notes → ($new)
this tab stays open: the work goes on in notes →"
check "the new tab is right after the caller's" test "$(tabs_of spA | head -n 3 | paste -sd'|')" = \
	"tbA=notes|$(label "$new" herdr.tab)=notes →|tbB=scratch"
check "it shows the new terminal alone" test "$(shows "$(label "$new" herdr.tab)")" = "[\"$new\"]"
check "the new terminal is in the caller's space, with no karakuri label" test "$(labels "$new")" = \
	"$(jq -cS -n --arg t "$(label "$new" herdr.tab)" '{"herdr.space": "spA", "herdr.tab": $t}')"
waitfor "$T/argv-$new"
printf '%s\0' trust-clone claude --dangerously-skip-permissions -- "$(cat "$T/summary.md")"$'\n' >"$T/want-argv"
check "it runs karakuri trust-clone claude, bypassing as the caller does, on the summary byte for byte" \
	cmp "$T/argv-$new" "$T/want-argv"
check "in the caller's folder" test "$(cat "$T/cwd-$new")" = "$T/plain"
check "the caller lives on, its labels as they were" test "$(labels "$own")" = \
	'{"herdr.space":"spA","herdr.tab":"tbA","karakuri.claude.bypass":"1"}'
check "its tab stays" test "$(shows tbA)" = "[\"$own\"]"

echo "=== an own tab no tab shows, without bypass, with --name, its Claude started with --model"
# A process standing for the caller's Claude, as karakuri.claude.proc names it: <boot id>/<pid>/<start time>. Its argv
# is what handoff reads. It ends its sleep when it is ended, so that nothing it starts outlives the test; and should
# one outlive it anyway, it holds none of the descriptors it inherits (bats's output, a slot's lock): its stdio is
# /dev/null and it closes the rest.
SLEEP_PID_FILE="$T/fake-claude-sleep" bash -c 'for fd in /proc/$$/fd/*; do
	fd=${fd##*/}
	[[ $fd -le 2 ]] || eval "exec $fd>&-"
done
trap "kill \$! 2>/dev/null; exit" TERM
sleep 600 &
echo "$!" >"$SLEEP_PID_FILE"
wait' claude --model test-model >/dev/null 2>&1 </dev/null &
fake_claude=$!
read -r -a stat <<<"$(sed 's/.*) //' "/proc/$fake_claude/stat")"
hc label "$loose" "karakuri.claude.proc=$(cat /proc/sys/kernel/random/boot_id)/$fake_claude/${stat[19]}" >/dev/null
out=$(from "$loose" "$T/plain/" --name "fresh start" "$T/summary.md")
kill "$fake_claude" 2>/dev/null || true
wait "$fake_claude" 2>/dev/null || true
fake_claude=
echo "$out"
check "the stand-in for the caller's Claude leaves no sleep behind" \
	bash -c 'pid=$(cat "$1") && [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null' _ "$T/fake-claude-sleep"
new2=$(tab_terminal "fresh start")
check "a new tab, named as given" test -n "$new2"
check "last in the caller's space" test "$(tabs_of spA | tail -n 1)" = "$(label "$new2" herdr.tab)=fresh start"
waitfor "$T/argv-$new2"
printf '%s\0' trust-clone claude --model test-model -- "$(cat "$T/summary.md")"$'\n' >"$T/want-argv"
check "the caller's model, and no --dangerously-skip-permissions" cmp "$T/argv-$new2" "$T/want-argv"
check "the caller lives on" live "$loose"

echo "=== a new own-tab agent that exits at once, or says nothing"
before=$(terminals)
tabs_before=$(tabs_of spA)
printf 'EXIT-NOW\n' >"$T/exit.md"
refused 1 "the new agent exited at once (exit 3); the new agent is ended, nothing handed off" "$own" "$T/plain" "$T/exit.md"
check "it is removed" test "$(terminals)" = "$before"
check "and its tab gone from the document" test "$(tabs_of spA)" = "$tabs_before"
printf 'SILENT\n' >"$T/silent.md"
out=$(from "$own" "$T/plain" --name quiet "$T/silent.md" 2>&1)
echo "$out"
quiet=$(tab_terminal quiet)
check "a silent one is left for the person to see" grep -qF "$quiet has reported nothing for 5 s (stopped at a screen?): look at quiet" <<<"$out"
check "it lives" live "$quiet"
hc kill "$quiet" >/dev/null && hc rm "$quiet" >/dev/null

echo "=== a role tab with uncommitted or unpushed work"
before=$(terminals)
tabs_before=$(tabs_of spA)
worker_labels=$(labels "$worker")
echo two >>"$T/wt/a"
refused 1 "$T/wt has uncommitted changes: commit and push them, then run it again; nothing handed off" "$worker" "$T/wt" "$T/summary.md"
check "it lists them" grep -qF ' M a' <<<"$out"
g -C "$T/wt" commit -am two
refused 1 "$T/wt has 1 commit(s) on no remote: push them, then run it again; nothing handed off" "$worker" "$T/wt" "$T/summary.md"
check "it lists them" grep -qE '^[0-9a-f]+ two$' <<<"$out"
g -C "$T/wt" push
check "no terminal was started" test "$(terminals)" = "$before"
check "the document is as it was" test "$(tabs_of spA)" = "$tabs_before"
check "its labels are as they were" test "$(labels "$worker")" = "$worker_labels"
check "the orchestrator was told nothing" test "$(got "$orch")" = ""

echo "=== a role with no template, or one that does not take the summary"
refused 1 "no herdr-core template for its role, researcher; nothing handed off" "$notemplate" "$T/wt" "$T/summary.md"
refused 1 "hitl did not take the summary" "$stuckrole" "$T/wt" "$T/summary.md"
check "its new agent is ended" grep -qF "the new agent is ended, nothing handed off" <<<"$out"
check "nothing is left of either" test "$(terminals)" = "$before"
check "the document is as it was" test "$(tabs_of spA)" = "$tabs_before"
check "the stuck role's caller lives on, labelled as before" test "$(label "$stuckrole" karakuri.role)" = hitl

echo "=== a role tab"
out=$(from "$worker" "$T/wt" "$T/summary.md")
echo "$out"
role_new=$(tab_terminal "#2 widgets →")
check "a new tab, named after this one" test -n "$role_new"
check "it says what it did" test "$out" = "handed off to alpha / #2 widgets → ($role_new)
sent to $orch
its labels moved to $role_new
its tab is out of the herdr-app document
ending $worker: its session ends now"
lead_in="The session before you in this role handed off its work before its context window ran out. Carry on from its summary:"
task=$("${E[@]}" bash "$T/libexec/fanout.sh" --task "$role_new")
check "the task is what karakuri fanout gives the role: the ticket's skill, the slot rule, the words filled" \
	test "${task%%$'\n'*}|$(grep -c 'karakuri slot run -l' <<<"$task")|${task##*$'\n'}" = \
	"@user@ asks you to run the \`implement\` skill of mattpocock-skills on $T2, as if @user@ had typed \`/mattpocock-skills:implement $T2\`. It only starts from a typed slash command and the Skill tool refuses it, so read its SKILL.md (the newest version of \`~/.claude/plugins/cache/*/mattpocock-skills/*/skills/*/implement/SKILL.md\`) and follow it.|1|keep $T2 small"
check "the new agent got its role's body, that task, the lead-in and the summary as its first message" \
	input_is "$role_new" "$(printf 'Role: `implementer`.\n\n%s\n\n%s\n\n%s' "$task" "$lead_in" "$(cat "$T/summary.md")")"
check "in the caller's folder" test "$(cat "$T/cwd-$role_new")" = "$T/wt"
check "it carries the caller's karakuri labels" test "$(labels "$role_new")" = \
	"$(jq -cS -n --arg t "$(label "$role_new" herdr.tab)" --arg e "$E1" --arg k "$T2" \
		'{"herdr.space": "spA", "herdr.tab": $t, "karakuri.role": "implementer", "karakuri.effort": $e,
		  "karakuri.ticket": $k, "karakuri.prompt": "keep {url} small"}')"
check "the orchestrator is told, with the ticket and the new tab" test "$(got "$orch")" = \
	"$(printf '<hc from="%s">[from alpha/#2 widgets implementer] %s: handed off to #2 widgets → (%s)</hc>' "$worker" "$T2" "$role_new")"
check "the caller is ended and removed" test "$(gone "$worker")" = gone
check "the new tab takes the caller's place" test "$(tabs_of spA | grep -E '^tbO=|widgets|^tbI=' | paste -sd'|')" = \
	"tbO=orchestrator|$(label "$role_new" herdr.tab)=#2 widgets →|tbI=#6 inner"
check "one terminal per ticket" test "$(hc ls --json --label "karakuri.ticket=$T2" | jq -r '[.terminals[].address] | join(" ")')" = "$role_new"

echo "=== a role tab, from inside its own terminal"
hc send "$inner" "handoff-here $T/summary.md" >/dev/null
check "its terminal is ended and removed" test "$(gone "$inner")" = gone
cat "$T/inner.out"
inner_new=$(tab_terminal "#6 inner →")
check "a new tab took over" test "$(label "$inner_new" karakuri.ticket)" = https://github.com/acme/widgets/issues/6
check "the orchestrator is told" grep -qF "issues/6: handed off to #6 inner → ($inner_new)" <<<"$(got "$orch")"

echo "=== the orchestrator"
out=$(from "$orch" "$T/plain" "$T/summary.md")
echo "$out"
orch_new=$(tab_terminal orchestrator)
check "its new tab keeps the name orchestrator" test -n "$orch_new"
check "its first message: the body, the effort and its words, the lead-in, the summary" \
	input_is "$orch_new" "$(printf 'Role: `orchestrator`.\n\n%s\n\nkeep %s small\n\n%s\n\n%s' "$E1" "$E1" "$lead_in" "$(cat "$T/summary.md")")"
check "it tells nobody" grep -qxF "the orchestrator: nobody to tell" <<<"$out"
check "the new orchestrator carries its labels" test "$(label "$orch_new" karakuri.role)/$(label "$orch_new" karakuri.effort)/$(label "$orch_new" karakuri.prompt)" = \
	"orchestrator/$E1/keep {url} small"
check "the old one is ended and removed" test "$(gone "$orch")" = gone
check "one orchestrator for the effort" test "$(hc ls --json --label karakuri.role=orchestrator | jq -r '[.terminals[].address] | join(" ")')" = "$orch_new"

echo "=== $fails failure(s)"
((fails == 0))
