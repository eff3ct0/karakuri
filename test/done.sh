#!/usr/bin/env bash
# Script test of `karakuri done` (libexec/done.sh) against a real herdr-core started in scratch folders (its own
# HC_SESSION, HOME and XDG paths), with the real `karakuri msg` beside it and a stand-in for `karakuri fanout`, which
# records the refills it is asked for. Never touches a live core: the scratch core's socket is checked to be under the
# scratch folder before anything runs.
#   done.sh <done.sh> <msg.sh> <herdr-core>
# shellcheck disable=SC2312,SC2310 # each check compares the output of what it runs: a command that fails fails the check
set -euo pipefail
done_sh=$1
msg=$2
core=$3

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config,state,data,home,got,libexec,plain}
chmod 700 "$T/run"
E=(env -i HOME="$T/home" PATH="$(dirname "$core"):$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=donetest DONE_TEST="$T" DONE_SH="$done_sh" KARAKURI_LIBEXEC="$T/libexec"
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1)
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

# The subcommands done runs: the real msg, and a fanout that records who asked for a refill and with what, and fails
# while $T/refill-fails exists.
cp "$msg" "$T/libexec/msg.sh"
cat >"$T/libexec/fanout.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "$HC_TERMINAL_ID" "$KARAKURI_PROG" "$*" >>"$DONE_TEST/refills"
if [[ -e $DONE_TEST/refill-fails ]]; then
  echo "karakuri fanout: cannot read the sub-issues" >&2
  exit 1
