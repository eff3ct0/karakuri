#!/usr/bin/env bash
# karakuri slot (agent-slot): shared semaphore for the heavy jobs of the coding agents on this machine.
# A slot is an flock on one of N lock files; the kernel frees it when the holder
# (and every child that inherited the fd) exits, so a crashed job never leaks a slot.
#
#   karakuri slot run [-l <label>] -- <cmd> [args...]   wait for a free slot, run cmd holding it, return its exit code
#   karakuri slot status                                 show capacity and who holds each slot
#
# Capacity lives in ~/.local/state/agent-slots/capacity (one integer, default 4), set by whoever watches the machine's
# resources. Reentrant: a run inside a job that already holds a slot runs directly (no deadlock).
set -euo pipefail
# The name this was called by, for its messages: `karakuri slot`, or the alias agent-slot. Not passed on to the jobs.
prog=${KARAKURI_PROG:-karakuri slot}
unset KARAKURI_PROG
dir="${AGENT_SLOT_DIR:-$HOME/.local/state/agent-slots}"
locks="$dir/locks"
mkdir -p "$locks"
cap=$(cat "$dir/capacity" 2>/dev/null || echo 4)
[[ "$cap" =~ ^[0-9]+$ ]] && [ "$cap" -ge 1 ] || cap=4

usage() {
	cat >&2 <<USAGE
$prog: shared semaphore for the heavy jobs of the coding agents on this machine.

  $prog run [-l <label>] -- <cmd> [args...]   wait for a free slot, run cmd holding it, return its exit code
  $prog status                                 show capacity and who holds each slot

Capacity lives in ~/.local/state/agent-slots/capacity (one integer, default 4); AGENT_SLOT_DIR moves the folder.
Reentrant: an \`$prog run\` inside a job that already holds a slot runs directly (no deadlock).
USAGE
	exit 2
}

status() {
	echo "capacity: $cap"
	local i f info
	for ((i = 1; i <= cap; i++)); do
		f="$locks/$i.lock"
		touch "$f"
		if flock -n "$f" true 2>/dev/null; then
			echo "slot $i: free"
		else
			info=$(cat "$locks/$i.info" 2>/dev/null || echo '?')
			echo "slot $i: busy  $info"
		fi
	done
}

run() {
	local label=""
	while [ $# -gt 0 ]; do
		case "$1" in
		-l)
			[ $# -ge 2 ] || usage
			label="$2"
			shift 2
			;;
		--)
			shift
			break
			;;
		*) break ;;
		esac
	done
	[ $# -gt 0 ] || usage
	if [ -n "${AGENT_SLOT_HELD:-}" ]; then exec "$@"; fi
	[ -n "$label" ] || label="$(basename "$PWD"): $*"
	local waited=0 i f fd rc since
	while :; do
		cap=$(cat "$dir/capacity" 2>/dev/null || echo "$cap")
		[[ "$cap" =~ ^[0-9]+$ ]] && [ "$cap" -ge 1 ] || cap=4
		for ((i = 1; i <= cap; i++)); do
			f="$locks/$i.lock"
			touch "$f"
			exec {fd}>>"$f"
			if flock -n "$fd"; then
				since=$(date +%H:%M:%S)
				printf '%s pid=%s since=%s cwd=%s\n' "${label:0:120}" "$$" "$since" "$PWD" >"$locks/$i.info"
				export AGENT_SLOT_HELD="$i"
				# Keep parallel builds inside one slot's share of the cores, unless the caller set it.
				export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-8}"
				if [ "$waited" -gt 0 ]; then echo "$prog: got slot $i after ${waited}s" >&2; fi
				set +e
				"$@"
				rc=$?
				set -e
				: >"$locks/$i.info"
				exec {fd}>&-
				return "$rc"
			fi
			exec {fd}>&-
		done
		if [ $((waited % 60)) -eq 0 ]; then
			echo "$prog: all $cap slots busy, waiting (${waited}s)..." >&2
		fi
		sleep "${AGENT_SLOT_POLL:-5}"
		waited=$((waited + ${AGENT_SLOT_POLL:-5}))
	done
}

case "${1:-}" in
run)
	shift
	run "$@"
	;;
status) status ;;
*) usage ;;
esac
