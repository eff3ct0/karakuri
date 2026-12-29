#!/usr/bin/env bash
# karakuri: the command of the agent layer on top of herdr. Each subcommand is a script of libexec/; the Nix package
# points KARAKURI_LIBEXEC at its built copies, and a checkout runs the ones beside this file.
#
# The aliases herdr-fanout and agent-slot are `karakuri fanout` and `karakuri slot` with KARAKURI_PROG set to their
# own name, which the subcommand prints in its messages, so that they print what they printed before karakuri.
set -euo pipefail

self=$(readlink -f "${BASH_SOURCE[0]}")
libexec=${KARAKURI_LIBEXEC:-${self%/*}/libexec}
unset KARAKURI_LIBEXEC

usage() {
	cat <<'EOF'
Usage: karakuri <command> [arguments]

Commands:
  done           an agent's last step: tells its orchestrator, then ends its terminal and tab
  fanout         spreads an effort's prepared work: one herdr tab per ticket, each running its role
  handoff        hands an agent's work to a fresh Claude session in a new tab, from a summary it wrote
  msg            a message to this effort's orchestrator, the resources agent or another agent's terminal
  resume         brings back the agents of role tabs left as bare shells by a reboot or a killed agent,
                 and the Claude sessions of your own tabs: resumed if lost at work, offered if idle
  session-label  the Claude Code hook that labels a herdr terminal with the Claude session it runs
  slot           the shared semaphore agents take before a heavy job
  trust-clone    start an agent past its trust dialog, on a pinned session

`karakuri <command> --help` explains each one. herdr-fanout and agent-slot are aliases of
`karakuri fanout` and `karakuri slot`.
EOF
}

case ${1:-} in
done | fanout | handoff | msg | resume | session-label | slot | trust-clone)
	command=$1
	shift
	export KARAKURI_PROG=${KARAKURI_PROG:-karakuri $command}
	# done runs msg and fanout from the same folder, handoff runs msg from it, and each unsets it itself.
	[[ $command != "done" && $command != handoff ]] || export KARAKURI_LIBEXEC=$libexec
	exec "$libexec/$command.sh" "$@"
	;;
-h | --help)
	usage
	;;
"")
	usage >&2
	exit 2
	;;
*)
	echo "karakuri: unknown command $1 (see --help)" >&2
	exit 2
	;;
esac
