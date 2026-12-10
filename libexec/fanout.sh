#!/usr/bin/env bash
# karakuri fanout (herdr-fanout): spreads an effort's prepared work into herdr tabs, one tab per free ticket that has a
# role, each running that role's template on its ticket.
#
# The tabs are made from the machine that runs herdr-core, so the Herdr app needs nothing: each role starts in a
# herdr-core terminal labelled herdr.space/herdr.tab, and the space and the named tabs go into the core's `herdr-app`
# document, which holds this machine's spaces and tabs and which the app reads and writes (doc.get, then doc.set with
# the version it returned, retried on `conflict`).
#
# One run, under a lock every run on this machine shares:
#   1. the sweep: role tabs whose ticket is closed and whose agent has been quiet for an hour end, and leave the
#      document;
#   2. the effort's frontier, in map order, each ticket's role from the role table;
#   3. per ticket: skipped without a role or over a cap, else read again, claimed, and its role started; a role that
#      does not take its task is ended and its ticket unclaimed;
#   4. one versioned write of the document; when it fails, every terminal this run started ends and its ticket is
#      unclaimed.
# shellcheck disable=SC2310,SC2312 # its functions fail as their last command does, and each caller checks what it needs
set -euo pipefail

# The name this was called by, for its messages: `karakuri fanout`, or the alias herdr-fanout. Not passed on to the
# agents it starts.
prog=${KARAKURI_PROG:-karakuri fanout}
unset KARAKURI_PROG

usage() {
	echo "Usage: $prog [options] [<effort>]"
	cat <<'EOF'

Spreads an effort's prepared work: one herdr tab per ticket on its frontier (its open sub-issues
with no open blocker and no assignee, in map order) that has a role, each running that role's
herdr-core template on its ticket. Each ticket is read again and claimed (assigned to you) just
before its role starts, so running it again opens only what is new.

  <effort>          the map, or any parent issue: https://github.com/<owner>/<repo>/issues/<n>
                    or <owner>/<repo>#<n>. Left out inside a tab this started: that tab's effort
                    (a refill)

The role of each ticket:
  under a wayfinder:map   wayfinder:research -> researcher, wayfinder:grilling and
                          wayfinder:prototype -> hitl, wayfinder:task -> implementer
  under any other issue   ready-for-agent -> implementer
  anything else           no role: left on the frontier, and reported

Options:
  --space <name>    the space for a new effort: the one with that name, unless it holds another
                    effort's tabs, else a new one. Later runs find the effort's space by its
                    terminals' karakuri.effort label; --space is required until there is one
  --cwd <dir>       where the roles start (default: the clone of each ticket's repo, from grove clone)
  --prompt <text>   added after each ticket's task; {map}, {url} and {number} are replaced. Kept in
                    the karakuri.prompt label, which a run from one of the effort's tabs reuses when
                    it gets no --prompt
  --limit <n>       at most n tickets
  --max-agents <n>  at most n Claude Code sessions alive on this machine, in every herdr space,
                    counting those already there (every live claude-code terminal, working, blocked
                    or done and waiting: each holds its memory); default 16
  --max-working <n> researcher and implementer start only while fewer than n agents are working on
                    this machine, counting those this run started; default 6. hitl has no such cap
  --dry-run         print what it would do: claims, starts, ends and writes nothing
  -h, --help        this help

Every run first sweeps the tabs of closed tickets: a terminal labelled karakuri.ticket whose ticket
is closed ends once its agent has been idle or done for an hour, and its tab leaves the document;
a finished one is removed. The terminal it runs in, open tickets, working or blocked agents and
terminals without that label are never touched.
EOF
}

# Stops the run. Once the sweep has removed terminals, their tabs still leave the document first.
die() {
	echo "$prog: $*" >&2
	drop_swept
	exit 1
}

# The write a run that stops early after the sweep still owes the document: the swept tabs out (write_doc, below).
swept_pending=false
drop_swept() {
	local why
	$swept_pending || return 0
	swept_pending=false
	why=$(write_doc) || echo "$prog: cannot drop the swept tabs from the herdr-app document: $why" >&2
}

