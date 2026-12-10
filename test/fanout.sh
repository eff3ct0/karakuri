#!/usr/bin/env bash
# Script test of `karakuri fanout` (libexec/fanout.sh) against a real herdr-core started in scratch folders (its own HC_SESSION, HOME and
# XDG paths), with fake gh, grove and agent. Never touches a live core: the scratch core's socket is checked to be
# under the scratch folder before anything runs.
#   test.sh <fanout.sh> <herdr-core>
# shellcheck disable=SC2312,SC2310 # each check compares the output of what it runs: a command that fails fails the check
set -euo pipefail
fanout=$1
core=$2

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config,state,data,home,bin,work,fix}
chmod 700 "$T/run"
E=(env -i HOME="$T/home" PATH="$T/bin:$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=fanouttest FANOUT_TEST="$T" REAL_CORE="$core")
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

# herdr-core as the script finds it: the real one, except that the test can make `run` fail, list the terminals it
# is given (the scratch core runs no Claude Code), or write the document first the way the app does when it adopts
# terminals it does not know: their space and tabs, unnamed.
cat >"$T/bin/herdr-core" <<'EOF'
#!/usr/bin/env bash
# Untraced: kcov's trace of a multi-line command, when it measures coverage, would reach what the script reads.
set +x
if [[ $1 == ls && -e $FANOUT_TEST/ls.json ]]; then
  cat "$FANOUT_TEST/ls.json"
  exit
fi
if [[ $1 == run && -e $FANOUT_TEST/fail-run ]]; then
  echo '{"error":{"kind":"spawn_failed"}}' >&2
  exit 1
fi
if [[ $1 == connect && -e $FANOUT_TEST/race ]]; then
  req=$(cat)
  if jq -e '.method == "doc.set"' <<<"$req" >/dev/null; then
    rm "$FANOUT_TEST/race"
    cur=$(echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"herdr-app"}}' |
      "$REAL_CORE" connect | jq -c 'select(.id == 1) | .result')
    jq -c --argjson cur "$cur" '[$cur.value.spaces[]?.id] as $spaces | [$cur.value.spaces[]?.tabs[]?.id] as $tabs
      | {jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: $cur.version,
          value: (.params.value | .spaces |= map((.id as $id | if any($spaces[]; . == $id) then . else .name = "" end)
            | .tabs |= map(.id as $id | if any($tabs[]; . == $id) then . else .name = "" end)))}}' <<<"$req" |
      "$REAL_CORE" connect >/dev/null
  fi
  printf '%s\n' "$req" | "$REAL_CORE" connect
  exit
fi
exec "$REAL_CORE" "$@"
EOF

# gh: the map acme/widgets#1 and its children, kept in files; claims are written back.
cat >"$T/fix/map.json" <<'EOF'
{"number": 1, "html_url": "https://github.com/acme/widgets/issues/1", "labels": [{"name": "wayfinder:map"}]}
EOF
cat >"$T/fix/subs.json" <<'EOF'
[
  {"number": 2, "html_url": "https://github.com/acme/widgets/issues/2", "state": "open", "assignees": [], "issue_dependencies_summary": {"blocked_by": 0}},
  {"number": 3, "html_url": "https://github.com/acme/widgets/issues/3", "state": "closed", "assignees": [], "issue_dependencies_summary": {"blocked_by": 0}},
  {"number": 4, "html_url": "https://github.com/acme/widgets/issues/4", "state": "open", "assignees": [], "issue_dependencies_summary": {"blocked_by": 1}},
  {"number": 5, "html_url": "https://github.com/acme/widgets/issues/5", "state": "open", "assignees": [{"login": "x"}], "issue_dependencies_summary": {"blocked_by": 0}},
  {"number": 6, "html_url": "https://github.com/acme/widgets/issues/6", "state": "open", "assignees": [], "issue_dependencies_summary": {"blocked_by": 0}}
]
EOF
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Untraced: kcov's trace of a multi-line command, when it measures coverage, would reach what the script reads.
set +x
F=$FANOUT_TEST/fix
echo "gh $*" >>"$FANOUT_TEST/gh.log"
case "$1 $2" in
  "api repos/acme/widgets/issues/1") cat "$F/map.json" ;;
  "api repos/acme/widgets/issues/1/sub_issues")
    if [[ -e $FANOUT_TEST/gh-fail ]]; then
      echo "gh: HTTP 502: Bad Gateway" >&2
      exit 1
    fi
    [[ $3 == --paginate && $4 == --jq ]] && jq -r "$5" "$F/subs.json"
    ;;
  "issue edit")
    [[ $4 == -R ]] || exit 1
    case $6 in
      --add-assignee) a='[{"login": "me"}]' ;;
      --remove-assignee) a='[]' ;;
      *) exit 1 ;;
    esac
    jq --arg url "https://github.com/$5/issues/$3" --argjson a "$a" \
      'map(if .html_url == $url then .assignees = $a else . end)' "$F/subs.json" >"$F/subs.new"
    mv "$F/subs.new" "$F/subs.json"
    ;;
  *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
