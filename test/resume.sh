#!/usr/bin/env bash
# Script test of `karakuri resume` (libexec/resume.sh, which runs libexec/fanout.sh --resume) and of the resume step
# every `karakuri fanout` run takes first, against a real herdr-core started in scratch folders (its own HC_SESSION,
# HOME and XDG paths), with fake gh, claude, codex and `karakuri trust-clone`. Role tabs are started as `karakuri fanout`
# starts them, the effort's orchestrator and the machine's resources agent among them, then the core is stopped and
# started again, as a reboot does, and one agent is killed with no restart.
# Never touches a live core: the scratch core's socket is checked to be under the scratch folder before anything runs.
#   resume.sh <libexec folder> <herdr-core>
# shellcheck disable=SC2312,SC2310,SC2016 # each check compares the output of what it runs: a command that fails fails the
# check; text in single quotes is meant literally
set -euo pipefail
libexec=$1
core=$2

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config/herdr-core/templates,state,data,home,bin,work,gone,fix}
chmod 700 "$T/run"
# HC_READY_MS: how long the scratch core waits for a template's agent to be ready (60 s otherwise).
E=(env -i HOME="$T/home" PATH="$T/bin:$PATH" SHELL="$(command -v bash)" TERM=dumb
XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data"
HC_SESSION=resumetest HC_READY_MS=3000 FANOUT_TEST="$T" REAL_CORE="$core")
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

# A recovery shell is an interactive shell, and the machine's startup files may set its PATH anew: the scratch HOME's
# put the fakes first again, as a machine's own put karakuri on its shells' PATH.
printf 'export PATH="%s/bin:$PATH"\n' "$T" | tee "$T/home/.bash_profile" >"$T/home/.bashrc"

