#!/usr/bin/env bash
# karakuri fanout (herdr-fanout): one herdr tab per ticket on a map's frontier, named issue-<n>, each running an agent
# on its ticket.
#
# The tabs are made from the machine that runs herdr-core, so the Herdr app needs nothing: each agent starts in a
# herdr-core terminal labelled herdr.space/herdr.tab, and the space and the named tabs go into the core's `herdr-app`
# document, which holds this machine's spaces and tabs and which the app reads and writes (doc.get, then doc.set with
# the version it returned, retried on `conflict`).
set -euo pipefail

# The name this was called by, for its messages: `karakuri fanout`, or the alias herdr-fanout. Not passed on to the
# agents it starts.
prog=${KARAKURI_PROG:-karakuri fanout}
unset KARAKURI_PROG

usage() {
	echo "Usage: $prog [options] <map>"
	cat <<'EOF'

Opens one herdr tab per ticket on the map's frontier: its open sub-issues with no open blocker and no
assignee, in map order. Each tab is named issue-<n> and runs an agent on that ticket. Each ticket is
claimed (assigned to you) before its agent starts, so running it again opens only what is new.
It opens no more tabs than --max-agents leaves room for, counting the agents already running here.

  <map>             the map, or any parent issue: https://github.com/<owner>/<repo>/issues/<n>
                    or <owner>/<repo>#<n>

Options:
  --space <name>    the herdr space for the tabs: the one with that name, else a new one
                    (default: the space of the herdr tab this runs in)
  --cwd <dir>       where the agents start (default: the clone of each ticket's repo, from grove clone)
  --agent <cmd>     the agent, split on spaces (default: claude --dangerously-skip-permissions)
  --prompt <text>   its first message; {map}, {url} and {number} are replaced (default:
                    /mattpocock-skills:wayfinder {map} #{number} under a wayfinder:map,
                    /mattpocock-skills:implement {url} otherwise, each followed by the rule to take
                    an agent-slot before every heavy job)
  --limit <n>       at most n tickets
  --max-agents <n>  at most n Claude Code sessions alive on this machine, in every herdr space,
                    counting those already there (every live claude-code terminal, working, blocked
                    or done and waiting: each holds its memory); default 16
  --dry-run         print what it would do: claims nothing, starts nothing, writes nothing
  -h, --help        this help
EOF
}

die() {
	echo "$prog: $*" >&2
	exit 1
}

space_name=""
cwd=""
agent="claude --dangerously-skip-permissions"
prompt=""
limit=""
max_agents=16
dry_run=false
map_ref=""
while (($#)); do
	case $1 in
	--space | --cwd | --agent | --prompt | --limit | --max-agents)
		(($# >= 2)) || die "$1 needs a value"
		case $1 in
		--space) space_name=$2 ;;
		--cwd) cwd=$2 ;;
		--agent) agent=$2 ;;
		--prompt) prompt=$2 ;;
		--limit) limit=$2 ;;
		--max-agents) max_agents=$2 ;;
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
		[[ -z $map_ref ]] || die "one map at a time"
		map_ref=$1
		shift
		;;
	esac