esac
EOF
cat >"$T/bin/grove" <<'EOF'
#!/usr/bin/env bash
case "$1 $2" in
  "clone acme/widgets") echo "$FANOUT_TEST/work" ;;
  "clone acme/other") echo "$FANOUT_TEST/other" ;;
  *) exit 1 ;;
esac
EOF
mkdir -p "$T/other"
# The agent: writes the arguments it got where the test reads them, then waits like an agent.
cat >"$T/bin/fakeagent" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$PWD" "$@" >"$FANOUT_TEST/agent-$HC_TERMINAL_ID"
exec sleep 600
EOF
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T"/bin/*
chmod +x "$T"/bin/*

hc() { "${E[@]}" "$core" "$@"; }
run() { "${E[@]}" bash "$fanout" "$@"; }
doc() { echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"herdr-app"}}' | hc connect | jq -c 'select(.id == 1) | .result'; }
subs_unclaim() { jq 'map(if .number == 2 or .number == 6 then .assignees = [] else . end)' "$T/fix/subs.json" >"$T/fix/s" && mv "$T/fix/s" "$T/fix/subs.json"; }
agent_args() {
	local _
	for _ in $(seq 50); do
		[[ -s $T/agent-$1 ]] && break
		sleep 0.2
	done
	cat "$T/agent-$1" 2>/dev/null
}

hc server start --json >/dev/null
socket=$(hc server status --json | jq -r '.socket // empty')
[[ -z $socket || $socket == "$T"/* ]] || {
	echo "ABORT: the core answering is not the scratch one ($socket)"
	exit 1
}
[[ -S $T/run/herdr-core/fanouttest.sock || -n $(find "$T/run" -type s) ]] || {
	echo "ABORT: no scratch core socket under $T/run"
	exit 1
}

# A space that is already there, with a field this script does not know: it must come out as it went in.
seed='{"spaces":[{"id":"spseed","name":"seed","folder":"/seed","extra":{"kept":true},"tabs":[{"id":"tbseed","name":"keep me","root":{"type":"row","id":"tbseed","children":[{"type":"block","id":"pseed","content":{"terminal":"t1"}}]}}]}]}'
jq -c --argjson v "$seed" -n '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: 0, value: $v}}' | hc connect >/dev/null
seeded=$(doc | jq -c '.value.spaces[0]')

# The default prompt's second paragraph, as herdr-fanout writes it.
# shellcheck disable=SC2016 # the backticks are text for the agent
rule='Before every heavy job (devenv test, nix flake check, nix build, bats/kcov, sbt, cargo, docker, each side of a critic'"'"'s differential run) take a slot with `agent-slot run -l "<ticket>: <what>" -- <cmd>` (it may wait: run it in the background), and put this rule in every critic or subagent brief that runs heavy commands.'
wayfinder_prompt() { printf '/mattpocock-skills:wayfinder https://github.com/acme/widgets/issues/1 #%s\n\n%s' "$1" "$rule"; }

echo "=== --dry-run"
out=$(run --dry-run --space work --agent "$T/bin/fakeagent" acme/widgets#1)
echo "$out"
check "dry run lists the frontier, issue-2 and issue-6 only" \
	test "$(grep -c 'would claim' <<<"$out")" = 2
check "dry run counts the agents alive" grep -qx 'agents: 0 alive, at most 16, room for 16' <<<"$out"
check "dry run names the wayfinder prompt, with the slot rule" grep -qF "issue-2: would claim https://github.com/acme/widgets/issues/2 and run: $T/bin/fakeagent $(printf '%q' "$(wayfinder_prompt 2)")" <<<"$out"
check "dry run claims nothing" test "$(grep -c 'issue edit' "$T/gh.log" || true)" = 0
check "dry run starts nothing" test "$(hc ls --json | jq '.terminals | length')" = 0
check "dry run writes nothing" test "$(doc | jq .version)" = 1

echo "=== a new space by name, agents started from grove's clone"
run --space work --agent "$T/bin/fakeagent" https://github.com/acme/widgets/issues/1
d=$(doc)
space=$(jq -c '.value.spaces[] | select(.name == "work")' <<<"$d")
check "a space named work" test -n "$space"
check "its folder is grove's clone" test "$(jq -r .folder <<<"$space")" = "$T/work"
check "tabs issue-2 and issue-6, in map order" test "$(jq -c '[.tabs[].name]' <<<"$space")" = '["issue-2","issue-6"]'
check "the space already there is unchanged" test "$(jq -c '.value.spaces[] | select(.id == "spseed")' <<<"$d")" = "$seeded"
check "both tickets claimed" test "$(jq -c '[.[] | select(.assignees == [{"login": "me"}]) | .number]' "$T/fix/subs.json")" = '[2,6]'
for t in $(jq -r '.tabs[].root.children[0].content.terminal' <<<"$space"); do
	rec=$(hc get "$t" --json)
	tab=$(jq -r --arg t "$t" '.tabs[] | select(.root.children[0].content.terminal == $t)' <<<"$space")
	n=$(jq -r '.name | ltrimstr("issue-")' <<<"$tab")
	check "$t: labelled with the space and its tab" test "$(jq -r '.labels["herdr.space"] + " " + .labels["herdr.tab"]' <<<"$rec")" = "$(jq -r .id <<<"$space") $(jq -r .id <<<"$tab")"
	check "$t: kept and without a parent" test "$(jq -c '[.keep, .parent]' <<<"$rec")" = '[true,null]'
	check "$t: the tab's root is the tab's id" test "$(jq -r '.root.id == .id' <<<"$tab")" = true
	check "$t: the agent runs in grove's clone with the ticket's prompt" \
		test "$(agent_args "$t")" = "$T/work
$(wayfinder_prompt "$n")"
done

echo "=== again: nothing new on the frontier"
v=$(doc | jq .version)
out=$(run --space work --agent "$T/bin/fakeagent" acme/widgets#1)
echo "$out"
check "says so" grep -q 'nothing on the frontier' <<<"$out"
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== into the space of the tab it runs in, while the app writes the document first"
subs_unclaim
host=$(hc run --bg --json --label herdr.space=spseed --label herdr.tab=tbseed -- sleep 600 | jq -r .address)
touch "$T/race"
"${E[@]}" HC_TERMINAL_ID="$host" bash "$fanout" --cwd "$T/work" --prompt 'do {url} ({number} of {map})' --agent "$T/bin/fakeagent" acme/widgets#1
d=$(doc)
check "the race happened" test ! -e "$T/race"
seedspace=$(jq -c '.value.spaces[] | select(.id == "spseed")' <<<"$d")
check "tabs added to the seed space, named" test "$(jq -c '[.tabs[].name]' <<<"$seedspace")" = '["keep me","issue-2","issue-6"]'
check "its name, folder and unknown field kept" test "$(jq -c '[.name, .folder, .extra]' <<<"$seedspace")" = '["seed","/seed",{"kept":true}]'
check "no other new space" test "$(jq '.value.spaces | length' <<<"$d")" = 2
t=$(jq -r '.tabs[1].root.children[0].content.terminal' <<<"$seedspace")
check "the --prompt placeholders are filled" \
	test "$(agent_args "$t" | tail -n 1)" = "do https://github.com/acme/widgets/issues/2 (2 of https://github.com/acme/widgets/issues/1)"

echo "=== a new space the app adopted first, unnamed"
subs_unclaim
touch "$T/race"
run --space later --cwd "$T/work" --agent "$T/bin/fakeagent" acme/widgets#1
d=$(doc)
check "named by the script" test "$(jq -c '[.value.spaces[] | select(.name == "later") | .tabs[].name]' <<<"$d")" = '["issue-2","issue-6"]'
check "no unnamed space left" test "$(jq '[.value.spaces[] | select(.name == "")] | length' <<<"$d")" = 0

echo "=== an agent that does not start"
subs_unclaim
touch "$T/fail-run"
v=$(doc | jq .version)
set +e
out=$(run --space work --cwd "$T/work" --agent "$T/bin/fakeagent" --limit 1 acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/fail-run"
echo "$out"
check "fails" test "$status" = 1
check "--limit 1 tried issue-2 only, claimed then unclaimed" test "$(tail -n 2 "$T/gh.log")" = "gh issue edit 2 -R acme/widgets --add-assignee @me
gh issue edit 2 -R acme/widgets --remove-assignee @me"
check "unclaims it" test "$(jq -c '.[] | select(.number == 2) | .assignees' "$T/fix/subs.json")" = '[]'
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== GitHub fails"
touch "$T/gh-fail"
set +e
out=$(run --space work --cwd "$T/work" --agent "$T/bin/fakeagent" acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/gh-fail"
echo "$out"
check "fails" test "$status" = 1
check "says it could not read the map's tickets" grep -q 'cannot read the sub-issues of https://github.com/acme/widgets/issues/1' <<<"$out"
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== a ticket in another repo"
jq '(map(if .number == 2 or .number == 6 then .assignees = [{"login": "me"}] else . end)) + [{"number": 2,
  "html_url": "https://github.com/acme/other/issues/2", "state": "open", "assignees": [],
  "issue_dependencies_summary": {"blocked_by": 0}}]' "$T/fix/subs.json" >"$T/fix/s"
mv "$T/fix/s" "$T/fix/subs.json"
lines=$(wc -l <"$T/gh.log")
out=$(run --dry-run --space cross --agent "$T/bin/fakeagent" acme/widgets#1)
echo "$out"
check "dry run names the other repo's clone" grep -qF "other-issue-2: would claim https://github.com/acme/other/issues/2 and run in $T/home/git/acme/other:" <<<"$out"
run --space cross --agent "$T/bin/fakeagent" acme/widgets#1
d=$(doc)
space=$(jq -c '.value.spaces[] | select(.name == "cross")' <<<"$d")
check "its tab says which repo" test "$(jq -c '[.tabs[].name]' <<<"$space")" = '["other-issue-2"]'
check "the space's folder is the map's clone" test "$(jq -r .folder <<<"$space")" = "$T/work"
check "claimed in its own repo, and nothing else" test "$(tail -n +"$((lines + 1))" "$T/gh.log" | grep 'issue edit')" = \
	"gh issue edit 2 -R acme/other --add-assignee @me"
check "acme/widgets#2 untouched" test "$(jq -c '.[] | select(.html_url | endswith("widgets/issues/2")) | .assignees' "$T/fix/subs.json")" = '[{"login":"me"}]'
t=$(jq -r '.tabs[0].root.children[0].content.terminal' <<<"$space")
check "its agent starts in that repo's clone" test "$(agent_args "$t" | head -n 1)" = "$T/other"

echo "=== --max-agents: every live Claude Code session counts, idle ones too"
subs_unclaim
# 14 live Claude Code sessions: 12 at work and 2 done, idle but alive, holding their memory. What does not count:
# a finished terminal and a shell.
jq -n '{terminals: ([range(12) | {address: "t\(.)", agent: "claude-code", state: "live", status: "working"}]
  + [{address: "td1", agent: "claude-code", state: "live", status: "done"},
     {address: "td2", agent: "claude-code", state: "live", status: "done"},
     {address: "tf", agent: "claude-code", state: "finished"},
     {address: "tz", agent: "zsh", state: "live"}])}' >"$T/ls.json"
out=$(run --dry-run --space capped --cwd "$T/work" --agent "$T/bin/fakeagent" acme/widgets#1)
echo "$out"
check "dry run shows the arithmetic, the done sessions counted" grep -qx 'agents: 14 alive, at most 16, room for 2' <<<"$out"
check "dry run says the cap leaves room for 2 of 3" grep -qF 'room for 2 of the 3 tickets on the frontier' <<<"$out"
check "dry run lists 2, in map order" test "$(grep 'would claim' <<<"$out" | cut -d: -f1 | tr '\n' ' ')" = "issue-2 issue-6 "
jq '.terminals += [{address: "tx", agent: "claude-code", state: "live", status: "blocked"}]' "$T/ls.json" >"$T/ls.new"
mv "$T/ls.new" "$T/ls.json"
lines=$(wc -l <"$T/gh.log")
run --space capped --cwd "$T/work" --agent "$T/bin/fakeagent" acme/widgets#1
d=$(doc)
check "opens one tab, the first in map order" test "$(jq -c '[.value.spaces[] | select(.name == "capped") | .tabs[].name]' <<<"$d")" = '["issue-2"]'
check "claims that ticket only" test "$(tail -n +"$((lines + 1))" "$T/gh.log" | grep 'issue edit')" = \
	"gh issue edit 2 -R acme/widgets --add-assignee @me"
v=$(doc | jq .version)
lines=$(wc -l <"$T/gh.log")
set +e
out=$(run --space capped --cwd "$T/work" --agent "$T/bin/fakeagent" --max-agents 15 acme/widgets#1 2>&1)
status=$?
set -e
echo "$out"
check "a full machine opens nothing and exits 0" test "$status" = 0
check "says there is no room" grep -qF 'no room for another agent (--max-agents 15); nothing opened' <<<"$out"
check "claims nothing" test "$(tail -n +"$((lines + 1))" "$T/gh.log" | grep -c 'issue edit' || true)" = 0
check "writes nothing" test "$(doc | jq .version)" = "$v"
rm "$T/ls.json"

echo "=== misuse"
for args in "" "--space" "--limit 0 acme/widgets#1" "--max-agents 0 acme/widgets#1" "--max-agents x acme/widgets#1" "not-an-issue" "--bogus acme/widgets#1"; do
	# shellcheck disable=SC2086 # split on purpose
	if run $args >/dev/null 2>&1; then
		echo "FAIL: accepted: $args"
		fails=$((fails + 1))
	else echo "ok: refused: $args"; fi
done
subs_unclaim
out=$("${E[@]}" bash "$fanout" acme/widgets#1 2>&1 || true)
check "outside herdr without --space asks for one" grep -q 'not in a herdr tab: pass --space' <<<"$out"

echo "=== no herdr-core on the PATH"
# The package puts the declared core on the PATH; there is no other place to look, ~/.local/bin included.
mkdir -p "$T/nocore" "$T/home/.local/bin"
ln -s "$T/bin/herdr-core" "$T/home/.local/bin/herdr-core"
lines=$(wc -l <"$T/gh.log")
set +e
out=$("${E[@]}" PATH="$T/nocore" "$(command -v bash)" "$fanout" --space work acme/widgets#1 2>&1)
status=$?
set -e
check "it stops" test "$status" = 1
check "says the core is not on the PATH" grep -qx 'karakuri fanout: herdr-core not found on PATH' <<<"$out"
check "claims nothing" test "$(tail -n +"$((lines + 1))" "$T/gh.log" | grep -c 'issue edit' || true)" = 0

echo "=== $fails failure(s)"
((fails == 0))
