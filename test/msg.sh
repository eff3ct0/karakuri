#!/usr/bin/env bash
# Script test of `karakuri msg` (libexec/msg.sh) against a real herdr-core started in scratch folders (its own
# HC_SESSION, HOME and XDG paths). Never touches a live core: the scratch core's socket is checked to be under the
# scratch folder before anything runs.
#   msg.sh <msg.sh> <herdr-core>
# shellcheck disable=SC2312,SC2310 # each check compares the output of what it runs: a command that fails fails the check
set -euo pipefail
msg=$1
core=$2

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config,state,data,home,got}
chmod 700 "$T/run"
E=(env -i HOME="$T/home" PATH="$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=msgtest MSG_TEST="$T")
# kcov, when it measures this test's coverage, follows the scripts bash runs through BASH_ENV, BASH_XTRACEFD and its
# KCOV_ variables.
for v in BASH_ENV BASH_XTRACEFD $(compgen -e | grep '^KCOV_' || true); do
	[[ -z ${!v:-} ]] || E+=("$v=${!v}")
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

hc() { "${E[@]}" "$core" "$@"; }
# karakuri msg, sent from the terminal given.
from() {
	local me=$1
	shift
	"${E[@]}" HC_TERMINAL_ID="$me" PATH="$(dirname "$core"):$PATH" bash "$msg" "$@"
}
# A terminal standing for an agent, with the labels given: it reports a status to the core as agents do (OSC 7501),
# writes each line it is sent to got/<its address>, and exits on `quit`, leaving a bare shell in its terminal, as the
# launcher of `karakuri fanout` does.
# shellcheck disable=SC2016 # expanded by the terminal's shells
agent() {
	local args=() l
	for l in "$@"; do args+=(--label "$l"); done
	hc run --bg --keep --no-parent --json "${args[@]}" -- sh -c '"$@"; exec sh -i' sh sh -c '
		printf "\033]7501;state=idle\033\\"
		while IFS= read -r l; do
			[ "$l" = quit ] && exit
			printf "%s\n" "$l" >>"$MSG_TEST/got/$HC_TERMINAL_ID"
		done' | jq -r .address
}
# Waits until the core reports a status for each terminal given: the agent is up.
up() {
	local t _
	for t in "$@"; do
		for _ in $(seq 50); do
			[[ $(hc get "$t" --json | jq -r '.status != null') == true ]] && break
			sleep 0.1
		done
	done
}
# What a terminal has been sent: waits a little for the last line to land.
got() {
	local _
	for _ in $(seq 25); do
		[[ ! -s $T/got/$1 || $(wc -l <"$T/got/$1") -lt ${2:-1} ]] || break
		sleep 0.2
	done
	cat "$T/got/$1" 2>/dev/null || true
}
received() { cat "$T"/got/* 2>/dev/null | wc -l; }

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

# The spaces and tabs as the app names them: two efforts' spaces and the machine's karakuri space. spX is in no
# document.
doc='{"spaces":[
  {"id":"spA","name":"alpha","folder":"/a","tabs":[{"id":"tbO","name":"orchestrator"},{"id":"tbW","name":"issue-2"},{"id":"tbO2","name":"other"}]},
  {"id":"spB","name":"beta","folder":"/b","tabs":[{"id":"tbBO","name":"orchestrator"},{"id":"tbBW","name":"issue-7"}]},
  {"id":"spK","name":"karakuri","folder":"/k","tabs":[{"id":"tbR","name":"resources"}]}]}'
jq -c --argjson v "$doc" -n '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: 0, value: $v}}' | hc connect >/dev/null

E1=https://github.com/acme/widgets/issues/1
orch=$(agent herdr.space=spA herdr.tab=tbO karakuri.role=orchestrator "karakuri.effort=$E1")
# Another effort's orchestrator in the same space: the effort label wins over the space.
orch2=$(agent herdr.space=spA herdr.tab=tbO2 karakuri.role=orchestrator karakuri.effort=https://github.com/acme/widgets/issues/9)
worker=$(agent herdr.space=spA herdr.tab=tbW karakuri.role=implementer "karakuri.effort=$E1")
# A space whose terminals carry no effort: its orchestrator is found by the space.
borch=$(agent herdr.space=spB herdr.tab=tbBO karakuri.role=orchestrator)
bworker=$(agent herdr.space=spB herdr.tab=tbBW karakuri.role=researcher)
resources=$(agent herdr.space=spK herdr.tab=tbR karakuri.role=resources)
# A worker of an effort with no orchestrator, in a space no document names, and a terminal in no tab, without a role.
lone=$(agent herdr.space=spX herdr.tab=tbX karakuri.role=hitl karakuri.effort=https://github.com/acme/widgets/issues/5)
bare=$(agent)
up "$orch" "$orch2" "$worker" "$borch" "$bworker" "$resources" "$lone" "$bare"

# A message as the addressee gets it: herdr-core wraps what a terminal sends in its own tag, which names the sender's
# terminal, where an answer goes.
as_got() { printf '<hc from="%s">%s</hc>' "$1" "$2"; }

echo "=== to the orchestrator of the caller's effort"
out=$(from "$worker" orchestrator need a decision: "A or B?")
echo "$out"
check "says where it went" test "$out" = "sent to $orch"
check "the orchestrator gets it, with the prefix" test "$(got "$orch")" = "$(as_got "$worker" "[from alpha/issue-2 implementer] need a decision: A or B?")"
check "the other effort's orchestrator, in the same space, gets nothing" test "$(got "$orch2")" = ""

echo "=== to the orchestrator of the caller's space, with no effort label"
from "$bworker" orchestrator "done: the findings are pushed"
check "the space's orchestrator gets it" test "$(got "$borch")" = "$(as_got "$bworker" "[from beta/issue-7 researcher] done: the findings are pushed")"

echo "=== to the resources agent"
from "$orch" resources "may I spread 3 more agents?"
check "the resources agent gets it, from any space" test "$(got "$resources")" = "$(as_got "$orch" "[from alpha/orchestrator orchestrator] may I spread 3 more agents?")"

echo "=== to a terminal, by its address"
from "$resources" "$orch" "hold heavy work for 10 minutes"
check "the answer reaches the address in the tag" test "$(got "$orch" 2 | tail -n 1)" = "$(as_got "$resources" "[from karakuri/resources resources] hold heavy work for 10 minutes")"
from "$orch" "$worker" "B. Go on."
check "an orchestrator answers its worker" test "$(got "$worker")" = "$(as_got "$orch" "[from alpha/orchestrator orchestrator] B. Go on.")"
from "$bare" "$bworker" "hello"
check "from a terminal in no tab and with no role: its address alone" test "$(got "$bworker")" = "$(as_got "$bare" "[from $bare] hello")"
from "$lone" "$worker" "hi"
check "from a space no document names: the ids" test "$(got "$worker" 2 | tail -n 1)" = "$(as_got "$lone" "[from spX/tbX hitl] hi")"

echo "=== two live addressees of one kind: the first, with a warning"
second=$(agent herdr.space=spK herdr.tab=tbR2 karakuri.role=resources)
up "$second"
out=$(from "$worker" resources "who watches?" 2>&1)
echo "$out"
check "warns, and names where it went" test "$out" = "karakuri msg: more than one live resources ($second); sending to $resources, the first
sent to $resources"
check "the first gets it" test "$(got "$resources" 2 | tail -n 1)" = "$(as_got "$worker" "[from alpha/issue-2 implementer] who watches?")"
check "the second gets nothing" test "$(got "$second")" = ""
hc keep "$second" --off >/dev/null
hc kill "$second" >/dev/null

echo "=== no live addressee: it fails with exit code 3 and sends nothing"
before=$(received)
# fail <exit code> <what it says> <from> <args>...
fail() {
	local code=$1 want=$2 out status
	shift 2
	set +e
	out=$(from "$@" 2>&1)
	status=$?
	set -e
	echo "$out"
	check "fails ($code): $want" test "$status" = "$code"
	check "says: $want" grep -qF "$want" <<<"$out"
}
fail 3 "no live orchestrator for the effort https://github.com/acme/widgets/issues/5; nothing sent" "$lone" orchestrator "anyone?"
stray=$(agent herdr.space=spK herdr.tab=tbZ)
up "$stray"
fail 3 "no live orchestrator in the space karakuri; nothing sent" "$stray" orchestrator "x"
fail 3 "neither a karakuri.effort nor a herdr.space label" "$bare" orchestrator "x"
fail 3 "no live orchestrator for the effort $E1; nothing sent" "$orch" orchestrator "to myself"
fail 3 "no live agent at t999; nothing sent" "$worker" t999 "x"
fail 1 "is this terminal; nothing sent" "$worker" "$worker" "x"
# An agent that exited, leaving the bare shell of its terminal: live, but with no status, and the text would run
# as a command there.
hc send "$resources" quit >/dev/null
for _ in $(seq 50); do
	[[ $(hc get "$resources" --json | jq -r .status) == null ]] && break
	sleep 0.1
done
check "the resources agent exited, its terminal a live shell" test "$(hc get "$resources" --json | jq -c '[.state, .status]')" = '["live",null]'
fail 3 "no live resources agent; nothing sent" "$orch" resources "x"
fail 3 "no live agent at $resources; nothing sent" "$orch" "$resources" "x"
# A terminal that finished.
hc keep "$orch" --off >/dev/null
hc kill "$orch" >/dev/null
for _ in $(seq 50); do
	[[ $(hc get "$orch" --json | jq -r .state) == finished ]] && break
	sleep 0.1
done
fail 3 "no live orchestrator for the effort $E1; nothing sent" "$worker" orchestrator "x"
fail 3 "no live agent at $orch; nothing sent" "$worker" "$orch" "x"
sleep 1
check "nothing was pasted into the bare shell" test "$(hc read "$resources" --json | jq -r .text | grep -cF '[from alpha/orchestrator orchestrator] x' || true)" = 0
check "nothing was sent by any of them" test "$(received)" = "$before"

echo "=== misuse"
for args in "" "orchestrator" "--bogus x" "orchestrator ' '"; do
	set +e
	eval "from \"\$worker\" $args" >/dev/null 2>&1
	status=$?
	set -e
	if ((status == 0)); then
		echo "FAIL: accepted: $args"
		fails=$((fails + 1))
	else echo "ok: refused: $args"; fi
done
out=$("${E[@]}" bash "$msg" orchestrator "x" 2>&1 || true)
check "outside herdr it refuses" grep -qF 'not in a herdr terminal' <<<"$out"
out=$(from t999 resources "x" 2>&1 || true)
check "from a terminal the core does not know it refuses" grep -qF 'herdr-core does not know this terminal (t999)' <<<"$out"
help=$(from "$worker" --help)
check "--help" test "${help%%$'\n'*}" = "Usage: karakuri msg <orchestrator|resources|<terminal>> <text>..."
sleep 1
check "still nothing sent" test "$(received)" = "$before"

echo "=== $fails failure(s)"
((fails == 0))