done
[[ -n $map_ref ]] || {
	usage >&2
	exit 2
}
[[ -z $limit || $limit =~ ^[1-9][0-9]*$ ]] || die "--limit takes a positive number"
[[ $max_agents =~ ^[1-9][0-9]*$ ]] || die "--max-agents takes a positive number"
read -r -a agent_argv <<<"$agent"
((${#agent_argv[@]})) || die "--agent is empty"

if [[ $map_ref =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)/?$ ]] ||
	[[ $map_ref =~ ^([^/#[:space:]]+/[^/#[:space:]]+)#([0-9]+)$ ]]; then
	repo=${BASH_REMATCH[1]}
	map_number=${BASH_REMATCH[2]}
else
	die "not a GitHub issue: $map_ref"
fi

# The core the Herdr app runs here, found the way the app finds it.
hc_bin=$(command -v herdr-core || true)
[[ -n $hc_bin ]] || hc_bin=$HOME/.local/bin/herdr-core
[[ -x $hc_bin ]] || die "herdr-core not found on PATH nor at $hc_bin"

# One JSON-RPC call to the core; the params come on stdin, so a large document never hits the argument limit.
# Prints the result, or the error's kind on stderr and fails.
rpc() {
	local reply
	reply=$(jq -c --arg method "$1" '{jsonrpc: "2.0", id: 1, method: $method, params: .}' |
		"$hc_bin" connect | jq -c 'select(.id == 1)')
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

# The map: its canonical spelling (grove clones by it) and whether it is a wayfinder map.
map_json=$(gh api "repos/$repo/issues/$map_number") || die "cannot read $repo#$map_number"
map_url=$(jq -r .html_url <<<"$map_json")
[[ $map_url =~ ^https://github\.com/([^/]+/[^/]+)/issues/ ]] && repo=${BASH_REMATCH[1]}
wayfinder=$(jq -r '[.labels[].name] | index("wayfinder:map") != null' <<<"$map_json")
if [[ -z $prompt ]]; then
	# Many agents share this machine: their heavy jobs queue for a slot (`karakuri slot`, which the alias agent-slot runs).
	# shellcheck disable=SC2016 # the backticks are text for the agent
	slot_rule='Before every heavy job (devenv test, nix flake check, nix build, bats/kcov, sbt, cargo, docker, each side of a critic'"'"'s differential run) take a slot with `agent-slot run -l "<ticket>: <what>" -- <cmd>` (it may wait: run it in the background), and put this rule in every critic or subagent brief that runs heavy commands.'
	if [[ $wayfinder == true ]]; then
		prompt="/mattpocock-skills:wayfinder {map} #{number}"$'\n\n'"$slot_rule"
	else
		prompt="/mattpocock-skills:implement {url}"$'\n\n'"$slot_rule"
	fi
fi

# The frontier, as docs/agents/issue-tracker.md defines it (native blocking only). A ticket may live in another repo.
subs=$(gh api "repos/$repo/issues/$map_number/sub_issues" --paginate --jq '.[]
  | select(.state == "open" and (.assignees | length) == 0 and (.issue_dependencies_summary.blocked_by // 0) == 0)
  | "\(.number)\t\(.html_url)"') || die "cannot read the sub-issues of $map_url"
frontier=()
[[ -z $subs ]] || mapfile -t frontier <<<"$subs"
[[ -z $limit ]] || frontier=("${frontier[@]:0:limit}")
if ((${#frontier[@]} == 0)); then
	echo "$prog: nothing on the frontier of $map_url"
	exit 0
fi

# Room under --max-agents: every live Claude Code session in any herdr space counts against it, idle (done) ones too.
running=$("$hc_bin" ls --json |
	jq '[.terminals[]? | select(.agent == "claude-code" and .state == "live")] | length') ||
	die "cannot count the agents running in herdr-core"
room=$((max_agents - running))
((room > 0)) || room=0
echo "agents: $running alive, at most $max_agents, room for $room"
if ((room == 0)); then
	echo "$prog: no room for another agent (--max-agents $max_agents); nothing opened"
	exit 0
fi
if ((room < ${#frontier[@]})); then
	echo "$prog: room for $room of the ${#frontier[@]} tickets on the frontier; the rest wait for a later run"
	frontier=("${frontier[@]:0:room}")
fi

# Where agents on a repo start: --cwd, else that repo's clone.
folder_of() {
	if [[ -n $cwd ]]; then
		echo "$cwd"
	elif $dry_run; then
		echo "$HOME/git/$1"
	else
		grove clone "$1" | tail -n 1
	fi
}
# shellcheck disable=SC2310 # folder_of fails as its last command does
folder=$(folder_of "$repo") || die "cannot clone $repo"
[[ $dry_run == true || -d $folder ]] || die "no such folder: $folder"

# The space: by name, or the one this runs in.
# shellcheck disable=SC2310 # rpc checks each step and returns 1 on failure
doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || die "cannot read the core's herdr-app document"
new_space=false
if [[ -n $space_name ]]; then
	space=$(jq -r --arg name "$space_name" '[(.value.spaces // [])[] | select(.name == $name) | .id][0] // empty' <<<"$doc")
	if [[ -z $space ]]; then
		space=$(new_id sp)
		new_space=true
	fi
else
	[[ -n ${HC_TERMINAL_ID:-} ]] || die "not in a herdr tab: pass --space <name>"
	space=$("$hc_bin" get "$HC_TERMINAL_ID" --json | jq -r '.labels["herdr.space"] // empty')
	[[ -n $space ]] || die "this terminal ($HC_TERMINAL_ID) is in no herdr space: pass --space <name>"
	space_name=$(jq -r --arg id "$space" '[(.value.spaces // [])[] | select(.id == $id) | .name][0] // ""' <<<"$doc")
fi

# Agents start in the user's login shell, which stays open when the agent exits: the launcher the Herdr app uses.
# shellcheck disable=SC2016 # expanded by the shell it starts, not here
launcher='shell=${SHELL:-/bin/sh}
case "${shell##*/}" in
  fish) exec "$shell" -lic '\''command $argv[2..]; exec $argv[1] -li'\'' "$shell" "$@" ;;
  sh|bash|zsh|dash|ksh) exec "$shell" -lic '\''"$@"; exec "$0" -li'\'' "$shell" "$@" ;;
  *) exec sh -c '\''"$@"; exec "${SHELL:-sh}" -i'\'' sh "$@" ;;
esac'

new_note=""
if $new_space; then new_note=", new"; fi
echo "space: ${space_name:-(unnamed)} ($space$new_note)"
echo "folder: $folder"
tabs='[]'
failed=0
for line in "${frontier[@]}"; do
	number=${line%%$'\t'*}
	url=${line#*$'\t'}
	[[ $url =~ ^https://github\.com/([^/]+/[^/]+)/issues/[0-9]+$ ]] || {
		echo "not an issue: $url, skipped" >&2
		failed=1
		continue
	}
	# A ticket in another repo is claimed there, its agent starts in that repo's clone, and its tab says which repo.
	issue_repo=${BASH_REMATCH[1]}
	name="issue-$number"
	issue_folder=$folder
	if [[ $issue_repo != "$repo" ]]; then
		name="${issue_repo#*/}-issue-$number"
		# shellcheck disable=SC2310 # folder_of fails as its last command does
		if ! issue_folder=$(folder_of "$issue_repo") || [[ $dry_run == false && ! -d $issue_folder ]]; then
			echo "$name: no clone of $issue_repo, skipped" >&2
			failed=1
			continue
		fi
	fi
	text=${prompt//\{map\}/$map_url}
	text=${text//\{url\}/$url}
	text=${text//\{number\}/$number}
	if $dry_run; then
		where=""
		[[ $issue_folder == "$folder" ]] || where=" in $issue_folder"
		printf '%s: would claim %s and run%s: %s %q\n' "$name" "$url" "$where" "${agent_argv[*]}" "$text"
		continue
	fi
	gh issue edit "$number" -R "$issue_repo" --add-assignee @me >/dev/null || {
		echo "$name: cannot claim $url, skipped" >&2
		failed=1
		continue
	}
	tab=$(new_id tb)
	if ! started=$("$hc_bin" run --bg --keep --no-parent --json --cwd "$issue_folder" \
		--label "herdr.space=$space" --label "herdr.tab=$tab" --label herdr.seen=0 \
		-- sh -c "$launcher" sh "${agent_argv[@]}" "$text"); then
		echo "$name: the agent did not start; $url is unclaimed again" >&2
		gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
		failed=1
		continue
	fi
	terminal=$(jq -r .address <<<"$started")
	echo "$name: $terminal, $url"
	pane=$(new_id p)
	tabs=$(jq -c --arg tab "$tab" --arg name "$name" --arg pane "$pane" --arg terminal "$terminal" \
		'. + [{tab: $tab, name: $name, pane: $pane, terminal: $terminal}]' <<<"$tabs")
done
$dry_run && exit 0
[[ $tabs != '[]' ]] || exit 1

# Put the space and the named tabs into the document. The app may have written it meanwhile, even adding the
# labelled terminals itself under unnamed tabs: then only the names change.
for _ in 1 2 3 4 5 6 7 8 9 10; do
	set +e
	result=$(jq -c --arg space "$space" --arg name "$space_name" --arg folder "$folder" --argjson new "$new_space" \
		--argjson tabs "$tabs" '
    def tab($t): {id: $t.tab, name: $t.name,
      root: {type: "row", id: $t.tab, children: [{type: "block", id: $t.pane, content: {terminal: $t.terminal}}]}};
    {name: "herdr-app", version: .version, value: ((.value // {}) | .spaces = (.spaces // [])
      | if any(.spaces[]; .id == $space) then . else .spaces += [{folder: $folder, id: $space, name: $name, tabs: []}] end
      | .spaces |= map(if .id != $space then . else
          (if $new and (.name // "") == "" then .name = $name else . end)
          | .tabs = (.tabs // [])
          | reduce $tabs[] as $t (.;
              if any(.tabs[]; .id == $t.tab) then .tabs |= map(if .id == $t.tab then .name = $t.name else . end)
              else .tabs += [tab($t)] end)
        end))}' <<<"$doc" | rpc doc.set 2>&1)
	status=$?
	set -e
	((status == 0)) && exit "$failed"
	[[ $result == conflict ]] || die "cannot write the tabs into the herdr-app document: $result"
	# shellcheck disable=SC2310 # rpc checks each step and returns 1 on failure
	doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || die "cannot read the core's herdr-app document"
done
die "the herdr-app document kept changing; the agents run, in unnamed tabs"