space_name=""
cwd=""
prompt=""
prompt_given=false
limit=""
max_agents=16
max_working=6
dry_run=false
effort_ref=""
while (($#)); do
	case $1 in
	--space | --cwd | --prompt | --limit | --max-agents | --max-working)
		(($# >= 2)) || die "$1 needs a value"
		case $1 in
		--space) space_name=$2 ;;
		--cwd) cwd=$2 ;;
		--prompt)
			prompt=$2
			prompt_given=true
			;;
		--limit) limit=$2 ;;
		--max-agents) max_agents=$2 ;;
		--max-working) max_working=$2 ;;
		esac
		shift 2
		;;
	--dry-run)
		dry_run=true
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	-*) die "unknown option $1 (see --help)" ;;
	*)
		[[ -z $effort_ref ]] || die "one effort at a time"
		effort_ref=$1
		shift
		;;
	esac
done
[[ -n $effort_ref || -n ${HC_TERMINAL_ID:-} ]] || {
	usage >&2
	exit 2
}
[[ -z $limit || $limit =~ ^[1-9][0-9]*$ ]] || die "--limit takes a positive number"
[[ $max_agents =~ ^[1-9][0-9]*$ ]] || die "--max-agents takes a positive number"
[[ $max_working =~ ^[1-9][0-9]*$ ]] || die "--max-working takes a positive number"

# The core the Herdr app runs here: the declared one, which the package puts first on the PATH.
hc_bin=$(command -v herdr-core || true)
[[ -n $hc_bin ]] || die "herdr-core not found on PATH"

# The run's lock (below), when it holds one, is closed for every herdr-core command: one that finds no core running
# starts it, and a core that inherited the lock would hold it for as long as it runs.
lock_fd=""
hc() {
	if [[ -n $lock_fd ]]; then
		"$hc_bin" "$@" {lock_fd}>&-
	else
		"$hc_bin" "$@"
	fi
}

# One JSON-RPC call to the core; the params come on stdin, so a large document never hits the argument limit.
# Prints the result, or the error's kind on stderr and fails.
rpc() {
	local reply
	reply=$(jq -c --arg method "$1" '{jsonrpc: "2.0", id: 1, method: $method, params: .}' |
		hc connect | jq -c 'select(.id == 1)')
	[[ -n $reply ]] || {
		echo "no reply" >&2
		return 1
	}
	if jq -e 'has("error")' <<<"$reply" >/dev/null; then
		jq -r '.error.data.kind // .error.message' <<<"$reply" >&2
		return 1
	fi
	jq -c '.result' <<<"$reply"
}

new_id() {
	local hex
	hex=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
	printf '%s%s' "$1" "$hex"
}

# A terminal's labels, {} when it has none or is gone.
labels_of() {
	hc get "$1" --json 2>/dev/null | jq -c '.labels // {}' || echo '{}'
}

# The terminal this runs in, when it runs in one: a refill takes its effort, and a run for that effort its words.
here='{}'
if [[ -n ${HC_TERMINAL_ID:-} ]]; then
	here=$(labels_of "$HC_TERMINAL_ID")
fi
refill=false
if [[ -z $effort_ref ]]; then
	effort_ref=$(jq -r '.["karakuri.effort"] // empty' <<<"$here")
	[[ -n $effort_ref ]] ||
		die "this terminal ($HC_TERMINAL_ID) is not one $prog started: name the effort (see --help)"
	refill=true
fi

