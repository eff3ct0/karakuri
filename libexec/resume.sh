#!/usr/bin/env bash
# karakuri resume: brings back the Claude sessions of a person's own tabs and the agents of karakuri's role tabs that a
# restart of herdr-core (a reboot) or a lost process left as bare shells, in every effort, and spreads nothing. The
# resume step is `karakuri fanout`'s own (fanout.sh, --resume), under the same lock and the same cap, since every
# fanout run resumes first; this offers the own tabs' idle sessions first (fanout.sh --own-offers), then waits for
# GitHub, as at boot the network may come up late.
set -euo pipefail

prog=${KARAKURI_PROG:-karakuri resume}
unset KARAKURI_PROG

usage() {
	echo "Usage: $prog [options]"
	cat <<'EOF2'

First offers, on its zsh prompt, the resume command of each own tab (a tab you opened) whose Claude
session, labelled by `karakuri session-label`, was lost while idle; then waits for GitHub; then
resumes the own tabs' Claude sessions that were lost during a turn, at most once per boot (one
that cannot come back is labelled karakuri.claude.stuck=<cause>, its command offered); then
brings back the agents of the role tabs karakuri fanout started that show a bare shell where their
agent was (a reboot, or a killed agent), in every effort: each comes back in its own tab, on its
own Claude session (the label karakuri.claude.session), told what happened. Only tabs whose ticket
is open and assigned to you come back; hitl tabs without limit, researcher and implementer while
fewer than --max-working agents are working. A tab that cannot come back gets the label
karakuri.stuck=<cause> and one comment on its ticket (a later run posts one that fails), and its
ticket stays claimed. A bare shell whose ticket
is closed or no longer yours is ended. `karakuri fanout` does the same for its own effort first.

Options:
  --wait <seconds>   how long to wait for GitHub to answer (gh api rate_limit), after the offers;
                     default 900
  --max-working <n>  researcher and implementer come back only while fewer than n agents are
                     working on this machine, counting those resumed; default 6
  --dry-run          print what it would do: resumes, comments, labels and ends nothing
  -h, --help         this help

Environment:
  KARAKURI_USER_NAME  the person a resumed hitl tab tells where it was, and a resumed own tab
                      waits for (default: the name the package was built with)
EOF2
}

die() {
	echo "$prog: $*" >&2
	exit 1
}

wait_s=900
args=()
while (($#)); do
	case $1 in
	--wait | --max-working)
		(($# >= 2)) || die "$1 needs a value"
		if [[ $1 == --wait ]]; then
			[[ $2 =~ ^[0-9]+$ ]] || die "--wait takes a number of seconds"
			wait_s=$2
		else
			args+=("$1" "$2")
		fi
		shift 2
		;;
	--dry-run)
		args+=("$1")
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	*) die "unknown argument $1 (see --help)" ;;
	esac
done

# The offers first: an own tab whose Claude was lost while idle gets its resume command on its prompt, which needs no
# network, so that a person finds it there even when GitHub never answers. The resumes come after the wait, since they
# need Claude's API and GitHub's answer stands for the network; that run offers again what this one could not.
offers="the own tabs' offers above"
if ! KARAKURI_PROG=$prog "${BASH_SOURCE[0]%/*}/fanout.sh" --own-offers "${args[@]}"; then
	echo "$prog: not every offer went through; the run after the wait for GitHub tries again" >&2
	offers+=", though not every one went through"
fi

# GitHub next: whether each role tab's ticket is open and still assigned decides whether it comes back. At boot the
# network may come up late, or not at all, so this retries for a while, then fails with the reason.
deadline=$((SECONDS + wait_s))
waited=false
until gh api rate_limit >/dev/null 2>&1; do
	# What was done is the offers alone: the resumes, own tabs' and role tabs', wait for a run GitHub answers.
	((SECONDS < deadline)) ||
		die "GitHub did not answer (gh api rate_limit) for $wait_s s; nothing resumed, only $offers"

	$waited || echo "$prog: GitHub does not answer yet; trying again for up to $wait_s s" >&2
	waited=true
	left=$((deadline - SECONDS))
	sleep $((left < 10 ? left : 10))
done

KARAKURI_PROG=$prog exec "${BASH_SOURCE[0]%/*}/fanout.sh" --resume "${args[@]}"