fi
echo "agents: 3 alive, at most 16, room for 13"
EOF
# Its shebang names the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T/libexec/fanout.sh"
chmod +x "$T"/libexec/*.sh

hc() { "${E[@]}" "$core" "$@"; }
g() {
	"${E[@]}" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t \
		GIT_COMMITTER_EMAIL=t@example.invalid git "$@" >/dev/null 2>&1
}
# karakuri done, from the terminal given, in the folder given.
from() {
	local me=$1 dir=$2
	shift 2
	(cd "$dir" && "${E[@]}" HC_TERMINAL_ID="$me" bash "$done_sh" "$@")
}
# A terminal standing for an agent, in the folder given, with the labels given: it reports a status to the core as
# agents do (OSC 7501), writes each line it is sent to got/<its address>, runs karakuri done itself on `done-here`
# (its output in inner.out), and exits on `quit`. It runs in the launcher of `karakuri fanout`, kept, so a shell would
# take its place.
# shellcheck disable=SC2016 # expanded by the terminal's shells
agent() {
	local dir=$1 args=() l
	shift
	for l in "$@"; do args+=(--label "$l"); done
	hc run --bg --keep --no-parent --json --cwd "$dir" "${args[@]}" -- sh -c '"$@"; exec sh -i' sh sh -c '
		printf "\033]7501;state=idle\033\\"
		while IFS= read -r l; do
			[ "$l" = quit ] && exit
			if [ "$l" = done-here ]; then
				bash "$DONE_SH" "from inside" >>"$DONE_TEST/inner.out" 2>&1
				continue
			fi
			printf "%s\n" "$l" >>"$DONE_TEST/got/$HC_TERMINAL_ID"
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
received() { cat "$T"/got/* 2>/dev/null | wc -l; }
refills() { cat "$T/refills" 2>/dev/null || true; }
doc() { echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"herdr-app"}}' | hc connect | jq -c 'select(.id == 1) | .result'; }
# The tabs of the document, as <space>/<tab> lines.
tabs() { doc | jq -r '.value.spaces[] | .id as $s | .tabs[] | "\($s)/\(.id)"'; }
# The terminals a tab shows.
shows() { doc | jq -c --arg t "$1" '[.value.spaces[].tabs[] | select(.id == $t) | .. | .terminal? // empty | strings]'; }
# Whether a terminal is gone from the core, waiting for the helper that ends it: "gone", else its state.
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
# Runs karakuri done and checks that it fails with the code given, saying what is given.
# What it printed stays in $out.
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

# A worktree with its origin, pushed; and a local repo with no remote.
g init --bare -b main "$T/origin.git"
g init -b agent/x "$T/wt"
echo one >"$T/wt/a"
g -C "$T/wt" add a
g -C "$T/wt" commit -m one
g -C "$T/wt" remote add origin "$T/origin.git"
g -C "$T/wt" push -u origin agent/x
g init -b main "$T/local"
echo one >"$T/local/a"
g -C "$T/local" add a
g -C "$T/local" commit -m one

E1=https://github.com/acme/widgets/issues/1
E5=https://github.com/acme/widgets/issues/5
orch=$(agent "$T/plain" herdr.space=spA herdr.tab=tbO karakuri.role=orchestrator "karakuri.effort=$E1")
worker=$(agent "$T/wt" herdr.space=spA herdr.tab=tbW karakuri.role=implementer "karakuri.effort=$E1" \
	karakuri.ticket=https://github.com/acme/widgets/issues/2)
split=$(agent "$T/wt" herdr.space=spA herdr.tab=tbS karakuri.role=implementer "karakuri.effort=$E1" \
	karakuri.ticket=https://github.com/acme/widgets/issues/4)
side=$(agent "$T/plain" herdr.space=spA herdr.tab=tbS)
inner=$(agent "$T/wt" herdr.space=spA herdr.tab=tbI karakuri.role=implementer "karakuri.effort=$E1" \
	karakuri.ticket=https://github.com/acme/widgets/issues/6)
lone=$(agent "$T/local" herdr.space=spB herdr.tab=tbL karakuri.role=researcher "karakuri.effort=$E5" \
	karakuri.ticket=https://github.com/acme/widgets/issues/7)
noeffort=$(agent "$T/plain" herdr.space=spC herdr.tab=tbN karakuri.role=hitl)
resources=$(agent "$T/plain" herdr.space=spK herdr.tab=tbR karakuri.role=resources)
up "$orch" "$worker" "$split" "$side" "$inner" "$lone" "$noeffort" "$resources"

# The document as the app writes it: one tab per terminal, apart from tbS, split between two.
block() { jq -nc --arg t "$1" '{type: "block", id: "p\($t)", content: {terminal: $t}}'; }
tab() { jq -nc --arg id "$1" --arg name "$2" --argjson children "[$3]" '{id: $id, name: $name, root: {type: "row", id: $id, children: $children}}'; }
value=$(jq -nc \
	--argjson tO "$(tab tbO orchestrator "$(block "$orch")")" \
	--argjson tW "$(tab tbW "#2 widgets" "$(block "$worker")")" \
	--argjson tS "$(tab tbS "#4 split" "$(block "$split"),{\"type\":\"column\",\"id\":\"c\",\"children\":[$(block "$side")]}")" \
	--argjson tI "$(tab tbI "#6 inner" "$(block "$inner")")" \
	--argjson tL "$(tab tbL "#7 lone" "$(block "$lone")")" \
	--argjson tN "$(tab tbN hitl "$(block "$noeffort")")" \
	--argjson tR "$(tab tbR resources "$(block "$resources")")" '
	{spaces: [{id: "spA", name: "alpha", folder: "/a", tabs: [$tO, $tW, $tS, $tI]},
		{id: "spB", name: "beta", folder: "/b", tabs: [$tL]},
		{id: "spC", name: "gamma", folder: "/c", tabs: [$tN]},
		{id: "spK", name: "karakuri", folder: "/k", tabs: [$tR]}]}')
jq -c --argjson v "$value" -n '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: 0, value: $v}}' | hc connect >/dev/null
all_tabs=$(tabs)

as_got() { printf '<hc from="%s">%s</hc>' "$1" "$2"; }

echo "=== the resources agent never ends"
refused 1 "the resources agent never ends on its own" "$resources" "$T/plain" "nothing left"
check "its terminal lives" live "$resources"

echo "=== uncommitted work"
echo two >>"$T/wt/a"
refused 1 "$T/wt has uncommitted changes: commit and push them, then run it again; nothing ended" "$worker" "$T/wt"
check "it lists them" grep -qF ' M a' <<<"$out"
g -C "$T/wt" checkout -- a
echo new >"$T/wt/untracked"
refused 1 "$T/wt has uncommitted changes" "$worker" "$T/wt/"
rm "$T/wt/untracked"

echo "=== unpushed commits"
echo two >>"$T/wt/a"
g -C "$T/wt" commit -am two
refused 1 "$T/wt has 1 commit(s) on no remote: push them, then run it again; nothing ended" "$worker" "$T/wt"
check "it lists them" grep -qE '^[0-9a-f]+ two$' <<<"$out"
g -C "$T/wt" push

check "nothing was sent while it refused" test "$(received)" = 0
check "nothing was refilled while it refused" test "$(refills)" = ""
check "nothing was ended while it refused" live "$worker"
check "and no tab left the document" test "$(tabs)" = "$all_tabs"

echo "=== to a live orchestrator"
out=$(from "$worker" "$T/wt" "pull request" "#9 open")
echo "$out"
check "says what it did" test "$out" = "sent to $orch
its tab is out of the herdr-app document
ending $worker: its session ends now"
check "the orchestrator is told, with the ticket and the report" test "$(got "$orch")" = \
	"$(as_got "$worker" "[from alpha/#2 widgets implementer] https://github.com/acme/widgets/issues/2: done, pull request #9 open")"
check "no refill" test "$(refills)" = ""
check "its terminal is ended and removed" test "$(gone "$worker")" = gone
check "its tab is gone from the document" test "$(tabs | grep -c tbW || true)" = 0
check "every other tab stays" test "$(tabs)" = "$(grep -v tbW <<<"$all_tabs")"

echo "=== a tab that shows another terminal too"
from "$split" "$T/wt"
check "the orchestrator is told, with no report" test "$(got "$orch" | tail -n 1)" = \
	"$(as_got "$split" "[from alpha/#4 split implementer] https://github.com/acme/widgets/issues/4: done")"
check "its terminal is ended and removed" test "$(gone "$split")" = gone
check "the tab stays, showing the other terminal alone" test "$(shows tbS)" = "[\"$side\"]"
check "the other terminal lives" live "$side"

echo "=== from inside its own terminal"
hc send "$inner" done-here >/dev/null
check "its terminal is ended and removed" test "$(gone "$inner")" = gone
cat "$T/inner.out"
check "it said where it went" grep -qxF "sent to $orch" "$T/inner.out"
check "the orchestrator is told" test "$(got "$orch" | tail -n 1)" = \
	"$(as_got "$inner" "[from alpha/#6 inner implementer] https://github.com/acme/widgets/issues/6: done, from inside")"
check "its tab is gone from the document" test "$(tabs | grep -c tbI || true)" = 0
# The terminals the core holds, finished ones too, once the helpers have removed themselves.
left() {
	local want=$1 now _
	for _ in $(seq 25); do
		now=$(hc ls --all --json | jq -r '.terminals[].address' | sort | tr '\n' ' ')
		[[ $now != "$want" ]] || break
		sleep 0.2
	done
	echo "$now"
}
want=$(printf '%s\n' "$orch" "$side" "$lone" "$noeffort" "$resources" | sort | tr '\n' ' ')
check "no helper terminal is left behind" test "$(left "$want")" = "$want"

echo "=== no live orchestrator: the refill"
touch "$T/refill-fails"
refused 1 "the refill of $E5 failed; this terminal stays: run it again" "$lone" "$T/local" "findings pushed"
check "the refill was asked for" test "$(refills)" = "$lone|karakuri fanout|"
check "its terminal lives" live "$lone"
check "its tab stays" test "$(tabs | grep -c tbL)" = 1
rm "$T/refill-fails"
# A local repo with no remote has nothing to push: its commits do not stop it.
echo two >>"$T/local/a"
g -C "$T/local" commit -am two
out=$(from "$lone" "$T/local" "findings pushed" 2>&1)
echo "$out"
check "it says so, and refills" grep -qxF "refilling $E5 with karakuri fanout" <<<"$out"
check "the refill: karakuri fanout with no arguments, from its terminal" test "$(refills | tail -n 1)" = "$lone|karakuri fanout|"
check "its terminal is ended and removed" test "$(gone "$lone")" = gone
check "its tab is gone from the document" test "$(tabs | grep -c tbL || true)" = 0

echo "=== no orchestrator and no effort"
before=$(refills | wc -l)
out=$(from "$noeffort" "$T/plain" 2>&1)
echo "$out"
check "nothing to refill" grep -qxF "no effort to refill: this terminal has no karakuri.effort label" <<<"$out"
check "no refill" test "$(refills | wc -l)" = "$before"
check "its terminal is ended and removed" test "$(gone "$noeffort")" = gone

echo "=== the orchestrator of a finished effort"
before=$(received)
asked=$(refills | wc -l)
out=$(from "$orch" "$T/plain" "every ticket closed")
echo "$out"
check "tells nobody, refills nothing" test "${out%%$'\n'*}" = "the orchestrator of its effort: nobody to tell, nothing to refill"
check "nothing sent" test "$(received)" = "$before"
check "no refill" test "$(refills | wc -l)" = "$asked"
check "its terminal is ended and removed" test "$(gone "$orch")" = gone
check "what is left of the document" test "$(tabs | tr '\n' ' ')" = "spA/tbS spK/tbR "

echo "=== misuse"
help=$(from "$side" "$T/plain" --help)
check "--help" test "${help%%$'\n'*}" = "Usage: karakuri done [<report>...]"
set +e
from "$side" "$T/plain" --bogus >/dev/null 2>&1
status=$?
set -e
check "an unknown option: exit 2" test "$status" = 2
out=$(cd "$T/plain" && "${E[@]}" bash "$done_sh" 2>&1 || true)
check "outside herdr it refuses" grep -qF 'not in a herdr terminal' <<<"$out"
refused 1 "herdr-core does not know this terminal (t999)" t999 "$T/plain"
check "the other terminal still lives" live "$side"

echo "=== $fails failure(s)"
((fails == 0))
