#!/usr/bin/env bash
# karakuri handoff: an agent near the end of its context window hands its work to a fresh Claude session in a new
# herdr tab, right after its own in its space, which carries on from a summary the agent wrote.
#
# The summary file's content is the new session's first message, read here and never through a shell. An own tab (one
# with no karakuri.role label) stays open and idle, and the new one runs `karakuri trust-clone claude`, on the model
# the caller's Claude was started with and with --dangerously-skip-permissions when the caller's session runs with it
# (karakuri.claude.bypass and .proc, which `karakuri session-label` writes), and the summary as its prompt. A role tab
# hands over its role: the new terminal runs the role's template, as `karakuri fanout` starts it, with the task fanout
# gives that role (`fanout.sh --task`) and the summary, and takes over the labels karakuri reads (karakuri.role,
# .ticket, .effort, .prompt); the effort's orchestrator is told through `karakuri msg`, and the caller ends and leaves
# the `herdr-app` document as `karakuri done` does, so that fanout and resume see one tab per ticket. A role tab
# refuses, as `karakuri done` does, while its working tree holds anything uncommitted or unpushed. An hc child (a
# terminal with a parent waiting on it) never hands off.
set -euo pipefail

# The name this was called by, for its messages, and the folder of the other subcommands' scripts, which `karakuri`
# passes on: `karakuri msg` runs from there. Neither goes on to what those start.
prog=${KARAKURI_PROG:-karakuri handoff}
self=$(readlink -f "${BASH_SOURCE[0]}")
libexec=${KARAKURI_LIBEXEC:-${self%/*}}
unset KARAKURI_PROG KARAKURI_LIBEXEC

usage() {
	echo "Usage: $prog <summary file> [--name <tab name>]"
	cat <<'EOF'

Hands this agent's work to a fresh Claude session in a new herdr tab, placed right after this
terminal's tab in its space and started in the current folder, with the summary file's content
as its first message. The new tab is named <tab name>, else this tab's name followed by " →"
(an orchestrator's and the resources agent's keep their name as it is).

  An own tab (no karakuri.role label) stays open; the new tab runs
  `karakuri trust-clone claude [--model <model>] [--dangerously-skip-permissions] -- <summary>`:
  the model this terminal's Claude was started with, and the flag when its session runs with it
  (karakuri.claude.bypass=1).

  A role tab hands over its role, in order, stopping at the first step that fails:
  1. refuses while the git working tree it runs in has anything uncommitted, or commits on no
     remote (when it has an origin), as `karakuri done` does: run it from your worktree;
  2. starts the role's herdr-core template in a terminal labelled with this one's
     karakuri.role, .ticket, .effort and .prompt, and puts its tab into the herdr-app document.
     Its task is what `karakuri fanout` gives the role (`karakuri fanout --task`: the ticket's
     skill, the slot rule and the standing words; an orchestrator's effort and words), a line
     saying a session handed off, and the summary;
  3. tells the orchestrator of the effort with `karakuri msg orchestrator`
     ("<ticket>: handed off to <tab> (<terminal>)"); an orchestrator and the resources agent
     tell nobody, and no live orchestrator is no failure;
  4. takes those labels off this terminal, takes it out of its tab in the herdr-app document,
     and ends and removes it, which ends this session.

Until the new agent has taken its first message nothing changes here. It runs only inside a
herdr terminal ($HC_TERMINAL_ID) with no hc parent: a critic or a helper another terminal started
and waits on never hands off.

Environment:
  KARAKURI_HANDOFF_WATCH  how long, in seconds, a new own-tab agent has to report its status
                          (default: 60)
EOF
}

die() {
	echo "$prog: $*" >&2
	exit 1
}
misuse() {
	echo "$prog: $* (see --help)" >&2
	exit 2
}

file=""
name=""
named=false
while (($#)); do
	case $1 in
	-h | --help)
		usage
		exit 0
		;;
	--name)
		(($# >= 2)) || misuse "--name takes a tab name"
		name=$2
		named=true
		shift 2
		;;
	--name=*)
		name=${1#--name=}
		named=true
		shift
		;;
	--)
		shift
		for arg in "$@"; do
			[[ -z $file ]] || misuse "one summary file only"
			file=$arg
		done
		shift $#
		;;
	-*) misuse "unknown option $1" ;;
	*)
		[[ -z $file ]] || misuse "one summary file only"
		file=$1
		shift
		;;
	esac
done
[[ -n $file ]] || {
	usage >&2
	exit 2
}
if $named; then
	name=${name//$'\n'/ }
	[[ -n ${name//[[:space:]]/} ]] || misuse "--name takes a tab name"
fi
watch_s=${KARAKURI_HANDOFF_WATCH:-60}
[[ $watch_s =~ ^[1-9][0-9]*$ ]] || die "KARAKURI_HANDOFF_WATCH takes a positive number of seconds"

[[ -n ${HC_TERMINAL_ID:-} ]] || die "not in a herdr terminal (no \$HC_TERMINAL_ID): nothing handed off"
me=$HC_TERMINAL_ID

# The summary, byte for byte (a NUL ends it): read takes it whole, trailing newlines included, and it is passed on as
# one argument, never through a shell. A process argument holds at most 128 KiB, counted in bytes.
[[ -f $file && -r $file ]] || die "cannot read the summary file $file: nothing handed off"
summary=""
IFS= read -r -d '' summary <"$file" || true
[[ -n ${summary//[[:space:]]/} ]] || die "the summary file $file is empty: nothing handed off"
bytes=$(wc -c <"$file") || die "cannot read the summary file $file: nothing handed off"
((bytes <= 100000)) || die "the summary file $file is over 100000 bytes: nothing handed off"
here=$PWD

# The core the Herdr app runs here, found the way `karakuri fanout` finds it.
hc_bin=$(command -v herdr-core || true)
[[ -n $hc_bin ]] || hc_bin=$HOME/.local/bin/herdr-core
[[ -x $hc_bin ]] || die "herdr-core not found on PATH nor at $hc_bin"

# This terminal and its role.
rec=$("$hc_bin" get "$me" --json 2>/dev/null) || die "herdr-core does not know this terminal ($me)"
label() { jq -r --arg k "$1" '.labels[$k] // empty' <<<"$rec"; }
role=$(label karakuri.role)
effort=$(label karakuri.effort)
ticket=$(label karakuri.ticket)
prompt=$(label karakuri.prompt)
space=$(label herdr.space)
bypass=$(label karakuri.claude.bypass)
proc=$(label karakuri.claude.proc)

# An hc child (a critic, a delegated helper) has a parent waiting on it: a new session with no parent would leave that
# parent waiting on an idle terminal, and outlive its `hc kill`.
parent=$(jq -r '.parent // empty' <<<"$rec")
[[ -z $parent ]] ||
	die "this terminal is an hc child of $parent, which waits on it: only a tab nobody waits on hands off; nothing handed off"

# A role tab's working tree: nothing uncommitted, and, with an origin, no commit on no remote, as `karakuri done`
# checks it. Where git cannot tell, it refuses, as grove does.
if [[ -n $role ]] && top=$(git rev-parse --show-toplevel 2>/dev/null); then
	dirty=$(git status --porcelain 2>/dev/null) || die "git cannot read the state of $top; nothing handed off"
	if [[ -n $dirty ]]; then
		{
			echo "$prog: $top has uncommitted changes: commit and push them, then run it again; nothing handed off"
			git status --short
		} >&2
		exit 1
	fi
	if git config remote.origin.url >/dev/null 2>&1; then
		unpushed=$(git rev-list --count HEAD --not --remotes 2>/dev/null) ||
			die "git cannot tell whether $top has unpushed commits; nothing handed off"
		if ((unpushed > 0)); then
			{
				echo "$prog: $top has $unpushed commit(s) on no remote: push them, then run it again; nothing handed off"
				git log --oneline HEAD --not --remotes
			} >&2
			exit 1
		fi
	fi
fi

# One JSON-RPC call to the core; the params come on stdin. Prints the result, or the error's kind on stderr and fails.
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

# Writes the herdr-app document as the jq program given makes it from its value ($me, $space, $tab, $name, $pane and
# $terminal bound), with the version read, again on `conflict`, since the app writes the document too. Prints nothing;
# fails with the reason.
write_doc() {
	local program=$1 doc value was result status
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		# shellcheck disable=SC2310 # rpc says why it failed
		doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get 2>&1) || {
			echo "cannot read it: $doc"
			return 1
		}
		value=$(jq -c --arg me "$me" --arg space "$space" --arg tab "$tab" --arg name "$name" --arg pane "$pane" \
			--arg terminal "$terminal" "(.value // {}) | .spaces = (.spaces // []) | $program" <<<"$doc")
		was=$(jq -c '(.value // {}) | .spaces = (.spaces // [])' <<<"$doc")
		[[ $value != "$was" ]] || return 0
		set +e
		result=$(jq -c --argjson value "$value" '{name: "herdr-app", version: .version, value: $value}' <<<"$doc" |
			rpc doc.set 2>&1)
		status=$?
		set -e
		((status == 0)) && return 0
		[[ $result == conflict ]] || {
			echo "$result"
			return 1
		}
	done
	echo "it kept changing"
}

new_id() {
	local hex
	hex=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
	printf '%s%s' "$1" "$hex"
}

# Where this terminal is shown: the space and the tab of the document that show it, else its herdr.space label (the
# new tab then goes last in that space). The new tab goes right after.
# shellcheck disable=SC2310 # rpc says why it failed
doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || die "cannot read the core's herdr-app document; nothing handed off"
# shellcheck disable=SC2016 # jq's variables
at=$(jq -c --arg me "$me" '[(.value.spaces // [])[] | .id as $s | .name as $sn | (.tabs // [])[]
	| select([.. | .terminal? // empty | strings] | index($me) != null)
	| {space: $s, space_name: ($sn // ""), name: (.name // "")}][0] // empty' <<<"$doc")
if [[ -n $at ]]; then
	space=$(jq -r .space <<<"$at")
	space_name=$(jq -r .space_name <<<"$at")
	tab_name=$(jq -r .name <<<"$at")
else
	[[ -n $space ]] ||
		die "this terminal is in no herdr space (no herdr.space label, and no tab of the herdr-app document shows it); nothing handed off"
	space_name=$(jq -r --arg s "$space" '[(.value.spaces // [])[] | select(.id == $s) | .name // ""][0] // empty' <<<"$doc")
	jq -e --arg s "$space" 'any((.value.spaces // [])[]; .id == $s)' <<<"$doc" >/dev/null ||
		die "its space, $space, is not in the herdr-app document; nothing handed off"
	tab_name=""
fi
space_name=${space_name:-$space}
# The orchestrator and the resources agent are known by their tab's name, which the new tab keeps.
if ! $named; then
	if [[ $role == orchestrator || $role == resources ]]; then
		name=${tab_name:-$role}
	else
		name=${tab_name:-handoff}
		[[ $name == *" →" ]] || name+=" →"
	fi
fi

# The model the caller's Claude was started with (--model on the command line of the process karakuri.claude.proc
# names: <boot id>/<pid>/<start time>), for an own tab's new session; none when it cannot tell, and Claude picks its
# default.
model=""
if [[ -z $role && $proc =~ ^([^/]+)/([0-9]+)/([0-9]+)$ ]]; then
	pid=${BASH_REMATCH[2]}
	start=${BASH_REMATCH[3]}
	boot=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null) || boot=""
	stat=$(cat "/proc/$pid/stat" 2>/dev/null) || stat=""
	read -r -a fields <<<"${stat##*) }"
	if [[ ${BASH_REMATCH[1]} == "$boot" && -n $stat && ${fields[19]:-} == "$start" ]] &&
		mapfile -d '' -t argv <"/proc/$pid/cmdline" 2>/dev/null; then
		for ((i = 0; i < ${#argv[@]}; i++)); do
			case ${argv[i]} in
			--model) model=${argv[i + 1]:-} ;;
			--model=*) model=${argv[i]#--model=} ;;
			*) ;;
			esac
		done
	fi
fi
lead_in="The session before you in this role handed off its work before its context window ran out. Carry on from its summary:"

# What the new terminal runs: the role's template, or Claude Code on the summary.
if [[ -n $role ]]; then
	templates=$("$hc_bin" templates --json) || die "cannot read herdr-core's templates; nothing handed off"
	jq -e --arg role "$role" 'any(.templates[]?; .name == $role)' <<<"$templates" >/dev/null ||
		die "no herdr-core template for its role, $role; nothing handed off"
	# What `karakuri fanout` gives this role (its ticket's skill, the slot rule, the standing words; an orchestrator's
	# effort and words), as fanout builds it, then the summary.
	task=$(KARAKURI_PROG="karakuri fanout" "$libexec/fanout.sh" --task "$me") ||
		die "cannot build the task karakuri fanout gives $role; nothing handed off"
	run=("$role" "$task"$'\n\n'"$lead_in"$'\n\n'"$summary")
else
	run=(karakuri trust-clone claude)
	[[ -z $model ]] || run+=(--model "$model")
	[[ $bypass != 1 ]] || run+=(--dangerously-skip-permissions)
	run+=(-- "$summary")
fi
tab=$(new_id tb)
pane=$(new_id p)
labels=(--label "herdr.space=$space" --label "herdr.tab=$tab" --label herdr.seen=0)
if [[ -n $role ]]; then
	labels+=(--label "karakuri.role=$role")
	[[ -z $ticket ]] || labels+=(--label "karakuri.ticket=$ticket")
	[[ -z $effort ]] || labels+=(--label "karakuri.effort=$effort")
	[[ -z $prompt ]] || labels+=(--label "karakuri.prompt=$prompt")
fi

# Started as from no terminal, as `karakuri fanout` starts its roles: a launch from a terminal would wrap the summary
# in <hc from="<this terminal>" reach="hc send ..."> and point the new agent at a terminal about to end.
out=$(env -u HC_TERMINAL_ID "$hc_bin" run --bg --keep --no-parent --json --cwd "$here" "${labels[@]}" -- "${run[@]}") ||
	die "the new agent did not start; nothing handed off"
terminal=$(jq -r .address <<<"$out")
# Ends the new terminal when something after its start fails, takes its tab out of the document once it is there,
# and stops.
added=false
undo() {
	"$hc_bin" kill "$terminal" >/dev/null 2>&1 || true
	"$hc_bin" rm "$terminal" >/dev/null 2>&1 || true
	# shellcheck disable=SC2016,SC2310 # jq's variables; write_doc says why it failed
	! $added || write_doc '.spaces |= map(if (.tabs? | type) == "array" then .tabs |= map(select(.id != $tab)) else . end)' \
		>/dev/null || echo "$prog: its tab $name stays in the herdr-app document" >&2
	die "$*; the new agent is ended, nothing handed off"
}
sent=$(jq -r '.first_message.sent // false' <<<"$out")
if [[ -n $role && $sent != true ]]; then
	why=$(jq -r '.first_message.reason // "no reason given"' <<<"$out")
	undo "$role did not take the summary ($why)"
fi

# Its tab, right after this terminal's, or last in the space; renamed when the app has already put it there.
# shellcheck disable=SC2016 # jq's variables
add='.spaces |= map(if .id != $space then . else .tabs = (.tabs // [])
	| if any(.tabs[]; .id == $tab) then .tabs |= map(if .id == $tab then .name = $name else . end)
	else (.tabs | map([.. | .terminal? // empty | strings] | index($me) != null) | index(true)) as $i
		| {id: $tab, name: $name, root: {type: "row", id: $tab,
			children: [{type: "block", id: $pane, content: {terminal: $terminal}}]}} as $new
		| .tabs = (if $i == null then .tabs + [$new] else .tabs[:$i + 1] + [$new] + .tabs[$i + 1:] end) end end)'
# shellcheck disable=SC2310 # write_doc says why it failed
why=$(write_doc "$add") || undo "cannot write the herdr-app document: $why"
added=true
echo "handed off to $space_name / $name ($terminal)"

if [[ -z $role ]]; then
	# An own tab: the new agent is up once it reports a status of its own. One that exits at once is ended; one that
	# stays silent (stopped at a screen) is left for the person to see.
	for ((i = 0; i < watch_s * 5; i++)); do
		now=$("$hc_bin" get "$terminal" --json 2>/dev/null) || now='{"state": "finished"}'
		state=$(jq -r .state <<<"$now")
		if [[ $state == finished ]]; then
			code=$(jq -r '.exit_code // "?"' <<<"$now")
			undo "the new agent exited at once (exit $code)"
		fi
		if jq -e '.status != null' <<<"$now" >/dev/null; then
			echo "this tab stays open: the work goes on in $name"
			exit 0
		fi
		sleep 0.2
	done
	echo "$prog: $terminal has reported nothing for $watch_s s (stopped at a screen?): look at $name" >&2
	exit 0
fi

# A role tab: its orchestrator told, then this terminal's labels off, its tab out of the document, and its end.
if [[ $role == orchestrator || $role == resources ]]; then
	echo "the $role: nobody to tell"
else
	set +e
	KARAKURI_PROG="karakuri msg" "$libexec/msg.sh" orchestrator "${ticket:+$ticket: }handed off to $name ($terminal)"
	status=$?
	set -e
	case $status in
	0 | 3) ;;
	*) echo "$prog: could not tell the orchestrator; handing off anyway" >&2 ;;
	esac
fi

"$hc_bin" label "$me" karakuri.role= karakuri.ticket= karakuri.effort= karakuri.prompt= >/dev/null ||
	die "herdr-core cannot take karakuri's labels off $me; $terminal carries them too: end this terminal yourself"
echo "its labels moved to $terminal"

# The tabs showing this terminal: one that shows no other goes, another loses this terminal's block (and any split
# left empty), as `karakuri done` does it.
# shellcheck disable=SC2016 # jq's variables
drop='
	def terminals: [.. | .terminal? // empty | strings];
	def prune: if (.content? | type) == "object" and .content.terminal == $me then empty
		elif (.children? | type) == "array" then (.children |= map(prune)) | if .children == [] then empty else . end
		else . end;
	.spaces = (.spaces | map(if (.tabs? | type) == "array" then .tabs |= map(
		if (terminals | index($me)) == null then .
		elif all(terminals[]; . == $me) then empty
		else .root |= prune end) else . end))'
# shellcheck disable=SC2310 # write_doc says why it failed
why=$(write_doc "$drop") || die "cannot take this terminal out of the herdr-app document: $why; end it yourself"
echo "its tab is out of the herdr-app document"

# Its keep goes first, or the core would put a shell in the agent's place.
"$hc_bin" keep "$me" --off >/dev/null ||
	die "herdr-core cannot turn off the keep of $me; its tab is out of the document, its terminal still runs"

# The helper that ends this terminal, as `karakuri done` starts it: a terminal of the core's, so ending this one cannot
# end it. It waits a second, for this script to finish, then ends this terminal and removes it once it has finished.
# shellcheck disable=SC2016 # expanded by the helper's shell
end='sleep 1
"$0" kill "$1" >/dev/null 2>&1
i=0
while [ "$i" -lt 50 ]; do
	"$0" rm "$1" >/dev/null 2>&1 && exit 0
	i=$((i + 1))
	sleep 0.2
done
exit 1'
if "$hc_bin" run --bg --no-parent --rm --json -- sh -c "$end" "$hc_bin" "$me" >/dev/null; then
	echo "ending $me: its session ends now"
else
	echo "$prog: herdr-core could not start the helper that removes $me; ending it here" >&2
	"$hc_bin" kill "$me" >/dev/null || die "herdr-core cannot end $me"
fi
