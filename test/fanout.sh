#!/usr/bin/env bash
# Script test of `karakuri fanout` (libexec/fanout.sh) against a real herdr-core started in scratch folders (its own
# HC_SESSION, HOME and XDG paths), with fake gh, grove, role templates and agents. Never touches a live core: the
# scratch core's socket is checked to be under the scratch folder before anything runs.
#   test.sh <fanout.sh> <herdr-core>
# `karakuri msg` (msg.sh beside fanout.sh) runs between the tabs it starts, to show that they find each other.
# shellcheck disable=SC2312,SC2310,SC2016 # each check compares the output of what it runs: a command that fails fails the
# check; backticks in single quotes are text for the agents
set -euo pipefail
fanout=$1
core=$2

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config/herdr-core/templates,state,data,home,bin,work,fix}
chmod 700 "$T/run"
# HC_READY_MS: how long the scratch core waits for a template's agent to be ready (60 s otherwise), so that a stuck
# agent fails fast.
E=(env -i HOME="$T/home" PATH="$T/bin:$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=fanouttest HC_READY_MS=3000 FANOUT_TEST="$T" REAL_CORE="$core" KARAKURI_USER_NAME=Alice)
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
# is given (the scratch core runs no Claude Code), age a terminal's status by two hours, make the document write fail,
# or write the document first the way the app does when it adopts terminals it does not know: their space and tabs,
# unnamed.
cat >"$T/bin/herdr-core" <<'EOF'
#!/usr/bin/env bash
# Untraced: kcov's trace of a multi-line command, when it measures coverage, would reach what the script reads.
set +x
if [[ $# == 2 && $1 == ls && $2 == --json && -e $FANOUT_TEST/ls.json ]]; then
  cat "$FANOUT_TEST/ls.json"
  exit
fi
if [[ $1 == run && -e $FANOUT_TEST/fail-run ]]; then
  echo '{"error":{"kind":"spawn_failed"}}' >&2
  exit 1
fi
if [[ $1 == get && -e $FANOUT_TEST/old-$2 ]]; then
  "$REAL_CORE" "$@" | jq -c '.status_ms -= 7200000'
  exit "${PIPESTATUS[0]}"
fi
if [[ $1 == connect && ( -e $FANOUT_TEST/race || -e $FANOUT_TEST/doc-fail ) ]]; then
  req=$(cat)
  if jq -e '.method == "doc.set"' <<<"$req" >/dev/null; then
    if [[ -e $FANOUT_TEST/doc-fail ]]; then
      echo '{"jsonrpc":"2.0","id":1,"error":{"code":-32000,"message":"disk full","data":{"kind":"io_error"}}}'
      exit
    fi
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

# gh: every issue in one file, each sub-issue naming its parent; claims are written back. The wayfinder map
# acme/widgets#1, the plain parents acme/widgets#10, acme/widgets#20 and acme/widgets#30.
w=https://github.com/acme/widgets/issues
jq -n --arg w "$w" '
  def issue($n; $title; $labels): {number: $n, html_url: "\($w)/\($n)", title: $title, state: "open", assignees: [],
    labels: [$labels[] | {name: .}], issue_dependencies_summary: {blocked_by: 0}, parent: "\($w)/1"};
  [(issue(1; "Map"; ["wayfinder:map"]) | del(.parent)),
   issue(2; "Spread prepared work by role"; ["wayfinder:task"]),
   (issue(3; "Done already"; ["wayfinder:task"]) | .state = "closed"),
   (issue(4; "Blocked"; ["wayfinder:task"]) | .issue_dependencies_summary.blocked_by = 1),
   (issue(5; "Taken"; ["wayfinder:task"]) | .assignees = [{login: "x"}]),
   issue(6; "Names"; ["wayfinder:grilling"]),
   issue(7; "A-very-long-single-word-title-that-fits-nowhere"; ["wayfinder:research"]),
   issue(8; "Untyped"; ["needs-triage"]),
   (issue(10; "Plan"; []) | del(.parent)),
   (issue(11; "Fix it"; ["ready-for-agent"]) | .parent = "\($w)/10"),
   (issue(12; "Ask"; ["needs-info"]) | .parent = "\($w)/10"),
   (issue(20; "Gone"; []) | del(.parent)),
   (issue(21; "Lone"; ["ready-for-agent"]) | .parent = "\($w)/20"),
   (issue(30; "Busy"; []) | del(.parent)),
   (issue(31; "Later"; ["ready-for-agent"]) | .parent = "\($w)/30")]' >"$T/fix/issues.json"
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Untraced: kcov's trace of a multi-line command, when it measures coverage, would reach what the script reads.
set +x
F=$FANOUT_TEST/fix/issues.json
echo "gh $*" >>"$FANOUT_TEST/gh.log"
assign() {
  jq --arg url "$1" --argjson a "$2" 'map(if .html_url == $url then .assignees = $a else . end)' "$F" >"$F.new"
  mv "$F.new" "$F"
}
if [[ "$1 $2 $3 $4" == "api user --jq .login" ]]; then
  echo me
elif [[ "$1 $2 $4 $6" == "issue comment -R --body" ]]; then
  echo "commented on $5#$3" >>"$FANOUT_TEST/comments.log"
elif [[ $1 == api && $2 =~ ^repos/([^/]+/[^/]+)/issues/([0-9]+)/sub_issues$ ]]; then
  if [[ -e $FANOUT_TEST/gh-fail ]]; then
    echo "gh: HTTP 502: Bad Gateway" >&2
    exit 1
  fi
  [[ $3 == --paginate && $4 == --jq ]] || exit 1
  jq -r --arg p "https://github.com/${BASH_REMATCH[1]}/issues/${BASH_REMATCH[2]}" "map(select(.parent == \$p)) | $5" "$F"
  # Another session claims a ticket right after this read.
  for s in "$FANOUT_TEST"/steal-*; do
    [[ -e $s ]] || continue
    assign "https://github.com/acme/widgets/issues/${s##*-}" '[{"login": "other"}]'
    rm "$s"
  done
elif [[ $1 == api && $2 =~ ^repos/([^/]+/[^/]+)/issues/([0-9]+)$ ]]; then
  jq -e --arg url "https://github.com/${BASH_REMATCH[1]}/issues/${BASH_REMATCH[2]}" '.[] | select(.html_url == $url)' "$F" ||
    { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
elif [[ "$1 $2 $4" == "issue edit -R" ]]; then
  case $6 in
    --add-assignee) a='[{"login": "me"}]' ;;
    --remove-assignee) a='[]' ;;
    *) exit 1 ;;
  esac
  assign "https://github.com/$5/issues/$3" "$a"
else
  echo "fake gh: unexpected: $*" >&2
  exit 1
fi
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
# The agents. fakeagent writes the folder and arguments it got where the test reads them, says it is idle, and
# keeps each line it is sent, as done; fakeworking says it is working; fakestuck says nothing, like an agent at a
# dialog.
cat >"$T/bin/fakeagent" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$PWD" "$@" >"$FANOUT_TEST/agent-$HC_TERMINAL_ID"
printf '\e]7501;state=idle\a'
while IFS= read -r line; do
  printf '%s\n' "$line" >>"$FANOUT_TEST/input-$HC_TERMINAL_ID"
  printf '\e]7501;state=done\a'
done
exec sleep 600
EOF
cat >"$T/bin/fakeworking" <<'EOF'
#!/usr/bin/env bash
printf '\e]7501;state=working\a'
exec sleep 600
EOF
cat >"$T/bin/fakestuck" <<'EOF'
#!/usr/bin/env bash
exec sleep 600
EOF
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T"/bin/*
chmod +x "$T"/bin/*
# The role templates, as a machine puts them where herdr-core reads them.
template() {
	printf -- '---\nname: %s\ndescription: test role %s\ncommand: %s %s\n---\nRole: `%s`.\n' "$1" "$1" "$2" "$1" "$1" \
		>"$T/config/herdr-core/templates/$1.md"
}
for role in hitl researcher implementer orchestrator resources; do template "$role" fakeagent; done

hc() { "${E[@]}" "$core" "$@"; }
run() { "${E[@]}" bash "$fanout" "$@"; }
# karakuri msg, sent from the terminal given.
msg() {
	local me=$1
	shift
	"${E[@]}" HC_TERMINAL_ID="$me" bash "${fanout%/*}/msg.sh" "$@"
}
doc() { echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"herdr-app"}}' | hc connect | jq -c 'select(.id == 1) | .result'; }
issue() { jq -c --arg url "$w/$1" '.[] | select(.html_url == $url)' "$T/fix/issues.json"; }
claimed() { jq -c '[.[] | select(.assignees == [{"login": "me"}]) | .html_url | ltrimstr("https://github.com/")]' "$T/fix/issues.json"; }
unclaim() {
	jq 'map(if any(.assignees[]; .login == "me" or .login == "other" or .login == "all") then .assignees = [] else . end)' \
		"$T/fix/issues.json" >"$T/fix/i" && mv "$T/fix/i" "$T/fix/issues.json"
}
claim_all() { jq 'map(if .number > 1 and .assignees == [] then .assignees = [{"login": "all"}] else . end)' "$T/fix/issues.json" >"$T/fix/i" && mv "$T/fix/i" "$T/fix/issues.json"; }
edits_since() { tail -n +"$(($1 + 1))" "$T/gh.log" | grep 'issue edit' || true; }
waitfor() {
	local _
	for _ in $(seq 50); do
		[[ -s $1 ]] && break
		sleep 0.2
	done
}
agent_args() {
	waitfor "$T/agent-$1"
	cat "$T/agent-$1" 2>/dev/null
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
labelled() { hc ls --all --json --label "$1" | jq -r '[.terminals[].address] | join(" ")'; }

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
seed='{"spaces":[{"id":"spseed","name":"seed","folder":"/seed","extra":{"kept":true},"tabs":[{"id":"tbseed","name":"keep me","root":{"type":"row","id":"tbseed","children":[{"type":"block","id":"pseed","content":{"terminal":"tseed"}}]}}]}]}'
jq -c --argjson v "$seed" -n '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: 0, value: $v}}' | hc connect >/dev/null
seeded=$(doc | jq -c '.value.spaces[0]')

# Each ticket's task: its skill, the rule for heavy jobs, and any words given.
# shellcheck disable=SC2016 # the backticks are text for the agent
rule='Before every heavy job (devenv test, nix flake check, nix build, bats/kcov, sbt, cargo, docker, each side of a critic'"'"'s differential run) take a slot with `karakuri slot run -l "<ticket>: <what>" -- <cmd>` (it may wait: run it in the background), and put this rule in every critic or subagent brief that runs heavy commands.'
# The skill is named in words, never as a slash command: Claude Code would not run one there.
skill_task() {
	# shellcheck disable=SC2016 # the backticks are text for the agent
	printf 'Alice asks you to run the `%s` skill of mattpocock-skills on %s, as if Alice had typed `/mattpocock-skills:%s %s`. It only starts from a typed slash command and the Skill tool refuses it, so read its SKILL.md (the newest version of `~/.claude/plugins/cache/*/mattpocock-skills/*/skills/*/%s/SKILL.md`) and follow it.' \
		"$1" "$2" "$1" "$2" "$1"
}
wayfinder_task() { printf '%s\n\n%s' "$(skill_task wayfinder "$w/1 #$1")" "$rule"; }
first_message() { printf 'Role: `%s`.\n\n%s' "$1" "$2"; }

echo "=== --dry-run"
out=$(run --dry-run --space work acme/widgets#1)
echo "$out"
check "dry run lists the roles of the frontier: #2, #6 and #7" \
	test "$(grep 'would claim' <<<"$out" | cut -d: -f1 | tr '\n' '|')" = "#2 Spread prepared work by|#6 Names|#7|"
check "dry run counts the agents alive" grep -qx 'agents: 0 alive, at most 16, room for 16' <<<"$out"
check "dry run counts the agents working" grep -qx 'working: 0, researcher and implementer start while fewer than 6' <<<"$out"
check "dry run names the role and the wayfinder task, with the slot rule" \
	grep -qxF "#2 Spread prepared work by: would claim $w/2 and start implementer: $(printf '%q' "$(wayfinder_task 2)")" <<<"$out"
check "a grilling ticket goes to hitl, a research ticket to researcher" \
	test "$(grep 'would claim' <<<"$out" | sed 's/.* and start \([a-z]*\):.*/\1/' | tr '\n' ' ')" = "implementer hitl researcher "
check "a ticket with no role is reported with its labels" \
	grep -qxF "#8 Untyped: not spread, no role for its labels (needs-triage): $w/8" <<<"$out"
check "dry run would start the effort's orchestrator first, in its space" \
	test "$(grep -m 1 -n ': would ' <<<"$out")" = "$(grep -n -xF 'orchestrator: would start it in work / orchestrator' <<<"$out")"
check "and the machine's resources agent, in the space karakuri" grep -qxF 'resources: would start it in karakuri / resources' <<<"$out"
check "dry run claims nothing" test "$(grep -c 'issue edit' "$T/gh.log" || true)" = 0
check "dry run starts nothing" test "$(hc ls --json | jq '.terminals | length')" = 0
check "dry run writes nothing" test "$(doc | jq .version)" = 1

echo "=== a new effort without --space"
set +e
out=$(run acme/widgets#1 2>&1)
status=$?
set -e
echo "$out"
check "fails" test "$status" = 1
check "asks for --space" grep -qxF "karakuri fanout: $w/1 has no space yet: pass --space <name>" <<<"$out"
check "claims nothing" test "$(grep -c 'issue edit' "$T/gh.log" || true)" = 0

echo "=== a new space by name, each role started from grove's clone"
out=$(run --space work https://github.com/acme/widgets/issues/1)
echo "$out"
d=$(doc)
space=$(jq -c '.value.spaces[] | select(.name == "work")' <<<"$d")
work=$(jq -r .id <<<"$space")
check "a space named work" test -n "$space"
check "its folder is grove's clone" test "$(jq -r .folder <<<"$space")" = "$T/work"
check "the orchestrator's tab first, then the tabs named #<n> <title>, cut at a word to fit 28 characters, in map order" \
	test "$(jq -c '[.tabs[].name]' <<<"$space")" = '["orchestrator","#2 Spread prepared work by","#6 Names","#7"]'
check "the space already there is unchanged" test "$(jq -c '.value.spaces[] | select(.id == "spseed")' <<<"$d")" = "$seeded"
check "the three tickets claimed, the one without a role not" test "$(claimed)" = '["acme/widgets/issues/2","acme/widgets/issues/6","acme/widgets/issues/7"]'
check "reports the one without a role" grep -qF "#8 Untyped: not spread, no role" <<<"$out"
orch=$(jq -r '.tabs[0].root.children[0].content.terminal' <<<"$space")
check "reports the orchestrator's tab" grep -qxF "orchestrator: work / orchestrator ($orch), started" <<<"$out"
rec=$(hc get "$orch" --json)
check "the orchestrator: labelled with its space, its tab, its effort and its role, and no ticket" \
	test "$(jq -c '.labels | [.["herdr.space"], .["herdr.tab"], .["karakuri.effort"], .["karakuri.role"], .["karakuri.ticket"], .["karakuri.prompt"]]' <<<"$rec")" = "[\"$work\",$(jq -c '.tabs[0].id' <<<"$space"),\"$w/1\",\"orchestrator\",null,null]"
check "the orchestrator: its template, started kept and without a parent, in grove's clone" \
	test "$(jq -c '[.template, .keep, .parent]' <<<"$rec") $(agent_args "$orch" | head -n 1)" = "[\"orchestrator\",true,null] $T/work"
check "the orchestrator: its first message is its body and the effort" input_is "$orch" "$(first_message orchestrator "$w/1")"
kspace=$(jq -c '.value.spaces[] | select(.name == "karakuri")' <<<"$d")
res=$(jq -r '.tabs[0].root.children[0].content.terminal' <<<"$kspace")
check "the space karakuri, made in the effort's clone, with the one tab resources" \
	test "$(jq -c '[.folder, [.tabs[].name]]' <<<"$kspace")" = "[\"$T/work\",[\"resources\"]]"
check "reports the resources agent's tab" grep -qxF "resources: karakuri / resources ($res), started" <<<"$out"
rec=$(hc get "$res" --json)
check "the resources agent: labelled with its space, its tab and its role, no effort nor ticket" \
	test "$(jq -c '.labels | [.["herdr.space"], .["herdr.tab"], .["karakuri.role"], .["karakuri.effort"], .["karakuri.ticket"]]' <<<"$rec")" = "[$(jq -c '.id' <<<"$kspace"),$(jq -c '.tabs[0].id' <<<"$kspace"),\"resources\",null,null]"
check "the resources agent: its template, kept" test "$(jq -c '[.template, .keep]' <<<"$rec")" = '["resources",true]'
check "the resources agent: its first message is its body and its task" \
	input_is "$res" "$(first_message resources "Measure this machine now, then answer the orchestrators as they write to you.")"
for t in $(jq -r '.tabs[1:][].root.children[0].content.terminal' <<<"$space"); do
	rec=$(hc get "$t" --json)
	tab=$(jq -c --arg t "$t" '.tabs[] | select(.root.children[0].content.terminal == $t)' <<<"$space")
	n=$(jq -r '.name | ltrimstr("#") | split(" ")[0]' <<<"$tab")
	role=$(jq -r '.labels["karakuri.role"]' <<<"$rec")
	check "$t: labelled with the space and its tab" test "$(jq -r '.labels["herdr.space"] + " " + .labels["herdr.tab"]' <<<"$rec")" = "$work $(jq -r .id <<<"$tab")"
	check "$t: labelled with its effort, ticket and role, and no words" \
		test "$(jq -c '.labels | [.["karakuri.effort"], .["karakuri.ticket"], .["karakuri.prompt"]]' <<<"$rec")" = "[\"$w/1\",\"$w/$n\",null]"
	check "$t: its role's template, started kept and without a parent" test "$(jq -c '[.template, .keep, .parent]' <<<"$rec")" = "[\"$role\",true,null]"
	check "$t: the tab's root is the tab's id" test "$(jq -r '.root.id == .id' <<<"$tab")" = true
	check "$t: the template's command runs in grove's clone, with no shell around it" test "$(agent_args "$t")" = "$T/work
$role"
	check "$t: its first message is the role's body and the ticket's task" input_is "$t" "$(first_message "$role" "$(wayfinder_task "$n")")"
done
echo "=== --task: the task a terminal it started was given, as \`karakuri handoff\` asks for it"
v=$(doc | jq .version)
edits=$(grep -c 'issue edit' "$T/gh.log" || true)
for t in $(jq -r '.tabs[1:][].root.children[0].content.terminal' <<<"$space"); do
	n=$(jq -r --arg t "$t" '.tabs[] | select(.root.children[0].content.terminal == $t) | .name | ltrimstr("#") | split(" ")[0]' <<<"$space")
	check "$t: --task prints the ticket's task, as its first message has it" test "$(run --task "$t")" = "$(wayfinder_task "$n")"
done
check "the orchestrator: --task prints the effort" test "$(run --task "$orch")" = "$w/1"
check "the resources agent: --task prints its task" \
	test "$(run --task "$res")" = "Measure this machine now, then answer the orchestrators as they write to you."
check "--task claims nothing" test "$(grep -c 'issue edit' "$T/gh.log" || true)" = "$edits"
check "--task writes nothing" test "$(doc | jq .version)" = "$v"
set +e
out=$(run --task "$orch" acme/widgets#1 2>&1)
status=$?
set -e
check "--task with an effort: fails" test "$status/$out" = "1/karakuri fanout: --task takes no effort and no other mode"
bare=$(hc run --bg --json -- sleep 600 | jq -r .address)
set +e
out=$(run --task "$bare" 2>&1)
status=$?
set -e
check "--task of a terminal with no role: fails" test "$status/$out" = "1/karakuri fanout: $bare has no karakuri.role label: no role, no task"
hc kill "$bare" >/dev/null && hc rm "$bare" >/dev/null

check "#2 is an implementer, #6 hitl, #7 a researcher" \
	test "$(for n in 2 6 7; do hc get "$(labelled "karakuri.ticket=$w/$n")" --json | jq -r '.labels["karakuri.role"]'; done | tr '\n' ' ')" = "implementer hitl researcher "

echo "=== karakuri msg between the tabs it started"
impl=$(labelled "karakuri.ticket=$w/2")
out=$(msg "$impl" orchestrator need a decision: "A or B?")
check "a worker reaches its effort's orchestrator" test "$out" = "sent to $orch"
check "which gets it with the worker's tab and role" \
	input_is "$orch" "$(first_message orchestrator "$w/1")"$'\n'"<hc from=\"$impl implementer\">[from work/#2 Spread prepared work by implementer] need a decision: A or B?</hc>"
out=$(msg "$orch" resources "may I spread 3 more agents?")
check "the orchestrator reaches the resources agent" test "$out" = "sent to $res"
check "which gets it from the orchestrator's tab" \
	input_is "$res" "$(first_message resources "Measure this machine now, then answer the orchestrators as they write to you.")"$'\n'"<hc from=\"$orch orchestrator\">[from work/orchestrator orchestrator] may I spread 3 more agents?</hc>"
out=$(msg "$res" "$orch" "hold heavy work")
check "the resources agent answers the orchestrator's terminal" test "$out" = "sent to $orch"
stray=$(hc run --bg --json --label karakuri.role=implementer --label "karakuri.effort=$w/99" -- fakeagent | jq -r .address)
waitfor "$T/agent-$stray"
set +e
out=$(msg "$stray" orchestrator "anyone?" 2>&1)
status=$?
set -e
check "an effort with no live orchestrator: exit 3, and nothing sent" \
	test "$status:$out" = "3:karakuri msg: no live orchestrator for the effort $w/99; nothing sent"
hc kill "$stray" >/dev/null
hc rm "$stray" >/dev/null

echo "=== again: nothing new with a role"
v=$(doc | jq .version)
out=$(run --space work acme/widgets#1)
echo "$out"
check "reports the ticket left" grep -qF "#8 Untyped: not spread" <<<"$out"
check "names the live orchestrator, and starts no other" grep -qxF "orchestrator: work / orchestrator ($orch), live" <<<"$out"
check "names the live resources agent, and starts no other" grep -qxF "resources: karakuri / resources ($res), live" <<<"$out"
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== a refill from one of the effort's tabs: its effort and its words, while the app writes the document first"
unclaim
# shellcheck disable=SC2016 # literal text
words='Sí a todas las recomendaciones: "#{number}" de {map}, $HOME
y otra línea'
host=$(hc run --bg --json --label "herdr.space=$work" --label "karakuri.effort=$w/1" --label "karakuri.prompt=$words" -- sleep 600 | jq -r .address)
out=$("${E[@]}" HC_TERMINAL_ID="$host" bash "$fanout" --dry-run --prompt 'mine: {url}')
check "--prompt replaces the tab's words, its placeholders filled" \
	grep -qF "$(printf '%q' "$(wayfinder_task 2)"$'\n\n'"mine: $w/2")" <<<"$out"
touch "$T/race"
out=$("${E[@]}" HC_TERMINAL_ID="$host" bash "$fanout")
echo "$out"
d=$(doc)
check "the race happened" test ! -e "$T/race"
check "the tabs go into the effort's space, found by label, with its one orchestrator" \
	test "$(jq -c --arg id "$work" '[.value.spaces[] | select(.id == $id) | .tabs[].name]' <<<"$d")" = '["orchestrator","#2 Spread prepared work by","#6 Names","#7","#2 Spread prepared work by","#6 Names","#7"]'
check "no other new space" test "$(jq '.value.spaces | length' <<<"$d")" = 3
t=$(jq -r --arg id "$work" '.value.spaces[] | select(.id == $id) | .tabs[4].root.children[0].content.terminal' <<<"$d")
check "the words come after the task, placeholders filled" \
	input_is "$t" "$(first_message implementer "$(wayfinder_task 2)"$'\n\n'"Sí a todas las recomendaciones: \"#2\" de $w/1, \$HOME
y otra línea")"
check "and go on in the label, as given" test "$(hc get "$t" --json | jq -r '.labels["karakuri.prompt"]')" = "$words"
check "--task gives the words too, placeholders filled" test "$(run --task "$t")" = "$(wayfinder_task 2)"$'\n\n'"Sí a todas las recomendaciones: \"#2\" de $w/1, \$HOME
y otra línea"
orch_words=$(hc ls --json --label karakuri.role=orchestrator --label "karakuri.effort=$w/1" | jq -r '.terminals[0].address')
hc label "$orch_words" "karakuri.prompt=$words" >/dev/null
check "the orchestrator's --task: the effort, then its words filled for the effort" test "$(run --task "$orch_words")" = "$w/1"$'\n\n'"Sí a todas las recomendaciones: \"#1\" de $w/1, \$HOME
y otra línea"
hc label "$orch_words" karakuri.prompt= >/dev/null

echo "=== --space for an effort that has one"
unclaim
run --space elsewhere --limit 1 acme/widgets#1
d=$(doc)
check "the effort's space wins" test "$(jq -c --arg id "$work" '[.value.spaces[] | select(.id == $id) | .tabs | length]' <<<"$d")" = '[8]'
check "no space named elsewhere" test "$(jq '[.value.spaces[] | select(.name == "elsewhere")] | length' <<<"$d")" = 0

echo "=== another effort, by the name of a space that holds this one's tabs"
lines=$(wc -l <"$T/gh.log")
set +e
out=$(run --space work acme/widgets#10 2>&1)
status=$?
set -e
echo "$out"
check "refused" test "$status" = 1
check "says whose tabs" grep -qxF "karakuri fanout: the space work holds the tabs of another effort, $w/1: pick another name" <<<"$out"
check "claims nothing" test -z "$(edits_since "$lines")"

echo "=== a plain parent issue: ready-for-agent goes to implementer, with the implement skill"
out=$(run --space plans acme/widgets#10)
echo "$out"
t=$(labelled "karakuri.ticket=$w/11")
check "#11 started as implementer" test "$(hc get "$t" --json | jq -r .template)" = implementer
check "with the implement skill" input_is "$t" "$(first_message implementer "$(skill_task implement "$w/11")"$'\n\n'"$rule")"
check "#12 (needs-info) is left" grep -qxF "#12 Ask: not spread, no role for its labels (needs-info): $w/12" <<<"$out"
plans=$(doc | jq -c '.value.spaces[] | select(.name == "plans")')
check "another effort gets an orchestrator of its own, first in its space" \
	test "$(jq -c '[.tabs[].name]' <<<"$plans")" = '["orchestrator","#11 Fix it"]'
check "labelled with its effort" test "$(labelled "karakuri.effort=$w/10" | wc -w) $(hc ls --json --label karakuri.role=orchestrator --label "karakuri.effort=$w/10" | jq '.terminals | length')" = "2 1"
check "one resources agent for the machine: the one already there" \
	test "$(grep -cxF "resources: karakuri / resources ($res), live" <<<"$out") $(labelled karakuri.role=resources)" = "1 $res"

echo "=== the orchestrator and the resources agent are outside the caps"
# 14 agents at work besides the orchestrators and the resources agent, which herdr-core lists as working Claude Code
# sessions too: they count against neither cap.
jq -n --arg o "$orch" --arg r "$res" '{terminals: ([range(14) | {address: "f\(.)", agent: "claude-code", state: "live", status: "working"}]
  + [$o, $r | {address: ., agent: "claude-code", state: "live", status: "working"}])}' >"$T/ls.json"
out=$(run --dry-run --space busy acme/widgets#30)
echo "$out"
check "they are not counted" grep -qx 'agents: 14 alive, at most 16, room for 2' <<<"$out"
check "nor counted as working" grep -qx 'working: 14, researcher and implementer start while fewer than 6' <<<"$out"
jq '.terminals += [range(2) | {address: "u\(.)", agent: "claude-code", state: "live", status: "done"}]' "$T/ls.json" >"$T/ls.new"
mv "$T/ls.new" "$T/ls.json"
lines=$(wc -l <"$T/gh.log")
set +e
out=$(run --space busy acme/widgets#30 2>&1)
status=$?
set -e
echo "$out"
check "a full machine opens no ticket, and exits 0" test "$status" = 0
check "says there is no room" grep -qF 'no room for another agent (--max-agents 16); nothing opened' <<<"$out"
check "claims nothing" test -z "$(edits_since "$lines")"
borch=$(hc ls --json --label karakuri.role=orchestrator --label "karakuri.effort=$w/30" | jq -r '.terminals[0].address')
check "but starts the effort's orchestrator" grep -qxF "orchestrator: busy / orchestrator ($borch), started" <<<"$out"
check "in its new space" test "$(doc | jq -c '[.value.spaces[] | select(.name == "busy") | .tabs[].name]')" = '["orchestrator"]'
rm "$T/ls.json"
out=$(run --space busy acme/widgets#30)
echo "$out"
check "once per effort: the next run finds it live" grep -qxF "orchestrator: busy / orchestrator ($borch), live" <<<"$out"
check "and spreads the ticket" grep -qF "#31 Later: implementer in" <<<"$out"
check "one orchestrator for the effort" test "$(hc ls --json --label karakuri.role=orchestrator --label "karakuri.effort=$w/30" | jq '.terminals | length')" = 1
check "one resources agent for the machine" test "$(labelled karakuri.role=resources)" = "$res"

echo "=== a ticket claimed meanwhile"
unclaim
touch "$T/steal-2"
lines=$(wc -l <"$T/gh.log")
out=$(run --limit 2 acme/widgets#1)
echo "$out"
check "read again and left" grep -qxF "#2 Spread prepared work by: not spread, claimed meanwhile: $w/2" <<<"$out"
check "only the other claimed" test "$(edits_since "$lines")" = "gh issue edit 6 -R acme/widgets --add-assignee @me"

echo "=== the cap on working agents"
unclaim
# The listed addresses are none of the scratch core's (t<n>), whose orchestrators and resources agent are not counted.
jq -n '{terminals: [range(5) | {address: "f\(.)", agent: "claude-code", state: "live", status: "working"}]}' >"$T/ls.json"
out=$(run --dry-run acme/widgets#1)
echo "$out"
check "counts the working ones" grep -qx 'working: 5, researcher and implementer start while fewer than 6' <<<"$out"
check "one AFK role, then the cap: hitl has none" \
	test "$(grep 'would claim' <<<"$out" | cut -d: -f1 | tr '\n' '|')" = "#2 Spread prepared work by|#6 Names|"
check "says why #7 waits" grep -qxF "#7: not spread, 6 agents working (--max-working 6): $w/7" <<<"$out"
out=$(run --dry-run --max-working 7 acme/widgets#1)
check "--max-working 7 lets it start" grep -qF "#7: would claim" <<<"$out"
lines=$(wc -l <"$T/gh.log")
run acme/widgets#1 >/dev/null
check "a real run claims the same two" test "$(edits_since "$lines")" = "gh issue edit 2 -R acme/widgets --add-assignee @me
gh issue edit 6 -R acme/widgets --add-assignee @me"
rm "$T/ls.json"

echo "=== a role that does not take its task"
unclaim
template implementer fakestuck
before=$(labelled "karakuri.ticket=$w/2")
v=$(doc | jq .version)
lines=$(wc -l <"$T/gh.log")
set +e
out=$(run --limit 1 acme/widgets#1 2>&1)
status=$?
set -e
template implementer fakeagent
echo "$out"
check "fails" test "$status" = 1
check "says so, with the core's reason" grep -qF "#2 Spread prepared work by: implementer did not take its task (it never reported its status" <<<"$out"
check "its terminal is gone" test "$(labelled "karakuri.ticket=$w/2")" = "$before"
check "claimed, then unclaimed" test "$(edits_since "$lines")" = "gh issue edit 2 -R acme/widgets --add-assignee @me
gh issue edit 2 -R acme/widgets --remove-assignee @me"
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== a role that does not start"
unclaim
touch "$T/fail-run"
set +e
out=$(run --cwd "$T/work" --limit 1 acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/fail-run"
echo "$out"
check "fails" test "$status" = 1
check "says so" grep -qxF "#2 Spread prepared work by: implementer did not start; $w/2 is unclaimed again" <<<"$out"
check "unclaims it" test "$(issue 2 | jq -c .assignees)" = '[]'
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== the document cannot be written"
unclaim
touch "$T/doc-fail"
live=$(hc ls --json | jq '.terminals | length')
set +e
out=$(run --limit 2 acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/doc-fail"
echo "$out"
check "fails" test "$status" = 1
check "says what it undid" grep -qxF "karakuri fanout: cannot write the herdr-app document: io_error; the roles it started are ended and their tickets unclaimed again" <<<"$out"
check "the roles it started are ended" test "$(hc ls --json | jq '.terminals | length')" = "$live"
check "their tickets unclaimed" test "$(claimed)" = '[]'
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== GitHub fails"
touch "$T/gh-fail"
set +e
out=$(run acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/gh-fail"
echo "$out"
check "fails" test "$status" = 1
check "says it could not read the effort's tickets" grep -qF "cannot read the sub-issues of $w/1" <<<"$out"
check "writes nothing" test "$(doc | jq .version)" = "$v"

echo "=== a ticket in another repo"
claim_all
jq '. + [{number: 2, html_url: "https://github.com/acme/other/issues/2", title: "Elsewhere too", state: "open",
  assignees: [], labels: [{name: "wayfinder:task"}], issue_dependencies_summary: {blocked_by: 0},
  parent: "https://github.com/acme/widgets/issues/1"}]' "$T/fix/issues.json" >"$T/fix/i"
mv "$T/fix/i" "$T/fix/issues.json"
lines=$(wc -l <"$T/gh.log")
out=$(run --dry-run acme/widgets#1)
echo "$out"
check "dry run names the other repo's clone" grep -qF "other#2 Elsewhere too: would claim https://github.com/acme/other/issues/2 and start implementer in $T/home/git/acme/other:" <<<"$out"
run acme/widgets#1
t=$(labelled "karakuri.ticket=https://github.com/acme/other/issues/2")
check "its tab says which repo" test "$(doc | jq -r --arg t "$t" '.value.spaces[].tabs[] | select(.root.children[0].content.terminal == $t) | .name')" = "other#2 Elsewhere too"
check "claimed in its own repo, and nothing else" test "$(edits_since "$lines")" = "gh issue edit 2 -R acme/other --add-assignee @me"
check "its role starts in that repo's clone" test "$(agent_args "$t" | head -n 1)" = "$T/other"

echo "=== --max-agents: every live Claude Code session counts, idle ones too"
unclaim
# 14 live Claude Code sessions: 2 at work and 12 done, idle but alive, holding their memory. What does not count: a
# finished terminal and a shell.
jq -n '{terminals: ([range(2) | {address: "f\(.)", agent: "claude-code", state: "live", status: "working"}]
  + [range(12) | {address: "td\(.)", agent: "claude-code", state: "live", status: "done"}]
  + [{address: "tf", agent: "claude-code", state: "finished"},
     {address: "tz", agent: "zsh", state: "live"}])}' >"$T/ls.json"
out=$(run --dry-run acme/widgets#1)
echo "$out"
check "dry run shows the arithmetic, the done sessions counted" grep -qx 'agents: 14 alive, at most 16, room for 2' <<<"$out"
check "dry run lists 2, in map order" test "$(grep 'would claim' <<<"$out" | cut -d: -f1 | tr '\n' '|')" = "#2 Spread prepared work by|#6 Names|"
check "and says the third waits" grep -qxF "#7: not spread, no room for another agent (--max-agents 16): $w/7" <<<"$out"
jq '.terminals += [{address: "tx", agent: "claude-code", state: "live", status: "blocked"}]' "$T/ls.json" >"$T/ls.new"
mv "$T/ls.new" "$T/ls.json"
lines=$(wc -l <"$T/gh.log")
run acme/widgets#1 >/dev/null
check "claims one ticket, the first in map order" test "$(edits_since "$lines")" = "gh issue edit 2 -R acme/widgets --add-assignee @me"
v=$(doc | jq .version)
lines=$(wc -l <"$T/gh.log")
set +e
out=$(run --max-agents 15 acme/widgets#1 2>&1)
status=$?
set -e
echo "$out"
check "a full machine opens nothing and exits 0" test "$status" = 0
check "says there is no room" grep -qF 'no room for another agent (--max-agents 15); nothing opened' <<<"$out"
check "claims nothing" test -z "$(edits_since "$lines")"
check "writes nothing" test "$(doc | jq .version)" = "$v"
rm "$T/ls.json"

echo "=== a refill whose space was closed"
host=$(hc run --bg --json --label herdr.space=spgone --label "karakuri.effort=$w/20" -- sleep 600 | jq -r .address)
lines=$(wc -l <"$T/gh.log")
out=$("${E[@]}" HC_TERMINAL_ID="$host" bash "$fanout")
echo "$out"
check "does nothing" grep -qxF "karakuri fanout: the space of $w/20 is closed; nothing spread" <<<"$out"
check "claims nothing" test -z "$(edits_since "$lines")"
check "makes no space" test "$(doc | jq '[.value.spaces[] | select(.id == "spgone")] | length')" = 0

echo "=== the sweep"
claim_all
quiet() { hc run --bg --json "${@:2}" -- "$1" | jq -r .address; }
gone=$(quiet fakeagent --label "karakuri.ticket=$w/3")
fresh=$(quiet fakeagent --label "karakuri.ticket=$w/3")
open=$(quiet fakeagent --label "karakuri.ticket=$w/2")
busy=$(quiet fakeworking --label "karakuri.ticket=$w/3")
mine=$(quiet fakeagent)
self=$(quiet fakeagent --label "karakuri.ticket=$w/3")
ended=$(quiet true --label "karakuri.ticket=$w/3")
# Orchestrators, whose ticket is their effort: one of a closed effort, one of an open one, both quiet for an hour.
ogone=$(quiet fakeagent --label karakuri.role=orchestrator --label "karakuri.effort=$w/3")
oopen=$(quiet fakeagent --label karakuri.role=orchestrator --label "karakuri.effort=$w/20")
for t in "$gone" "$open" "$busy" "$mine" "$self" "$ogone" "$oopen"; do touch "$T/old-$t"; done
sleep 1
# The swept terminal's tab, in a space of its own.
d=$(doc)
jq -c --arg t "$gone" '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: .version,
  value: (.value | .spaces += [{id: "spsweep", name: "sweep", folder: "/", tabs: [
    {id: "tbg", name: "gone", root: {type: "row", id: "tbg", children: [{type: "block", id: "pg", content: {terminal: $t}}]}},
    {id: "tbk", name: "kept", root: {type: "row", id: "tbk", children: [{type: "block", id: "pk", content: {terminal: "tseed"}}]}}]}])}}' <<<"$d" |
	hc connect >/dev/null
out=$("${E[@]}" HC_TERMINAL_ID="$self" bash "$fanout" --dry-run acme/widgets#1)
echo "$out"
check "dry run names the quiet one, the finished one and the orchestrator of the closed effort" \
	test "$(grep 'would sweep' <<<"$out" | cut -d: -f1 | sort | tr '\n' ' ')" = "$(printf '%s\n' "$gone" "$ended" "$ogone" | sort | tr '\n' ' ')"
check "dry run ends nothing" test "$(hc get "$gone" --json | jq -r .state)" = live
out=$("${E[@]}" HC_TERMINAL_ID="$self" bash "$fanout" acme/widgets#1)
echo "$out"
check "the quiet one of a closed ticket is gone" test "$(hc get "$gone" --json 2>/dev/null | jq -r .state)" = ""
check "the finished one is removed" test "$(hc get "$ended" --json 2>/dev/null | jq -r .state)" = ""
check "the orchestrator of the closed effort is gone" test "$(hc get "$ogone" --json 2>/dev/null | jq -r .state)" = ""
for t in "$fresh" "$open" "$busy" "$mine" "$self" "$oopen"; do
	check "$t stays: quiet less than an hour, open ticket or effort, working, no ticket label, or the one running it" \
		test "$(hc get "$t" --json | jq -r .state)" = live
done
check "its tab left the document, the rest stayed" \
	test "$(doc | jq -c '[.value.spaces[] | select(.id == "spsweep") | .tabs[].name]')" = '["kept"]'
check "the seed space is unchanged" test "$(doc | jq -c '.value.spaces[] | select(.id == "spseed")')" = "$seeded"

echo "=== the sweep, in a run that stops early"
# A run that sweeps and then stops on an error (here: a new effort without --space) still drops the swept tabs.
late=$(quiet fakeagent --label "karakuri.ticket=$w/3")
touch "$T/old-$late"
sleep 1
d=$(doc)
jq -c --arg t "$late" '{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: .version,
  value: (.value | .spaces |= map(if .id == "spsweep" then .tabs += [{id: "tbl", name: "late", root: {type: "row",
    id: "tbl", children: [{type: "block", id: "pl", content: {terminal: $t}}]}}] else . end))}}' <<<"$d" | hc connect >/dev/null
jq 'map(if .number == 21 then .assignees = [] else . end)' "$T/fix/issues.json" >"$T/fix/i" && mv "$T/fix/i" "$T/fix/issues.json"
set +e
out=$(run acme/widgets#20 2>&1)
status=$?
set -e
echo "$out"
check "the run stops" test "$status" = 1
check "on the missing --space" grep -qxF "karakuri fanout: $w/20 has no space yet: pass --space <name>" <<<"$out"
check "the quiet one is swept" test "$(hc get "$late" --json 2>/dev/null | jq -r .state)" = ""
check "and its tab left the document all the same" \
	test "$(doc | jq -c '[.value.spaces[] | select(.id == "spsweep") | .tabs[].name]')" = '["kept"]'
claim_all

echo "=== the lock"
flock "$T/run/karakuri-fanout.lock" sleep 2 &
sleep 0.5
start=$(date +%s)
out=$(run acme/widgets#1 2>&1)
check "waits for the run that holds it" grep -qF 'another run holds' <<<"$out"
check "then runs" test "$(($(date +%s) - start))" -ge 1
wait
# A run that finds no core starts it; the core must not inherit the run's lock.
hc server stop --json >/dev/null
run acme/widgets#1 >/dev/null
check "a core the run started does not hold its lock" flock -n "$T/run/karakuri-fanout.lock" true

echo "=== misuse"
for args in "" "--space" "--limit 0 acme/widgets#1" "--max-agents 0 acme/widgets#1" "--max-agents x acme/widgets#1" \
	"--max-working 0 acme/widgets#1" "--agent x acme/widgets#1" "not-an-issue" "--bogus acme/widgets#1" "acme/widgets#1 acme/widgets#10"; do
	# shellcheck disable=SC2086 # split on purpose
	if run $args >/dev/null 2>&1; then
		echo "FAIL: accepted: $args"
		fails=$((fails + 1))
	else echo "ok: refused: $args"; fi
done
set +e
out=$(run 2>&1)
status=$?
set -e
check "outside herdr, no effort shows the usage" test "$status:$(head -n 1 <<<"$out")" = "2:Usage: karakuri fanout [options] [<effort>]"
plain=$(hc run --bg --json -- sleep 600 | jq -r .address)
out=$("${E[@]}" HC_TERMINAL_ID="$plain" bash "$fanout" 2>&1 || true)
check "in a tab it did not start, no effort asks for one" \
	grep -qxF "karakuri fanout: this terminal ($plain) is not one karakuri fanout started: name the effort (see --help)" <<<"$out"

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