if [[ $effort_ref =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)/?$ ]] ||
	[[ $effort_ref =~ ^([^/#[:space:]]+/[^/#[:space:]]+)#([0-9]+)$ ]]; then
	repo=${BASH_REMATCH[1]}
	map_number=${BASH_REMATCH[2]}
else
	die "not a GitHub issue: $effort_ref"
fi

# One run at a time on this machine: every session claims as the same GitHub user, so only the lock keeps two runs
# (two tabs refilling at once) off the same ticket, and the cap counts what the run before started.
if ! $dry_run; then
	lock=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/karakuri-fanout.lock
	exec {lock_fd}>>"$lock"
	if ! flock -n "$lock_fd"; then
		echo "$prog: another run holds $lock; waiting for it" >&2
		flock "$lock_fd"
	fi
fi

# The effort: its canonical spelling (grove clones by it, and its label carries it) and whether it is a wayfinder map.
map_json=$(gh api "repos/$repo/issues/$map_number") || die "cannot read $repo#$map_number"
effort_url=$(jq -r .html_url <<<"$map_json")
[[ $effort_url =~ ^https://github\.com/([^/]+/[^/]+)/issues/ ]] && repo=${BASH_REMATCH[1]}
wayfinder=$(jq -r '[.labels[].name] | index("wayfinder:map") != null' <<<"$map_json")
if ! $prompt_given && [[ $(jq -r '.["karakuri.effort"] // empty' <<<"$here") == "$effort_url" ]]; then
	prompt=$(jq -r '.["karakuri.prompt"] // empty' <<<"$here")
fi

# Each ticket's task: its skill, then the rule for heavy jobs, then the words given with --prompt.
# Many agents share this machine: their heavy jobs queue for a slot (`karakuri slot`).
# shellcheck disable=SC2016 # the backticks are text for the agent
slot_rule='Before every heavy job (devenv test, nix flake check, nix build, bats/kcov, sbt, cargo, docker, each side of a critic'"'"'s differential run) take a slot with `karakuri slot run -l "<ticket>: <what>" -- <cmd>` (it may wait: run it in the background), and put this rule in every critic or subagent brief that runs heavy commands.'
task_of() {
	local number=$1 url=$2 text
	if [[ $wayfinder == true ]]; then
		text="/mattpocock-skills:wayfinder $effort_url #$number"
	else
		text="/mattpocock-skills:implement $url"
	fi
	text+=$'\n\n'"$slot_rule"
	if [[ -n $prompt ]]; then
		local words=${prompt//\{map\}/$effort_url}
		words=${words//\{url\}/$url}
		words=${words//\{number\}/$number}
		text+=$'\n\n'"$words"
	fi
	printf '%s' "$text"
}

# The role table: a wayfinder ticket's type, or a plan issue's triage label.
role_of() {
	if [[ $wayfinder == true ]]; then
		jq -r 'if index("wayfinder:research") then "researcher"
			elif index("wayfinder:grilling") or index("wayfinder:prototype") then "hitl"
			elif index("wayfinder:task") then "implementer" else "" end' <<<"$1"
	else
		jq -r 'if index("ready-for-agent") then "implementer" else "" end' <<<"$1"
	fi
}

# A tab's name: `#<n> <title>`, or `<repo>#<n> <title>` for another repo, the title cut at a word boundary so that the
# name fits in 28 characters.
tab_name() {
	jq -rn --arg prefix "$1" --arg title "$2" '
		reduce ($title | [splits("\\s+")][] | select(. != "")) as $w ({name: $prefix, full: false};
			if .full then . elif ((.name + " " + $w) | length) <= 28 then .name += " " + $w else .full = true end)
		| .name'
}

doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || die "cannot read the core's herdr-app document"

# The sweep: the role tabs of closed tickets, on every run, whatever their effort.
now_ms=$(($(date +%s%N) / 1000000))
hour_ms=3600000
swept='[]'
declare -A ticket_state=()
all=$(hc ls --all --json) || die "cannot list the terminals of herdr-core"
mapfile -t addresses < <(jq -r '.terminals[]?.address' <<<"$all")
for t in "${addresses[@]}"; do
	[[ $t != "${HC_TERMINAL_ID:-}" ]] || continue
	rec=$(hc get "$t" --json 2>/dev/null) || continue
	ticket=$(jq -r '.labels["karakuri.ticket"] // empty' <<<"$rec")
	[[ $ticket =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)$ ]] || continue
	if [[ -z ${ticket_state[$ticket]:-} ]]; then
		ticket_state[$ticket]=$(gh api "repos/${BASH_REMATCH[1]}/issues/${BASH_REMATCH[2]}" | jq -r .state) ||
			ticket_state[$ticket]=unknown
	fi
	[[ ${ticket_state[$ticket]} == closed ]] || continue
	quiet=$(jq -r --argjson since $((now_ms - hour_ms)) '
		if .state == "finished" then "finished"
		elif (.status.state == "idle" or .status.state == "done") and (.status_ms // $since + 1) <= $since then "quiet"
		else "" end' <<<"$rec")
	[[ -n $quiet ]] || continue
	if $dry_run; then
		echo "$t: would sweep it, $ticket is closed"
		continue
	fi
	[[ $quiet == finished ]] || hc kill "$t" >/dev/null 2>&1 || true
	if hc rm "$t" >/dev/null 2>&1; then
		echo "$t: swept, $ticket is closed"
		swept=$(jq -c --arg t "$t" '. + [$t]' <<<"$swept")
	else
		echo "$t: cannot sweep it, $ticket is closed" >&2
	fi
done
# The swept terminals are gone, so no later run finds their tabs: whatever exit this run takes from here, the next
# document write drops them, in finish, or in drop_swept when the run stops early.
[[ $swept == '[]' ]] || swept_pending=true

# Puts the new tabs into the document and drops the swept ones, in one versioned write. The app may have written it
# meanwhile, even adding the labelled terminals itself under unnamed tabs: then only the names change. Prints nothing;
# fails with the reason.
tabs='[]'
write_doc() {
	local result status
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		set +e
		result=$(jq -c --arg space "${space:-}" --arg name "$space_name" --arg folder "${folder:-}" \
			--argjson new "${new_space:-false}" --argjson tabs "$tabs" --argjson swept "$swept" '
			def tab($t): {id: $t.tab, name: $t.name,
				root: {type: "row", id: $t.tab, children: [{type: "block", id: $t.pane, content: {terminal: $t.terminal}}]}};
			def swept: [.. | .terminal? // empty | strings] as $ts | any($ts[]; . as $x | $swept | index($x));
			{name: "herdr-app", version: .version, value: ((.value // {}) | .spaces = (.spaces // [])
				| .spaces |= map(if has("tabs") then .tabs |= map(select(swept | not)) else . end)
				| if $tabs == [] then . else
					(if any(.spaces[]; .id == $space) then . else .spaces += [{folder: $folder, id: $space, name: $name, tabs: []}] end)
					| .spaces |= map(if .id != $space then . else
							(if $new and (.name // "") == "" then .name = $name else . end)
							| .tabs = (.tabs // [])
							| reduce $tabs[] as $t (.;
									if any(.tabs[]; .id == $t.tab) then .tabs |= map(if .id == $t.tab then .name = $t.name else . end)
									else .tabs += [tab($t)] end)
						end) end)}' <<<"$doc" | rpc doc.set 2>&1)
		status=$?
		set -e
		((status == 0)) && return 0
		[[ $result == conflict ]] || {
			echo "$result"
			return 1
		}
		doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || {
			echo "cannot read it again"
			return 1
		}
	done
	echo "it kept changing"
}

# Ends the run: writes the document when this run changed what it shows, and exits with the run's status. A failed
# write ends every terminal this run started and unclaims its ticket, since a terminal under no named tab would carry
# neither its ticket's name nor its effort's space.
failed=0
finish() {
	local why t
	swept_pending=false
	if [[ $tabs != '[]' || $swept != '[]' ]] && ! $dry_run; then
		if ! why=$(write_doc); then
			while IFS=$'\t' read -r t number issue_repo; do
				hc kill "$t" >/dev/null 2>&1 || true
				hc rm "$t" >/dev/null 2>&1 || true
				gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
			done < <(jq -r '.[] | [.terminal, .number, .repo] | @tsv' <<<"$tabs")
			[[ $tabs == '[]' ]] || why+="; the roles it started are ended and their tickets unclaimed again"
			die "cannot write the herdr-app document: $why"
		fi
	fi
	exit "$failed"
}

# The frontier, as docs/agents/issue-tracker.md defines it (native blocking only). A ticket may live in another repo.
subs=$(gh api "repos/$repo/issues/$map_number/sub_issues" --paginate --jq '.[]
  | select(.state == "open" and (.assignees | length) == 0 and (.issue_dependencies_summary.blocked_by // 0) == 0)
  | {number, html_url, title, labels: [.labels[]?.name]} | tojson') || die "cannot read the sub-issues of $effort_url"
frontier=()
[[ -z $subs ]] || mapfile -t frontier <<<"$subs"
[[ -z $limit ]] || frontier=("${frontier[@]:0:limit}")
if ((${#frontier[@]} == 0)); then
	echo "$prog: nothing on the frontier of $effort_url"
	finish
fi

# The effort's space: the one its live terminals are in, while the document still holds it.
space=""
new_space=false
mine=$(hc ls --json --label "karakuri.effort=$effort_url") || die "cannot list the terminals of herdr-core"
while read -r t; do
	[[ -n $t ]] || continue
	id=$(labels_of "$t" | jq -r '.["herdr.space"] // empty')
	[[ -n $id ]] || continue
	name=$(jq -r --arg id "$id" '[(.value.spaces // [])[] | select(.id == $id) | .name][0] // empty' <<<"$doc")
	if [[ -n $name ]] || jq -e --arg id "$id" 'any((.value.spaces // [])[]; .id == $id)' <<<"$doc" >/dev/null; then
		space=$id
		space_name=$name
		break
	fi
done < <(jq -r '.terminals[]?.address' <<<"$mine")
if [[ -z $space ]]; then
	if $refill; then
		echo "$prog: the space of $effort_url is closed; nothing spread"
		finish
	fi
	[[ -n $space_name ]] || die "$effort_url has no space yet: pass --space <name>"
	space=$(jq -r --arg name "$space_name" '[(.value.spaces // [])[] | select(.name == $name) | .id][0] // empty' <<<"$doc")
	if [[ -n $space ]]; then
		theirs=$(hc ls --json --label "herdr.space=$space") || die "cannot list the terminals of herdr-core"
		while read -r t; do
			[[ -n $t ]] || continue
			other=$(labels_of "$t" | jq -r '.["karakuri.effort"] // empty')
			[[ -z $other || $other == "$effort_url" ]] ||
				die "the space $space_name holds the tabs of another effort, $other: pick another name"
		done < <(jq -r '.terminals[]?.address' <<<"$theirs")
	else
		space=$(new_id sp)
		new_space=true
	fi
fi

# Room under --max-agents: every live Claude Code session in any herdr space counts against it, idle (done) ones too.
# The cap on working agents counts every terminal whose agent reports working, whoever started it.
live=$(hc ls --json) || die "cannot count the agents running in herdr-core"
running=$(jq '[.terminals[]? | select(.agent == "claude-code" and .state == "live")] | length' <<<"$live")
working=$(jq '[.terminals[]? | select(.state == "live" and .status == "working")] | length' <<<"$live")
room=$((max_agents - running))
((room > 0)) || room=0
echo "agents: $running alive, at most $max_agents, room for $room"
echo "working: $working, researcher and implementer start while fewer than $max_working"
if ((room == 0)); then
	echo "$prog: no room for another agent (--max-agents $max_agents); nothing opened"
	finish
fi

# Where roles on a repo start: --cwd, else that repo's clone.
folder_of() {
	if [[ -n $cwd ]]; then
		echo "$cwd"
	elif $dry_run; then
		echo "$HOME/git/$1"
	else
		grove clone "$1" | tail -n 1
	fi
}
folder=$(folder_of "$repo") || die "cannot clone $repo"
[[ $dry_run == true || -d $folder ]] || die "no such folder: $folder"

new_note=""
if $new_space; then new_note=", new"; fi
echo "space: ${space_name:-(unnamed)} ($space$new_note)"
echo "folder: $folder"
started=0
afk=0
for line in "${frontier[@]}"; do
	number=$(jq -r .number <<<"$line")
	url=$(jq -r .html_url <<<"$line")
	[[ $url =~ ^https://github\.com/([^/]+/[^/]+)/issues/[0-9]+$ ]] || {
		echo "not an issue: $url, skipped" >&2
		failed=1
		continue
	}
	# A ticket in another repo is claimed there, its role starts in that repo's clone, and its tab says which repo.
	issue_repo=${BASH_REMATCH[1]}
	prefix="#$number"
	[[ $issue_repo == "$repo" ]] || prefix="${issue_repo#*/}#$number"
	name=$(tab_name "$prefix" "$(jq -r '.title // ""' <<<"$line")")
	labels=$(jq -c .labels <<<"$line")
	role=$(role_of "$labels")
	if [[ -z $role ]]; then
		echo "$name: not spread, no role for its labels ($(jq -r 'if . == [] then "none" else join(", ") end' <<<"$labels")): $url"
		continue
	fi
	if [[ $role != hitl ]] && ((working + afk >= max_working)); then
		echo "$name: not spread, $((working + afk)) agents working (--max-working $max_working): $url"
		continue
	fi
	if ((started >= room)); then
		echo "$name: not spread, no room for another agent (--max-agents $max_agents): $url"
		continue
	fi
	issue_folder=$folder
	if [[ $issue_repo != "$repo" ]]; then
		if ! issue_folder=$(folder_of "$issue_repo") || [[ $dry_run == false && ! -d $issue_folder ]]; then
			echo "$name: no clone of $issue_repo, skipped" >&2
			failed=1
			continue
		fi
	fi
	text=$(task_of "$number" "$url")
	if $dry_run; then
		where=""
		[[ $issue_folder == "$folder" ]] || where=" in $issue_folder"
		printf '%s: would claim %s and start %s%s: %q\n' "$name" "$url" "$role" "$where" "$text"
		started=$((started + 1))
		[[ $role == hitl ]] || afk=$((afk + 1))
		continue
	fi
	# The frontier may be minutes old by now: the ticket must still be open, unclaimed and unblocked.
	if ! now=$(gh api "repos/$issue_repo/issues/$number"); then
		echo "$name: cannot read $url again, skipped" >&2
		failed=1
		continue
	fi
	gone=$(jq -r 'if .state != "open" then "closed" elif (.assignees | length) > 0 then "claimed"
		elif (.issue_dependencies_summary.blocked_by // 0) > 0 then "blocked" else "" end' <<<"$now")
	if [[ -n $gone ]]; then
		echo "$name: not spread, $gone meanwhile: $url"
		continue
	fi
	gh issue edit "$number" -R "$issue_repo" --add-assignee @me >/dev/null || {
		echo "$name: cannot claim $url, skipped" >&2
		failed=1
		continue
	}
	tab=$(new_id tb)
	run_labels=(--label "herdr.space=$space" --label "herdr.tab=$tab" --label herdr.seen=0
		--label "karakuri.effort=$effort_url" --label "karakuri.ticket=$url" --label "karakuri.role=$role")
	[[ -z $prompt ]] || run_labels+=(--label "karakuri.prompt=$prompt")
	if ! out=$(hc run --bg --keep --no-parent --json --cwd "$issue_folder" "${run_labels[@]}" -- "$role" "$text"); then
		echo "$name: $role did not start; $url is unclaimed again" >&2
		gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
		failed=1
		continue
	fi
	terminal=$(jq -r .address <<<"$out")
	# A role that did not take its task (stuck at a dialog, say) is ended, so the ticket goes back to the frontier.
	if [[ $(jq -r '.first_message.sent // false' <<<"$out") != true ]]; then
		why=$(jq -r '.first_message.reason // "no reason given"' <<<"$out")
		hc kill "$terminal" >/dev/null 2>&1 || true
		hc rm "$terminal" >/dev/null 2>&1 || true
		gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
		echo "$name: $role did not take its task ($why); ended, and $url is unclaimed again" >&2
		failed=1
		continue
	fi
	echo "$name: $role in $terminal, $url"
	started=$((started + 1))
	[[ $role == hitl ]] || afk=$((afk + 1))
	pane=$(new_id p)
	tabs=$(jq -c --arg tab "$tab" --arg name "$name" --arg pane "$pane" --arg terminal "$terminal" \
		--arg number "$number" --arg repo "$issue_repo" \
		'. + [{tab: $tab, name: $name, pane: $pane, terminal: $terminal, number: $number, repo: $repo}]' <<<"$tabs")
done
finish
