#!/usr/bin/env bash
# karakuri msg: one message from this herdr terminal to another agent, pasted into its terminal through herdr-core's
# `send` with the prefix [from <space>/<tab> <role>], so that the addressee knows who wrote it. herdr-core wraps it in
# its own <hc from="<terminal>"> tag, which says where an answer goes.
#
# The addressee is found by its labels: `karakuri.role` (orchestrator, resources or a working role), `karakuri.effort`
# and herdr's own `herdr.space`. It is live while its terminal is live and the agent in it reports a status to
# herdr-core: once the agent exits, the terminal is a bare shell with no status, which would run the text as a command.
# With no live addressee it says so and sends nothing.
set -euo pipefail

# The name this was called by, for its messages.
prog=${KARAKURI_PROG:-karakuri msg}
unset KARAKURI_PROG

usage() {
	echo "Usage: $prog <orchestrator|resources|<terminal>> <text>..."
	cat <<'EOF'

Sends <text> from this herdr terminal to another agent's, prefixed with
[from <space>/<tab> <role>]: this terminal's space and tab, and its karakuri.role.

  orchestrator   the orchestrator of this terminal's effort (its karakuri.effort label),
                 else of its herdr space
  resources      the machine's resources agent
  <terminal>     a herdr-core terminal address, such as t7: the one in the
                 <hc from="t7"> tag of a message, to answer it

The addressee must be a live agent: a live terminal whose agent reports a status to
herdr-core, not the bare shell left once it exits. With none it fails with exit code 3
and sends nothing; any other failure is exit code 1.
It runs only inside a herdr terminal ($HC_TERMINAL_ID).
EOF
}

die() {
	echo "$prog: $*" >&2
	exit 1
}
# No live addressee: exit 3, so that a caller (`karakuri done`) tells it from a failure.
none() {
	echo "$prog: $*" >&2
	exit 3
}

case ${1:-} in
-h | --help)
	usage
	exit 0
	;;
-*)
	echo "$prog: unknown option $1 (see --help)" >&2
	exit 2
	;;
esac
(($# >= 2)) || {
	usage >&2
	exit 2
}
to=$1
shift
text=$*
[[ -n ${text//[[:space:]]/} ]] || die "the message is empty"
[[ -n ${HC_TERMINAL_ID:-} ]] || die "not in a herdr terminal (no \$HC_TERMINAL_ID): nothing sent"

# The core the Herdr app runs here, found the way `karakuri fanout` finds it.
hc_bin=$(command -v herdr-core || true)
[[ -n $hc_bin ]] || hc_bin=$HOME/.local/bin/herdr-core
[[ -x $hc_bin ]] || die "herdr-core not found on PATH nor at $hc_bin"

# This terminal: its labels, for the prefix and to find its orchestrator.
self=$("$hc_bin" get "$HC_TERMINAL_ID" --json 2>/dev/null) || die "herdr-core does not know this terminal ($HC_TERMINAL_ID)"
label() { jq -r --arg k "$1" '.labels[$k] // empty' <<<"$self"; }
my_space=$(label herdr.space)
my_tab=$(label herdr.tab)
my_role=$(label karakuri.role)
my_effort=$(label karakuri.effort)

# [from <space>/<tab> <role>], with the names the app shows (herdr-core's herdr-app document), else the ids; a
# terminal in no tab is its address.
if [[ -n $my_space && -n $my_tab ]]; then
	doc=$(jq -nc '{jsonrpc: "2.0", id: 1, method: "doc.get", params: {name: "herdr-app"}}' |
		"$hc_bin" connect 2>/dev/null | jq -c 'select(.id == 1) | .result.value // {}' 2>/dev/null) || doc=""
	[[ -n $doc ]] || doc='{}'
	from=$(jq -r --arg s "$my_space" --arg t "$my_tab" '
	  [(.spaces // [])[] | select(.id == $s)][0] as $sp
	  | "\($sp.name // "" | if . == "" then $s else . end)/\(
	      [($sp.tabs // [])[] | select(.id == $t) | .name][0] // "" | if . == "" then $t else . end)"' <<<"$doc")
else
	from=$HC_TERMINAL_ID
fi
prefix="[from $from${my_role:+ $my_role}]"

# The live agents carrying every label given, apart from this terminal.
live() {
	local args=() l
	for l in "$@"; do args+=(--label "$l"); done
	"$hc_bin" ls --json "${args[@]}" |
		jq -r --arg me "$HC_TERMINAL_ID" '.terminals[]? | select(.state == "live" and .status != null and .address != $me) | .address'
}

# shellcheck disable=SC2310 # live fails as its listing does, and each call says so
case $to in
orchestrator)
	if [[ -n $my_effort ]]; then
		found=$(live karakuri.role=orchestrator "karakuri.effort=$my_effort") || die "cannot list herdr-core's terminals"
		where="for the effort $my_effort"
	elif [[ -n $my_space ]]; then
		found=$(live karakuri.role=orchestrator "herdr.space=$my_space") || die "cannot list herdr-core's terminals"
		where="in the space ${from%%/*}"
	else
		none "this terminal has neither a karakuri.effort nor a herdr.space label: no orchestrator to find; nothing sent"
	fi
	[[ -n $found ]] || none "no live orchestrator $where; nothing sent"
	;;
resources)
	found=$(live karakuri.role=resources) || die "cannot list herdr-core's terminals"
	[[ -n $found ]] || none "no live resources agent; nothing sent"
	;;
*)
	[[ $to != "$HC_TERMINAL_ID" ]] || die "$to is this terminal; nothing sent"
	alive=$("$hc_bin" get "$to" --json 2>/dev/null | jq -r '.state == "live" and .status != null') || true
	[[ $alive == true ]] || none "no live agent at $to; nothing sent"
	found=$to
	;;
esac

target=$(head -n 1 <<<"$found")
others=$(tail -n +2 <<<"$found" | tr '\n' ' ')
[[ -z $others ]] || echo "$prog: more than one live $to (${others% }); sending to $target, the first" >&2
"$hc_bin" send "$target" "$prefix $text" >/dev/null || die "herdr-core could not send to $target"
echo "sent to $target"
