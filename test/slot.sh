#!/usr/bin/env bash
# Script test of `karakuri slot` (libexec/slot.sh), with its folder (AGENT_SLOT_DIR) in a scratch folder: never the
# user's slots.
#   slot.sh <command>...   the command that runs it: `karakuri slot`, or the alias agent-slot
# shellcheck disable=SC2016 # the sh -c scripts expand their own arguments
# shellcheck disable=SC2312 # each check compares the output of what it runs: a command that fails fails the check
set -euo pipefail
slot=("$@")

T=$(mktemp -d)
cleanup() {
	wait 2>/dev/null || true
	case "${T:?}" in
	/tmp/* | "${TMPDIR:-/tmp}"/*) rm -rf "${T:?}" ;;
	*) echo "not removing $T: not a scratch folder" >&2 ;;
	esac
}
trap cleanup EXIT
export AGENT_SLOT_DIR="$T/slots" AGENT_SLOT_POLL=1 HOME="$T/home"
unset AGENT_SLOT_HELD CARGO_BUILD_JOBS
mkdir -p "$AGENT_SLOT_DIR" "$HOME"
echo 2 >"$AGENT_SLOT_DIR/capacity"

fails=0
check() {
	local what=$1
	shift
	if "$@"; then echo "ok: $what"; else
		echo "FAIL: $what"
		fails=$((fails + 1))
	fi
}
# Waits until a file exists (a job that started inside its slot), at most 10 s.
await() {
	local _
	for _ in $(seq 100); do
		[[ -e $1 ]] && return 0
		sleep 0.1
	done
	return 1
}

echo "=== status, all free"
out=$("${slot[@]}" status)
echo "$out"
check "capacity from the file" grep -qx 'capacity: 2' <<<"$out"
check "both free" test "$(grep -c ': free$' <<<"$out")" = 2

echo "=== two holders fill the slots"
"${slot[@]}" run -l A -- sh -c 'touch "$0"; while [ ! -e "$1" ]; do sleep 0.1; done' "$T/a.started" "$T/a.release" &
a=$!
"${slot[@]}" run -l B -- sh -c 'touch "$0"; while [ ! -e "$1" ]; do sleep 0.1; done' "$T/b.started" "$T/b.release" &
b=$!
check "A runs" await "$T/a.started"
check "B runs" await "$T/b.started"
out=$("${slot[@]}" status)
echo "$out"
check "both busy, with their labels" test "$(grep -cE ': busy  (A|B) pid=' <<<"$out")" = 2

echo "=== a third waits until one is released"
"${slot[@]}" run -l C -- touch "$T/c.ran" 2>"$T/c.err" &
c=$!
sleep 2
check "C has not run while both are held" test ! -e "$T/c.ran"
check "C says it waits" grep -q 'all 2 slots busy, waiting' "$T/c.err"
touch "$T/a.release"
wait "$a"
check "C runs once A is done" await "$T/c.ran"
wait "$c"
check "C says it got a slot" grep -q 'got slot' "$T/c.err"
touch "$T/b.release"
wait "$b"

echo "=== exit code, environment, reentrancy"
set +e
"${slot[@]}" run -- sh -c 'exit 7'
rc=$?
set -e
check "the command's exit code comes back" test "$rc" = 7
check "CARGO_BUILD_JOBS is 8 when unset" test "$("${slot[@]}" run -- sh -c 'echo "$CARGO_BUILD_JOBS"')" = 8
check "CARGO_BUILD_JOBS is kept when set" test "$(CARGO_BUILD_JOBS=3 "${slot[@]}" run -- sh -c 'echo "$CARGO_BUILD_JOBS"')" = 3
echo 1 >"$AGENT_SLOT_DIR/capacity"
check "a nested run inside the only slot runs directly" \
	test "$(timeout 10 "${slot[@]}" run -- "${slot[@]}" run -- echo nested)" = nested
out=$("${slot[@]}" status)
check "every slot free afterwards" test "$(grep -c ': free$' <<<"$out")" = 1

echo "=== a killed holder frees its slot"
"${slot[@]}" run -l K -- sh -c 'echo "$$" >"$0"; exec sleep 600' "$T/k.pid" &
k=$!
await "$T/k.pid"
check "the slot is busy while K runs" grep -q ': busy  K pid=' <<<"$("${slot[@]}" status)"
kill -9 "$k" "$(cat "$T/k.pid")"
wait "$k" 2>/dev/null || true
freed=false
for _ in $(seq 50); do
	if "${slot[@]}" status | grep -q ': free$'; then
		freed=true
		break
	fi
	sleep 0.1
done
check "the slot is free again" "$freed"

echo "=== misuse"
for args in "" "bogus" "run" "run --" "run -l"; do
	# shellcheck disable=SC2086 # split on purpose
	if "${slot[@]}" $args >/dev/null 2>&1; then
		echo "FAIL: accepted: $args"
		fails=$((fails + 1))
	else echo "ok: refused: $args"; fi
done

echo "=== $fails failure(s)"
((fails == 0))
