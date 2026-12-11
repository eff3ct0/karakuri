#!/usr/bin/env bats
# shellcheck disable=SC2154 # root comes from helpers.bash
# nix/herdr-core/update.sh, the bump of the declared core, against a fake release server (file:// URLs) in a scratch
# folder and a copy of the pin: it moves only forward, writes the release's manifest verbatim, and prints the commit.

bats_require_minimum_version 1.5.0

setup() {
	load helpers
	update=$root/nix/herdr-core/update.sh
	releases=$BATS_TEST_TMPDIR/releases
	pin=$BATS_TEST_TMPDIR/manifest.json
	mkdir -p "$releases"
	export HERDR_CORE_RELEASES=file://$releases HERDR_CORE_MANIFEST=$pin
	# The pin: 0.1.9, protocol generation 1.
	manifest 0.1.9 1 'Old notes.' >"$pin"
	cp "$pin" "$BATS_TEST_TMPDIR/pin.before"
}

# A release manifest, shaped like upstream's: manifest <version> <generation> [<notes>]
manifest() {
	local sha=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
	jq -n --arg v "$1" --argjson g "$2" --arg n "${3-}" --arg sha "$sha" --arg base "https://example.invalid/core/$1" '
		{version: $v, generation: $g}
		+ (if $n == "" then {} else {notes: $n} end)
		+ {targets: {
			"linux-aarch64": {url: "\($base)/herdr-core-linux-aarch64.tar.gz", sha256: $sha},
			"linux-x86_64": {url: "\($base)/herdr-core-linux-x86_64.tar.gz", sha256: $sha}
		}}'
}

# Publishes a release: its manifest, and latest.json naming it (reformatted, so the pin shows which one was written).
publish() {
	mkdir -p "$releases/$1"
	manifest "$@" >"$releases/$1/manifest.json"
	jq -c . "$releases/$1/manifest.json" >"$releases/latest.json"
}

unchanged() {
	cmp "$pin" "$BATS_TEST_TMPDIR/pin.before"
}

@test "the pin is the latest release: nothing changes" {
	cp "$pin" "$releases/latest.json"
	run --separate-stderr "$update"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
	[ "$stderr" = "update.sh: the pin is the latest release, 0.1.9" ]
	unchanged
}

@test "a newer release: its manifest, verbatim, and the commit message with its notes" {
	publish 0.1.10 1 $'**Bold.** First line.\nSecond line. (#1)'
	run --separate-stderr "$update"
	[ "$status" -eq 0 ]
	cmp "$pin" "$releases/0.1.10/manifest.json"
	[ "$output" = $'herdr-core 0.1.10\n\n**Bold.** First line.\nSecond line. (#1)' ]
	[ "$stderr" = "update.sh: herdr-core 0.1.9 -> 0.1.10" ]
}

@test "a new protocol generation is named in the subject" {
	publish 0.2.0 2 'New protocol.'
	run --separate-stderr "$update"
	[ "$status" -eq 0 ]
	cmp "$pin" "$releases/0.2.0/manifest.json"
	[ "$output" = $'herdr-core 0.2.0 (protocol generation 2)\n\nNew protocol.' ]
}

@test "a release without notes: the subject alone" {
	publish 0.1.11 1
	run --separate-stderr "$update"
	[ "$status" -eq 0 ]
	[ "$output" = "herdr-core 0.1.11" ]
}

@test "an older release is ignored" {
	publish 0.1.8 1 'Older.'
	run --separate-stderr "$update"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
	[ "$stderr" = "update.sh: the latest release, 0.1.8, is older than the pin, 0.1.9: left as it is" ]
	unchanged
}

@test "a release manifest of another version leaves the pin as it is" {
	publish 0.1.10 1
	manifest 0.1.12 1 >"$releases/0.1.10/manifest.json"
	run --separate-stderr "$update"
	[ "$status" -eq 1 ]
	[ -z "$output" ]
	[ "$stderr" = "update.sh: file://$releases/0.1.10/manifest.json is not the manifest of 0.1.10" ]
	unchanged
}

@test "a release manifest without a Linux archive leaves the pin as it is" {
	publish 0.1.10 1
	jq 'del(.targets."linux-aarch64")' "$releases/latest.json" >"$releases/0.1.10/manifest.json"
	run --separate-stderr "$update"
	[ "$status" -eq 1 ]
	[ "$stderr" = "update.sh: file://$releases/0.1.10/manifest.json has no linux-aarch64 archive with a SHA-256" ]
	unchanged
}

@test "a missing release manifest leaves the pin as it is" {
	publish 0.1.10 1
	rm "$releases/0.1.10/manifest.json"
	run --separate-stderr "$update"
	[ "$status" -eq 1 ]
	[ "${stderr_lines[-1]}" = "update.sh: cannot download file://$releases/0.1.10/manifest.json" ]
	unchanged
}

@test "an unreadable latest.json or version stops before anything is written" {
	run --separate-stderr "$update"
	[ "$status" -eq 1 ]
	[ "${stderr_lines[-1]}" = "update.sh: cannot download file://$releases/latest.json" ]
	echo '{"version": "0.1.10; rm -rf /"}' >"$releases/latest.json"
	run --separate-stderr "$update"
	[ "$status" -eq 1 ]
	[ "$stderr" = "update.sh: file://$releases/latest.json has an unexpected version: 0.1.10; rm -rf /" ]
	echo '{}' >"$releases/latest.json"
	run --separate-stderr "$update"
	[ "$status" -eq 1 ]
	[ "$stderr" = "update.sh: file://$releases/latest.json has no version" ]
	unchanged
}
