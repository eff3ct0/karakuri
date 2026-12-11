#!/usr/bin/env bash
# karakuri done: an agent's last step once its work is done. It refuses while the working tree it runs in holds
# anything uncommitted or unpushed; then it tells the agent's orchestrator through `karakuri msg orchestrator` (with no
# live orchestrator it refills the effort itself, as `karakuri fanout` with no arguments does); then it takes the
# agent's tab out of herdr-core's `herdr-app` document and ends its terminal, which ends the agent's session.
#
# A terminal cannot remove itself once it has ended, so the end is a short helper terminal of the core's own, with no
# parent: it ends this terminal (its keep turned off first, so no shell replaces the agent), removes it once it has
# finished, and is removed as it exits. The resources agent never ends on its own; the orchestrator of an effort tells
# nobody and refills nothing.
set -euo pipefail

# The name this was called by, for its messages, and the folder of the other subcommands' scripts, which `karakuri`
# passes on: `karakuri msg` and `karakuri fanout` run from there. Neither goes on to what those start.
prog=${KARAKURI_PROG:-karakuri done}
self=$(readlink -f "${BASH_SOURCE[0]}")
libexec=${KARAKURI_LIBEXEC:-${self%/*}}
unset KARAKURI_PROG KARAKURI_LIBEXEC

usage() {
	echo "Usage: $prog [<report>...]"
	cat <<'EOF'

The last step of an agent whose work is done: it tells the agent's orchestrator, then ends
the agent's herdr terminal, which closes its tab and ends its session.

  <report>   a line for the orchestrator: it gets "<ticket>: done, <report>", the ticket
             being this terminal's karakuri.ticket

In order, stopping at the first that fails:
  1. refuses for the resources role, which never ends on its own;
  2. refuses while the git working tree it runs in has anything uncommitted, or commits on no
     remote (when it has an origin), as `grove wt rm` does: run it from your worktree;
  3. tells the orchestrator of this terminal's effort with `karakuri msg orchestrator`. With no
     live orchestrator, it refills the effort itself with `karakuri fanout` and no arguments.
     An orchestrator tells nobody and refills nothing;
  4. takes this terminal out of its tab in the herdr-app document (the tab goes when it shows
     no other terminal), and ends and removes the terminal.

Until step 4 nothing is ended: when a step fails, the terminal and its tab stay, and running it
again starts over. It runs only inside a herdr terminal ($HC_TERMINAL_ID).
EOF
}

die() {
	echo "$prog: $*" >&2
	exit 1
}

case ${1:-} in
-h | --help)
	usage
	exit 0
	;;
--) shift ;;
-*)
	echo "$prog: unknown option $1 (see --help)" >&2
	exit 2
	;;
esac
report=$*
report=${report//$'\n'/ }
[[ -n ${HC_TERMINAL_ID:-} ]] || die "not in a herdr terminal (no \$HC_TERMINAL_ID): nothing ended"
me=$HC_TERMINAL_ID

# The core the Herdr app runs here, found the way `karakuri fanout` finds it.
hc_bin=$(command -v herdr-core || true)
[[ -n $hc_bin ]] || hc_bin=$HOME/.local/bin/herdr-core
[[ -x $hc_bin ]] || die "herdr-core not found on PATH nor at $hc_bin"

# 1. This terminal and its role.
rec=$("$hc_bin" get "$me" --json 2>/dev/null) || die "herdr-core does not know this terminal ($me)"
label() { jq -r --arg k "$1" '.labels[$k] // empty' <<<"$rec"; }
role=$(label karakuri.role)
effort=$(label karakuri.effort)
ticket=$(label karakuri.ticket)
[[ $role != resources ]] ||
	die "the resources agent never ends on its own: there is one per machine, for as long as it runs; nothing ended"

# 2. The working tree: nothing uncommitted, and, with an origin, no commit on no remote. Where git cannot tell, it
# refuses, as grove does.
if top=$(git rev-parse --show-toplevel 2>/dev/null); then
	dirty=$(git status --porcelain 2>/dev/null) || die "git cannot read the state of $top; nothing ended"
	if [[ -n $dirty ]]; then
		{
			echo "$prog: $top has uncommitted changes: commit and push them, then run it again; nothing ended"
			git status --short
		} >&2
		exit 1
	fi
	if git config remote.origin.url >/dev/null 2>&1; then
		unpushed=$(git rev-list --count HEAD --not --remotes 2>/dev/null) ||
			die "git cannot tell whether $top has unpushed commits; nothing ended"
		if ((unpushed > 0)); then
			{
				echo "$prog: $top has $unpushed commit(s) on no remote: push them, then run it again; nothing ended"
				git log --oneline HEAD --not --remotes
			} >&2
			exit 1
		fi
	fi
fi

# 3. The orchestrator, told through `karakuri msg`, which exits 3 when there is no live orchestrator to tell: then the
# effort is refilled from here.
if [[ $role == orchestrator ]]; then
	echo "the orchestrator of its effort: nobody to tell, nothing to refill"
else
	text="${ticket:+$ticket: }done${report:+, $report}"
	set +e
	KARAKURI_PROG="karakuri msg" "$libexec/msg.sh" orchestrator "$text"
	status=$?
	set -e
	case $status in
	0) ;;
	3)
		if [[ -n $effort ]]; then
			echo "refilling $effort with karakuri fanout"
			KARAKURI_PROG="karakuri fanout" "$libexec/fanout.sh" ||
				die "the refill of $effort failed; this terminal stays: run it again"
		else
			echo "no effort to refill: this terminal has no karakuri.effort label"
		fi
		;;
	*) die "could not tell the orchestrator; this terminal stays: run it again" ;;
	esac
fi

# 4. The end: the tab first, then the terminal.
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

# The tabs showing this terminal: one that shows no other goes, another loses this terminal's block (and any split
# left empty). Written with the version read, again on `conflict`, since the app writes the document too.
# shellcheck disable=SC2016 # jq's variables
drop='
	def terminals: [.. | .terminal? // empty | strings];
	def prune: if (.content? | type) == "object" and .content.terminal == $me then empty
		elif (.children? | type) == "array" then (.children |= map(prune)) | if .children == [] then empty else . end
		else . end;
	(.value // {}) | .spaces = ((.spaces // []) | map(if (.tabs? | type) == "array" then .tabs |= map(
		if (terminals | index($me)) == null then .
		elif all(terminals[]; . == $me) then empty
		else .root |= prune end) else . end))'
written=false
for _ in 1 2 3 4 5 6 7 8 9 10; do
	# shellcheck disable=SC2310 # rpc says why it failed
	doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || die "cannot read the core's herdr-app document; nothing ended"
	value=$(jq -c --arg me "$me" "$drop" <<<"$doc")
	was=$(jq -c '(.value // {}) | .spaces = (.spaces // [])' <<<"$doc")
	if [[ $value == "$was" ]]; then
		written=true
		break
	fi
	set +e
	result=$(jq -c --argjson value "$value" '{name: "herdr-app", version: .version, value: $value}' <<<"$doc" |
		rpc doc.set 2>&1)
	status=$?
	set -e
	if ((status == 0)); then
		echo "its tab is out of the herdr-app document"
		written=true
		break
	fi
	[[ $result == conflict ]] || die "cannot write the herdr-app document: $result; nothing ended"
done
$written || die "the herdr-app document kept changing; nothing ended"

# Its keep goes first, or the core would put a shell in the agent's place.
"$hc_bin" keep "$me" --off >/dev/null ||
	die "herdr-core cannot turn off the keep of $me; its tab is out of the document, its terminal still runs"

# The helper: a terminal of the core's, so ending this one cannot end it. It waits a second, for this script to finish,
# then ends this terminal and removes it once it has finished.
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
	# Without the helper, this terminal ends here and stays in the core's list as finished (`hc ls --all`).
	echo "$prog: herdr-core could not start the helper that removes $me; ending it here" >&2
	"$hc_bin" kill "$me" >/dev/null || die "herdr-core cannot end $me"
fi