# herdr-core as the script finds it: the real one, except that the test can list the terminals it is given.
cat >"$T/bin/herdr-core" <<'EOF'
#!/usr/bin/env bash
set +x
if [[ $# == 2 && $1 == ls && $2 == --json && -e $FANOUT_TEST/ls.json ]]; then
  cat "$FANOUT_TEST/ls.json"
  exit
fi
# A send into a terminal listed in send-fail fails, and one into a terminal listed in send-drop is lost on the way.
if [[ $1 == send ]] && grep -qx -- "$2" "$FANOUT_TEST/send-fail" 2>/dev/null; then
  echo '{"error":{"kind":"unavailable"}}' >&2
  exit 1
fi
if [[ $1 == send ]] && grep -qx -- "$2" "$FANOUT_TEST/send-drop" 2>/dev/null; then
  exit 0
fi
exec "$REAL_CORE" "$@"
EOF

# gh: every issue in one file; comments are kept one per line in comments.log. GitHub does not answer while gh-down
# exists. The login is me.
w=https://github.com/acme/widgets/issues
jq -n --arg w "$w" '
  def issue($n; $state; $who): {number: $n, html_url: "\($w)/\($n)", title: "Ticket \($n)", state: $state,
    assignees: [$who[] | {login: .}], labels: [{name: "wayfinder:task"}], issue_dependencies_summary: {blocked_by: 0},
    parent: "\($w)/1"};
  [(issue(1; "open"; []) | del(.parent) | .labels = [{name: "wayfinder:map"}]),
   issue(11; "open"; ["me"]), issue(12; "open"; ["me"]), issue(13; "closed"; ["me"]), issue(14; "open"; ["other"]),
   issue(15; "open"; ["me"]), issue(16; "open"; ["me"]), issue(17; "open"; ["me", "other"]), issue(18; "open"; ["me"]),
   issue(19; "open"; ["me"]), issue(20; "open"; ["me"]), issue(23; "open"; ["me"]), issue(24; "open"; ["me"]),
   (issue(30; "open"; []) | del(.parent) | .labels = [{name: "wayfinder:map"}]),
   (issue(40; "closed"; []) | del(.parent) | .labels = [{name: "wayfinder:map"}]),
   (issue(21; "open"; ["me"]) | .parent = "\($w)/30")]' >"$T/fix/issues.json"
cat >"$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
set +x
F=$FANOUT_TEST/fix/issues.json
echo "gh $*" >>"$FANOUT_TEST/gh.log"
if [[ -e $FANOUT_TEST/gh-down ]]; then
  echo "error connecting to api.github.com" >&2
  exit 1
fi
if [[ "$1 $2" == "api rate_limit" ]]; then
  echo '{}'
elif [[ "$1 $2 $3 $4" == "api user --jq .login" ]]; then
  echo me
elif [[ $1 == api && $2 =~ ^repos/([^/]+/[^/]+)/issues/([0-9]+)/sub_issues$ ]]; then
  [[ $3 == --paginate && $4 == --jq ]] || exit 1
  jq -r --arg p "https://github.com/${BASH_REMATCH[1]}/issues/${BASH_REMATCH[2]}" "map(select(.parent == \$p)) | $5" "$F"
elif [[ $1 == api && $2 =~ ^repos/([^/]+/[^/]+)/issues/([0-9]+)$ ]]; then
  jq -e --arg url "https://github.com/${BASH_REMATCH[1]}/issues/${BASH_REMATCH[2]}" '.[] | select(.html_url == $url)' "$F" ||
    { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
elif [[ "$1 $2 $4 $6" == "issue comment -R --body" ]]; then
  if [[ -e $FANOUT_TEST/comment-down ]]; then
    echo "gh: HTTP 502: Bad Gateway" >&2
    exit 1
  fi
  jq -cn --arg url "https://github.com/$5/issues/$3" --arg body "$7" '{url: $url, body: $body}' >>"$FANOUT_TEST/comments.log"
else
  echo "fake gh: unexpected: $*" >&2
  exit 1
fi
EOF
# karakuri trust-clone, as far as the resume relies on it: a new claude session in a herdr-core terminal gets a UUID,
# the label karakuri.claude.session and --session-id; a --resume is left as it is.
cat >"$T/bin/karakuri" <<'EOF'
#!/usr/bin/env bash
[[ $1 == trust-clone ]] || exit 2
shift
if [[ $1 == claude && -n ${HC_TERMINAL_ID:-} ]]; then
  pinned=false
  for a in "$@"; do case $a in --resume | --session-id) pinned=true ;; esac; done
  if ! $pinned; then
    id=$(cat /proc/sys/kernel/random/uuid)
    "$REAL_CORE" label "$HC_TERMINAL_ID" "karakuri.claude.session=$id" >/dev/null
    shift
    set -- claude --session-id "$id" "$@"
  fi
fi
exec "$@"
EOF
# claude: writes its folder and arguments, one per line, then ---, where the test reads them, takes about as long as
# the real one to fail on a session it cannot find (listed in $FANOUT_TEST/missing: it exits 1), stops at a sign-in
# screen for one listed in $FANOUT_TEST/silent, and otherwise says it is idle and keeps what it is sent. codex is the
# same program.
cat >"$T/bin/claude" <<'EOF'
#!/usr/bin/env bash
{ printf '%s\n' "$PWD" "$@"; echo ---; } >>"$FANOUT_TEST/claude-$HC_TERMINAL_ID"
sleep 0.4
prev=""
for a in "$@"; do
  if [[ $prev == --resume ]] && grep -qx -- "$a" "$FANOUT_TEST/missing" 2>/dev/null; then
    echo "No conversation found with session ID: $a"
    exit 1
  fi
  if [[ $prev == --resume ]] && grep -qx -- "$a" "$FANOUT_TEST/silent" 2>/dev/null; then
    echo "Please sign in to continue."
    exec sleep 600
  fi
  prev=$a
done
printf '\e]7501;state=idle\a'
while IFS= read -r line; do printf '%s\n' "$line" >>"$FANOUT_TEST/input-$HC_TERMINAL_ID"; done
exec sleep 600
EOF
cp "$T/bin/claude" "$T/bin/codex"
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T"/bin/*
chmod +x "$T"/bin/*
# The role templates, as a machine puts them where herdr-core reads them: the working roles through trust-clone, a role
# that runs Codex, and one that runs Claude without trust-clone (so with no session label).
template() {
	printf -- '---\nname: %s\ndescription: test role %s\ncommand: %s\n---\nRole: `%s`.\n' "$1" "$1" "$2" "$1" \
		>"$T/config/herdr-core/templates/$1.md"
}
for role in hitl researcher implementer orchestrator; do template "$role" "karakuri trust-clone claude --dangerously-skip-permissions --model opus"; done
template resources "karakuri trust-clone claude --dangerously-skip-permissions --model sonnet"
template coder "codex --yolo"
template plain "claude --model haiku"

hc() { "${E[@]}" "$core" "$@"; }
resume() { "${E[@]}" KARAKURI_USER_NAME=Alice KARAKURI_RESUME_WATCH=2 bash "$libexec/resume.sh" "$@"; }
fanout() { "${E[@]}" KARAKURI_USER_NAME=Alice KARAKURI_RESUME_WATCH=2 bash "$libexec/fanout.sh" "$@"; }
doc() { echo '{"jsonrpc":"2.0","id":1,"method":"doc.get","params":{"name":"herdr-app"}}' | hc connect | jq -c 'select(.id == 1) | .result'; }
rec() { hc get "${t[$1]}" --json; }
comments() { cat "$T/comments.log" 2>/dev/null || true; }
# The arguments claude got the last time it started in a ticket's terminal, one per line, its folder first.
last_start() { awk -v RS='---\n' 'NF { last = $0 } END { printf "%s", last }' "$T/claude-${t[$1]}" 2>/dev/null; }
starts() { grep -c '^---$' "$T/claude-${t[$1]}" 2>/dev/null || echo 0; }
# Waits for a terminal to be a bare shell again, after its program was killed: herdr-core gives it a new one after a
# few seconds, more after a second loss.
shell_again() {
	local _
	for _ in $(seq 150); do
		rec "$1" | jq -e '(.argv | length) == 1 and .foreground != null' >/dev/null && return 0
		sleep 0.2
	done
	return 1
}
orchestrator_line() {
	printf "karakuri resumed this session: %s restarted or your process was killed while you ran the effort %s. Check the real state before you go on: the effort's tickets and its tracker artifact, its tabs (hc ls --label karakuri.effort=%s), and the messages you had not answered yet. Then tell Alice in two lines where you were, and carry on." \
		"$(uname -n)" "$1" "$1"
}
resources_line() {
	printf "karakuri resumed this session: %s restarted or your process was killed. Measure the machine again before you answer anyone (memory and its pressure, the user managers' app.slice, karakuri slot status), then carry on." \
		"$(uname -n)"
}
afk_line() {
	printf 'karakuri resumed this session: %s restarted or your process was killed while you worked on %s, which is still claimed. Check the real state before you go on: the ticket (still open, still assigned, new comments), your worktree (git status, what is pushed), and what you ran in the background or as hc children, your critic included. Start again only what is gone, then %s' \
		"$(uname -n)" "$1" "${2:-carry on.}"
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

echo "=== role tabs, as karakuri fanout starts them, all in one clone"
# ticket number -> role label (- for none), template, effort, folder
declare -A t=()
start() {
	local n=$1 role=$2 template=$3 effort=$4 folder=${5:-$T/work} labels
	labels=(--label herdr.space=spwork --label "herdr.tab=tb$n" --label herdr.seen=1
		--label "karakuri.effort=$w/$effort" --label "karakuri.ticket=$w/$n")
	[[ $role == - ]] || labels+=(--label "karakuri.role=$role")
	t[$n]=$(hc run --bg --keep --no-parent --json --cwd "$folder" "${labels[@]}" -- "$template" "/task $w/$n" | jq -r .address)
}
start 11 implementer implementer 1 &
start 12 hitl hitl 1 &
start 13 implementer implementer 1 &
start 14 implementer implementer 1 &
start 15 implementer implementer 1 &
start 16 researcher researcher 1 &
start 17 implementer implementer 1 &
start 18 coder coder 1 &
start 19 - implementer 1 &
start 20 plain plain 1 &
start 21 implementer implementer 30 &
start 23 implementer implementer 1 "$T/gone" &
start 24 implementer implementer 1 &
wait
# Started in the background, so each address is read back from its ticket label.
for n in 11 12 13 14 15 16 17 18 19 20 21 23 24; do
	t[$n]=$(hc ls --json --label "karakuri.ticket=$w/$n" | jq -r '.terminals[0].address')
done
# Roles with no ticket, as karakuri fanout starts them: effort 1's orchestrator, the orchestrator of the closed effort
# 40, and the machine's resources agent, which belongs to no effort.
outside() {
	local key=$1 role=$2 effort=$3 labels
	labels=(--label herdr.space=spwork --label "herdr.tab=tb$key" --label herdr.seen=1 --label "karakuri.role=$role")
	[[ $effort == - ]] || labels+=(--label "karakuri.effort=$w/$effort")
	t[$key]=$(hc run --bg --keep --no-parent --json --cwd "$T/work" "${labels[@]}" -- "$role" "start" | jq -r .address)
}
outside o1 orchestrator 1
outside o40 orchestrator 40
outside r resources -
own=$(hc run --bg --keep --no-parent --json --cwd "$T/work" --label herdr.space=spwork -- bash | jq -r .address)
# The effort's space in the document, a tab per terminal, named by its ticket.
jq -cn --argjson t "$(for n in "${!t[@]}"; do printf '{"n":"%s","t":"%s"}\n' "$n" "${t[$n]}"; done | jq -sc 'sort_by(.n)')" \
	'{jsonrpc: "2.0", id: 1, method: "doc.set", params: {name: "herdr-app", version: 0, value: {spaces: [{id: "spwork",
	name: "work", folder: "/", tabs: [$t[] | {id: "tb\(.n)", name: "#\(.n)", root: {type: "row", id: "tb\(.n)",
	children: [{type: "block", id: "p\(.n)", content: {terminal: .t}}]}}]}]}}}' | hc connect >/dev/null
for n in 11 12 17 o1 r; do
	check "#$n: a new session, pinned and labelled" \
		test "$(rec "$n" | jq -r '.labels["karakuri.claude.session"]')" = "$(last_start "$n" | sed -n '/^--session-id$/{n;p}')"
done
check "#20, Claude without trust-clone, has no session label" test "$(rec 20 | jq -r '.labels["karakuri.claude.session"]')" = null

echo "=== a lost agent with no restart: #17's claude killed"
kill -9 "$(rec 17 | jq -r .foreground.pid)"
check "#17 is a bare shell again" shell_again 17
check "#17 keeps its labels; its template is gone" \
	test "$(rec 17 | jq -c '[.template, .labels["karakuri.role"], (.labels["karakuri.claude.session"] | length)]')" = '[null,"implementer",36]'

echo "=== a restart: the core stopped and started again, as a reboot does"
hc server stop --json >/dev/null
hc server start --json >/dev/null
for n in 11 12 13 14 15 16 18 19 20 21 23 24 o1 o40 r; do check "#$n: a bare shell after the restart" shell_again "$n"; done
check "the labels are kept, the template lost" \
	test "$(rec 11 | jq -c '[.template, .labels["karakuri.role"], .labels["karakuri.ticket"], .keep]')" = "[null,\"implementer\",\"$w/11\",true]"
rm -rf "${T:?}/gone"
printf '%s\n' "$(rec 15 | jq -r '.labels["karakuri.claude.session"]')" >"$T/missing"
printf '%s\n' "$(rec 16 | jq -r '.labels["karakuri.claude.session"]')" >"$T/silent"
echo "${t[24]}" >"$T/send-drop"

echo "=== karakuri resume --dry-run"
out=$(resume --dry-run --max-working 2 2>&1)
echo "$out"
check "would sweep the shells of a closed ticket, of one no longer mine and of a closed effort's orchestrator" \
	test "$(grep 'would sweep' <<<"$out" | sort)" = "$(printf '%s\n' "${t[13]}: would sweep it, $w/13 is closed" "${t[14]}: would sweep it, $w/14 is no longer assigned to me" "${t[o40]}: would sweep it, $w/40 is closed" | sort)"
check "would resume two AFK tabs, then the cap" \
	test "$(grep -c ': would resume implementer\|: would resume researcher' <<<"$out")" = 2
check "would resume the hitl tab past the cap" grep -qF "work / #12 (${t[12]}): would resume hitl on its session $(rec 12 | jq -r '.labels["karakuri.claude.session"]'): $w/12" <<<"$out"
check "says what waits for the cap" grep -qF "agents working (--max-working 2)" <<<"$out"
check "would resume the orchestrator past the cap, on its effort" grep -qxF "work / #o1 (${t[o1]}): would resume orchestrator on its session $(rec o1 | jq -r '.labels["karakuri.claude.session"]'): $w/1" <<<"$out"
check "would resume the resources agent past the cap" grep -qxF "work / #r (${t[r]}): would resume resources on its session $(rec r | jq -r '.labels["karakuri.claude.session"]')" <<<"$out"
check "says which cannot come back, and why" test "$(grep -c 'cannot come back' <<<"$out")" = 4
check "comments, labels and resumes nothing" test "$(comments)$(starts 11)" = 1
check "ends nothing" test "$(rec 13 | jq -r .state)" = live

echo "=== karakuri fanout for effort 1: its own tabs first, nothing on its frontier; GitHub takes no comment"
touch "$T/comment-down"
set +e
out=$(fanout --cwd "$T/work" acme/widgets#1 2>&1)
status=$?
set -e
rm "$T/comment-down"
echo "$out"
check "fails, as a ticket could not be told" test "$status" = 1
check "the shell of the closed ticket ended at once" test "$(hc get "${t[13]}" --json 2>/dev/null | jq -r .state)" = ""
check "and the one no longer mine" test "$(hc get "${t[14]}" --json 2>/dev/null | jq -r .state)" = ""
check "and the closed effort's orchestrator" test "$(hc get "${t[o40]}" --json 2>/dev/null | jq -r .state)" = ""
check "their tabs left the document" test "$(doc | jq -c '[.value.spaces[0].tabs[].name] | map(select(. == "#13" or . == "#14" or . == "#o40"))')" = '[]'
for n in 11 12 17; do
	check "#$n resumed, on its own session" grep -qF "work / #$n (${t[$n]}): resumed $(rec "$n" | jq -r '.labels["karakuri.role"]') on its session $(rec "$n" | jq -r '.labels["karakuri.claude.session"]'): $w/$n" <<<"$out"
	check "#$n: in its folder, the role's command with --resume and the line" \
		test "$(last_start "$n")" = "$T/work
--dangerously-skip-permissions
--model
opus
--resume
$(rec "$n" | jq -r '.labels["karakuri.claude.session"]')
$(if [[ $n == 12 ]]; then afk_line "$w/$n" "tell Alice in two lines where you were, and wait."; else afk_line "$w/$n"; fi)"
	check "#$n: in the same terminal, flagged for the app" test "$(rec "$n" | jq -c '[.state, .labels["herdr.seen"], .labels["herdr.tab"]]')" = "[\"live\",\"0\",\"tb$n\"]"
done
check "the orchestrator resumed, on its own session, past nothing" grep -qxF "work / #o1 (${t[o1]}): resumed orchestrator on its session $(rec o1 | jq -r '.labels["karakuri.claude.session"]'): $w/1" <<<"$out"
check "the orchestrator: the role's command with --resume, and its line" \
	test "$(last_start o1)" = "$T/work
--dangerously-skip-permissions
--model
opus
--resume
$(rec o1 | jq -r '.labels["karakuri.claude.session"]')
$(orchestrator_line "$w/1")"
check "the resources agent resumed too, though it belongs to no effort" grep -qxF "work / #r (${t[r]}): resumed resources on its session $(rec r | jq -r '.labels["karakuri.claude.session"]')" <<<"$out"
check "the resources agent: its command, on Sonnet, with --resume and its line" \
	test "$(last_start r)" = "$T/work
--dangerously-skip-permissions
--model
sonnet
--resume
$(rec r | jq -r '.labels["karakuri.claude.session"]')
$(resources_line)"
check "#11 is up, and running it again would not tell it from an agent" bash -c "! jq -e '.foreground.argv | length == 1' <<<'$(rec 11)' >/dev/null"
check "#15: its agent exited at once" grep -qF "work / #15 (${t[15]}): cannot come back, its agent exited at once (exit 1) when resumed on its session" <<<"$out"
check "#15: finished, and labelled" test "$(rec 15 | jq -c '[.state, (.labels["karakuri.stuck"] | startswith("its agent exited at once (exit 1)"))]')" = '["finished",true]'
check "#16: silent behind a sign-in screen" grep -qF "work / #16 (${t[16]}): cannot come back, its agent, resumed on its session" <<<"$out"
check "#16: its screen stays, labelled" test "$(rec 16 | jq -c '[.state, (.labels["karakuri.stuck"] | contains("reported nothing for 2 s"))]')" = '["live",true]'
check "#18: its role runs Codex, and its ticket cannot be told yet" grep -qF "work / #18 (${t[18]}): cannot come back, its role, coder, runs codex, which karakuri cannot resume; its ticket cannot be told yet, the next run tries again: $w/18" <<<"$out"
check "#19: no role label, and the template is gone" grep -qF "work / #19 (${t[19]}): cannot come back, no role recorded (no karakuri.role label)" <<<"$out"
check "#20: no session label" grep -qF "work / #20 (${t[20]}): cannot come back, no Claude session recorded (no karakuri.claude.session label)" <<<"$out"
check "#23: its folder is gone" grep -qF "work / #23 (${t[23]}): cannot come back, its folder, $T/gone, is gone" <<<"$out"
check "#23: nothing typed into its shell" test "$(starts 23)" = 1
check "#24: the line never reached its shell: pending" \
	grep -qF "work / #24 (${t[24]}): still a bare shell 2 s after the resume was typed; the next run tries again: $w/24" <<<"$out"
check "#24 is no stuck tab" test "$(rec 24 | jq -r '.labels["karakuri.stuck"]')" = null
for n in 15 16 18 19 20 23; do
	check "#$n: labelled stuck, its comment still owed" test "$(rec "$n" | jq -c '[(.labels["karakuri.stuck"] | length > 0), .labels["karakuri.stuck.comment"]]')" = '[true,"pending"]'
done
check "no comment went through" test -z "$(comments)"
check "#21, another effort's tab, is left" test "$(starts 21)" = 1
check "no ticket unclaimed" test "$(grep -c 'issue edit' "$T/gh.log" || true)" = 0
check "nothing on the frontier" grep -qxF "karakuri fanout: nothing on the frontier of $w/1" <<<"$out"
check "your own shell is left" test "$(hc get "$own" --json | jq -c '[.state, .labels["karakuri.stuck"]]')" = '["live",null]'

echo "=== karakuri resume: every effort, GitHub taking comments again; #24's shell refuses the line"
echo "${t[24]}" >"$T/send-fail"
out=$(resume 2>&1)
rm "$T/send-fail"
echo "$out"
check "#21, effort 30, resumed" grep -qF "work / #21 (${t[21]}): resumed implementer on its session" <<<"$out"
check "its own tab, in its own folder" test "$(last_start 21 | head -n 1)" = "$T/work"
check "the stuck ones are not tried again, but their tickets are told now" \
	test "$(grep -c 'left as it is, it could not come back (.*); said so on .* now$' <<<"$out")" = 6
check "one comment on each ticket that cannot come back, the exited and the silent ones included" \
	test "$(comments | jq -r .url | sort | tr '\n' ' ')" = "$w/15 $w/16 $w/18 $w/19 $w/20 $w/23 "
check "the comment names the machine, the tab, the cause, and the claim kept" \
	test "$(comments | jq -r 'select(.url | endswith("/18")) | .body')" = "karakuri could not bring back the agent of this ticket's tab on $(uname -n), work / #18 (${t[18]}): its role, coder, runs codex, which karakuri cannot resume. The ticket stays assigned. Unassign it and the next refill spreads it to a fresh agent, or resume its session by hand."
for n in 15 16 18 19 20 23; do
	check "#$n: still labelled stuck, its comment no longer owed" test "$(rec "$n" | jq -c '[(.labels["karakuri.stuck"] | length > 0), .labels["karakuri.stuck.comment"]]')" = '[true,null]'
done
check "#24: its shell did not take the line, pending" \
	grep -qF "work / #24 (${t[24]}): its shell did not take the resume (hc send failed); the next run tries again: $w/24" <<<"$out"
check "counts what it resumed" grep -qxF "karakuri resume: 1 agent(s) resumed" <<<"$out"

echo "=== again: nothing to do"
before=$(for n in 11 12 17 21 o1 r; do starts "$n"; done | tr '\n' ' ')
out=$(resume 2>&1)
echo "$out"
check "resumes no running agent" test "$(for n in 11 12 17 21 o1 r; do starts "$n"; done | tr '\n' ' ')" = "$before"
check "the stuck ones are listed, not tried again" test "$(grep -c 'left as it is, it could not come back ([^;]*: ' <<<"$out")" = 6
check "nor commented again" test "$(comments | wc -l)" = 6
check "#24 is tried again" grep -qF "work / #24 (${t[24]}): still a bare shell" <<<"$out"
check "says so" grep -qxF "karakuri resume: 0 agent(s) resumed" <<<"$out"

echo "=== a resumed agent lost again, with no restart"
kill -9 "$(rec 11 | jq -r .foreground.pid)"
check "#11 is a bare shell again" shell_again 11
out=$(resume 2>&1)
echo "$out"
check "only #11 comes back" test "$(grep -c ': resumed ' <<<"$out")" = 1
check "#11 on the same session" test "$(last_start 11 | sed -n '/^--resume$/{n;p}')" = "$(rec 11 | jq -r '.labels["karakuri.claude.session"]')"

echo "=== the cap counts the agents working, and the resumed ones"
kill -9 "$(rec 11 | jq -r .foreground.pid)" "$(rec 12 | jq -r .foreground.pid)" "$(rec o1 | jq -r .foreground.pid)" "$(rec r | jq -r .foreground.pid)"
check "#11 lost" shell_again 11
check "#12 lost" shell_again 12
check "the orchestrator lost" shell_again o1
check "the resources agent lost" shell_again r
jq -n '{terminals: [range(6) | {address: "x\(.)", agent: "claude-code", state: "live", status: "working"}]}' >"$T/ls.json"
out=$(resume 2>&1)
rm "$T/ls.json"
echo "$out"
check "#11 waits: 6 agents working" grep -qF "work / #11 (${t[11]}): left for a later run, 6 agents working (--max-working 6): $w/11" <<<"$out"
check "#12, hitl, comes back anyway" grep -qF "work / #12 (${t[12]}): resumed hitl" <<<"$out"
check "the orchestrator comes back anyway" grep -qF "work / #o1 (${t[o1]}): resumed orchestrator" <<<"$out"
check "the resources agent comes back anyway" grep -qF "work / #r (${t[r]}): resumed resources" <<<"$out"

echo "=== an orchestrator and a resources agent resumed, not up yet: no second one"
# Both lost again: the line typed into the orchestrator's shell is lost on the way (it stays a bare shell past the
# watch, pending), and the resources agent's shell does not take it (hc send fails). A run for their effort, with
# something on its frontier, must not start another of either. #11 stays a bare shell through this section (its line
# lost too), as the next ones expect.
kill -9 "$(rec o1 | jq -r .foreground.pid)" "$(rec r | jq -r .foreground.pid)"
check "the orchestrator lost" shell_again o1
check "the resources agent lost" shell_again r
printf '%s\n' "${t[o1]}" "${t[11]}" >>"$T/send-drop"
echo "${t[r]}" >"$T/send-fail"
jq --arg w "$w" '. + [{number: 52, html_url: "\($w)/52", title: "Ticket 52", state: "open", assignees: [],
  labels: [{name: "needs-triage"}], issue_dependencies_summary: {blocked_by: 0}, parent: "\($w)/1"}]' \
	"$T/fix/issues.json" >"$T/fix/i" && mv "$T/fix/i" "$T/fix/issues.json"
# A dry run first: it would resume both, so it announces no second one either.
out=$(fanout --dry-run --cwd "$T/work" acme/widgets#1 2>&1 || true)
echo "$out"
check "dry run: would resume the orchestrator" grep -qxF "work / #o1 (${t[o1]}): would resume orchestrator on its session $(rec o1 | jq -r '.labels["karakuri.claude.session"]'): $w/1" <<<"$out"
check "dry run: would resume the resources agent" grep -qxF "work / #r (${t[r]}): would resume resources on its session $(rec r | jq -r '.labels["karakuri.claude.session"]')" <<<"$out"
check "dry run: no second orchestrator announced" grep -qxF "orchestrator: work / #o1 (${t[o1]}), would be resumed; none started" <<<"$out"
check "dry run: no second resources agent announced" grep -qxF "resources: work / #r (${t[r]}), would be resumed; none started" <<<"$out"
check "dry run: would start neither" test "$(grep -c ': would start it in ' <<<"$out")" = 0
check "dry run: still one orchestrator and one resources agent" \
	test "$(hc ls --json --label karakuri.role=orchestrator --label "karakuri.effort=$w/1" | jq '.terminals | length') $(hc ls --json --label karakuri.role=resources | jq '.terminals | length')" = "1 1"
out=$(fanout --cwd "$T/work" acme/widgets#1 2>&1 || true)
echo "$out"
check "the orchestrator is pending" grep -qxF "work / #o1 (${t[o1]}): still a bare shell 2 s after the resume was typed; the next run tries again: $w/1" <<<"$out"
check "the resources agent did not take it" grep -qxF "work / #r (${t[r]}): its shell did not take the resume (hc send failed); the next run tries again" <<<"$out"
check "the frontier is not empty" grep -qF "#52 Ticket 52: not spread, no role" <<<"$out"
check "no second orchestrator for the effort" \
	test "$(hc ls --json --label karakuri.role=orchestrator --label "karakuri.effort=$w/1" | jq -r '[.terminals[].address] | join(" ")')" = "${t[o1]}"
check "no second resources agent" test "$(hc ls --json --label karakuri.role=resources | jq -r '[.terminals[].address] | join(" ")')" = "${t[r]}"
check "says the orchestrator is coming back" grep -qxF "orchestrator: work / #o1 (${t[o1]}), resumed, not up yet" <<<"$out"
check "says the resources agent is coming back" grep -qxF "resources: work / #r (${t[r]}), resumed, not up yet" <<<"$out"
grep -vxF "${t[o1]}" "$T/send-drop" >"$T/send-drop.new" || true
mv "$T/send-drop.new" "$T/send-drop"
rm "$T/send-fail"
jq 'map(select(.number != 52))' "$T/fix/issues.json" >"$T/fix/i" && mv "$T/fix/i" "$T/fix/issues.json"
out=$(resume 2>&1)
echo "$out"
check "both come back once the line goes through" \
	test "$(grep -c "^work / #[or]1\\? (.*): resumed \\(orchestrator\\|resources\\) on its session" <<<"$out")" = 2
grep -vxF "${t[11]}" "$T/send-drop" >"$T/send-drop.new" || true
mv "$T/send-drop.new" "$T/send-drop"

echo "=== GitHub does not answer"
touch "$T/gh-down"
set +e
out=$(resume --wait 1 2>&1)
status=$?
set -e
rm "$T/gh-down"
echo "$out"
check "fails" test "$status" = 1
check "says it waited, then why it gave up" test "$out" = "karakuri resume: GitHub does not answer yet; trying again for up to 1 s
karakuri resume: GitHub did not answer (gh api rate_limit) for 1 s; nothing resumed, only the own tabs' offers above"
check "#11 is still a shell" test "$(rec 11 | jq -c '.argv | length')" = 1

echo "=== a ticket that cannot be read"
lost=$(hc run --bg --keep --no-parent --json --cwd "$T/work" --label "karakuri.ticket=$w/99" --label karakuri.role=implementer -- bash | jq -r .address)
set +e
out=$(resume 2>&1)
status=$?
set -e
echo "$out"
check "fails" test "$status" = 1
check "says which, and leaves it" grep -qxF "$lost: left for the next run, cannot read $w/99" <<<"$out"
check "the others still come back" grep -qF "work / #11 (${t[11]}): resumed implementer" <<<"$out"
check "it is not swept" test "$(hc get "$lost" --json | jq -r .state)" = live
hc kill "$lost" >/dev/null
hc rm "$lost" >/dev/null

echo "=== an orchestrator with no effort, and another role with no ticket, have no rule to come back"
alone=$(hc run --bg --keep --no-parent --json --cwd "$T/work" --label karakuri.role=orchestrator -- bash | jq -r .address)
helper=$(hc run --bg --keep --no-parent --json --cwd "$T/work" --label karakuri.role=helper -- bash | jq -r .address)
before=$(comments | wc -l)
out=$(resume 2>&1)
echo "$out"
for x in "$alone" "$helper"; do
	check "$x is neither resumed nor reported" test "$(grep -cw "$x" <<<"$out" || true)" = 0
	check "$x stays as it is" test "$(hc get "$x" --json | jq -c '[.state, .labels["karakuri.stuck"]]')" = '["live",null]'
done
check "nor commented on" test "$(comments | wc -l)" = "$before"

echo "=== an orchestrator and a resources agent that cannot come back"
for x in o1 r; do printf '%s\n' "$(rec "$x" | jq -r '.labels["karakuri.claude.session"]')" >>"$T/missing"; done
kill -9 "$(rec o1 | jq -r .foreground.pid)" "$(rec r | jq -r .foreground.pid)"
check "the orchestrator lost" shell_again o1
check "the resources agent lost" shell_again r
before=$(comments | wc -l)
set +e
out=$(resume 2>&1)
status=$?
set -e
echo "$out"
check "their run does not fail on them" test "$status" = 0
check "the orchestrator is stuck, told on its effort" grep -qF "work / #o1 (${t[o1]}): cannot come back, its agent exited at once (exit 1) when resumed on its session $(rec o1 | jq -r '.labels["karakuri.claude.session"]'); said so on its effort, $w/1" <<<"$out"
check "the effort's comment says a new orchestrator comes with the next spread" \
	test "$(comments | tail -n +"$((before + 1))" | jq -r 'select(.url == "'"$w/1"'") | .body')" = "karakuri could not bring back the orchestrator of this effort on $(uname -n), work / #o1 (${t[o1]}): its agent exited at once (exit 1) when resumed on its session $(rec o1 | jq -r '.labels["karakuri.claude.session"]'). The next \`karakuri fanout\` for this effort starts a new orchestrator; resume this one's session by hand to keep what it knew."
check "the resources agent is stuck, with no ticket to tell" grep -qxF "work / #r (${t[r]}): cannot come back, its agent exited at once (exit 1) when resumed on its session $(rec r | jq -r '.labels["karakuri.claude.session"]')" <<<"$out"
check "one comment in all" test "$(comments | wc -l)" = "$((before + 1))"
check "both labelled stuck, no comment owed" test "$(for x in o1 r; do rec "$x" | jq -c '[(.labels["karakuri.stuck"] | length > 0), .labels["karakuri.stuck.comment"]]'; done | tr '\n' ' ')" = '[true,null] [true,null] '
out=$(resume 2>&1)
check "a later run lists them as they are" test "$(grep -c '^work / #[or]1\? (.*): left as it is, it could not come back' <<<"$out")" = 2

echo "=== karakuri fanout --resume, and misuse"
out=$("${E[@]}" KARAKURI_PROG="herdr-fanout" bash "$libexec/fanout.sh" --resume --dry-run 2>&1)
check "fanout --resume is the same step" grep -qxF "herdr-fanout: 0 agent(s) resumed" <<<"$out"
for args in "--bogus" "--wait" "--wait x" "--max-working" "--max-working 0" "acme/widgets#1"; do
	# shellcheck disable=SC2086 # split on purpose
	if resume $args >/dev/null 2>&1; then
		echo "FAIL: accepted: $args"
		fails=$((fails + 1))
	else echo "ok: refused: $args"; fi
done
set +e
out=$(fanout --resume acme/widgets#1 2>&1)
status=$?
set -e
check "fanout --resume with an effort is refused" test "$status:$out" = "1:karakuri fanout: --resume takes no effort: it resumes every effort's tabs"
set +e
out=$("${E[@]}" KARAKURI_RESUME_WATCH=0 bash "$libexec/fanout.sh" --resume 2>&1)
status=$?
set -e
check "a watch of 0 s is refused" test "$status:$out" = "1:karakuri fanout: KARAKURI_RESUME_WATCH takes a positive number of seconds"
out=$(resume --help)
check "--help" test "$(head -n 1 <<<"$out")" = "Usage: karakuri resume [options]"

echo "=== $fails failure(s)"
((fails == 0))
