# shellcheck shell=bash disable=SC2034,SC2154 # the arrays are for the tests that load this file; bats sets BATS_TEST_DIRNAME
# The commands under test: the package's when KARAKURI_BIN names its bin/ (nix flake check), else this checkout's
# karakuri.sh, with the aliases as the package makes them: KARAKURI_PROG set to their name.
root=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
if [[ -n ${KARAKURI_BIN:-} ]]; then
	karakuri=("$KARAKURI_BIN/karakuri")
	herdr_fanout=("$KARAKURI_BIN/herdr-fanout")
	agent_slot=("$KARAKURI_BIN/agent-slot")
else
	karakuri=("$root/karakuri.sh")
	herdr_fanout=(env KARAKURI_PROG=herdr-fanout "$root/karakuri.sh" fanout)
	agent_slot=(env KARAKURI_PROG=agent-slot "$root/karakuri.sh" slot)
fi
# A test run inside a slot of the machine's own semaphore must still take its scratch slots.
unset AGENT_SLOT_HELD
