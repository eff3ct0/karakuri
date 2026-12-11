#!/usr/bin/env bash
# Moves the declared herdr-core's pin (manifest.json beside this script) to herdr's latest release, only forward.
#
#   nix/herdr-core/update.sh
#
# It reads core/latest.json for the newest version. A version older than the pin is ignored, and the pin's own version
# changes nothing. A newer one has its release's manifest (core/<version>/manifest.json) written over the pin verbatim,
# and the commit message for the bump printed on stdout: `herdr-core <version>`, or `herdr-core <version> (protocol
# generation <n>)` when the protocol generation changes, with the release's notes as the body. Nothing on stdout means
# nothing changed. The nightly workflow (.github/workflows/update-herdr-core.yml) runs it, and so does a person bumping
# by hand.
#
# HERDR_CORE_RELEASES (default https://releases.herdr.dev/core) and HERDR_CORE_MANIFEST (default the manifest.json
# beside this script) are for the tests. Needs curl, jq and sort -V.
set -euo pipefail

releases=${HERDR_CORE_RELEASES:-https://releases.herdr.dev/core}
self=$(readlink -f "${BASH_SOURCE[0]}")
pin=${HERDR_CORE_MANIFEST:-${self%/*}/manifest.json}

die() {
	echo "update.sh: $*" >&2
	exit 1
}

tmp=$(mktemp -d)
cleanup() {
	case "${tmp:?}" in
	/tmp/* | "${TMPDIR:-/tmp}"/*) rm -rf -- "${tmp:?}" ;;
	*) echo "update.sh: not removing $tmp: not a scratch folder" >&2 ;;
	esac
}
trap cleanup EXIT

# A release version: dot-separated numbers, so that it orders with sort -V and is safe in a URL.
version_of() {
	local v
	v=$(jq -er '.version | strings' "$1") || die "$2 has no version"
	[[ $v =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "$2 has an unexpected version: $v"
	echo "$v"
}

current=$(version_of "$pin" "the pin ($pin)")
curl -fsSL --retry 3 -o "$tmp/latest.json" "$releases/latest.json" || die "cannot download $releases/latest.json"
latest=$(version_of "$tmp/latest.json" "$releases/latest.json")

if [[ $latest == "$current" ]]; then
	echo "update.sh: the pin is the latest release, $current" >&2
	exit 0
fi
sorted=$(printf '%s\n' "$latest" "$current" | sort -V)
if [[ ${sorted##*$'\n'} == "$current" ]]; then
	echo "update.sh: the latest release, $latest, is older than the pin, $current: left as it is" >&2
	exit 0
fi

url="$releases/$latest/manifest.json"
curl -fsSL --retry 3 -o "$tmp/manifest.json" "$url" || die "cannot download $url"
released=$(version_of "$tmp/manifest.json" "$url")
[[ $released == "$latest" ]] || die "$url is not the manifest of $latest"
for target in linux-x86_64 linux-aarch64; do
	jq -e --arg t "$target" '.targets[$t] | (.url | strings) and (.sha256 | strings | test("^[0-9a-f]{64}$"))' \
		"$tmp/manifest.json" >/dev/null || die "$url has no $target archive with a SHA-256"
done

before=$(jq -r '.generation // empty' "$pin")
after=$(jq -r '.generation // empty' "$tmp/manifest.json")
notes=$(jq -r '.notes // empty' "$tmp/manifest.json")

cp -- "$tmp/manifest.json" "$pin"
echo "update.sh: herdr-core $current -> $latest" >&2

subject="herdr-core $latest"
if [[ $after != "$before" ]]; then
	subject+=" (protocol generation $after)"
fi
echo "$subject"
if [[ -n $notes ]]; then
	printf '\n%s\n' "$notes"
fi
