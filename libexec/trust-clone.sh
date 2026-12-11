#!/usr/bin/env bash
# karakuri trust-clone: starts an agent past its trust dialog, and pins a new Claude session to its herdr-core
# terminal.
#
# It finds the clone of the current folder: the folder above `git rev-parse --git-common-dir`, so a grove worktree
# resolves to its main checkout, as Claude Code and Codex key their trust. When that clone is <root>/<owner>/<repo>
# (root: KARAKURI_GIT_ROOT, else ~/git), it trusts it for the agent its first argument names:
#   - claude: merges projects["<clone>"].hasTrustDialogAccepted = true into Claude's global file, under Claude's own
#     lock (the directory <file>.lock, stale after 10 s), keeping every other key and the file's mode;
#   - codex: inserts -c 'projects={"<clone>"={trust_level="trusted"}}' right after codex, writing nothing.
# For claude in a herdr-core terminal (HC_TERMINAL_ID) on a new session, it takes a new UUID, labels its terminal
# karakuri.claude.session=<uuid> and passes --session-id <uuid>, so the session can be resumed after a restart.
# Then it execs the command, so no shell stays behind. When anything here fails, it says so on stderr and starts the
# agent anyway: an agent stopped at the dialog is caught by whoever started it.
set -euo pipefail

# The name this was called by, for its messages. Not passed on to the agent.
prog=${KARAKURI_PROG:-karakuri trust-clone}
unset KARAKURI_PROG

usage() {
	echo "Usage: $prog <agent command...>"
	cat <<'EOF'

Starts an agent past its trust dialog. When the current folder is in a clone <root>/<owner>/<repo>,
or in one of its worktrees, it first trusts that clone for the agent the first argument names:

  claude   merges projects["<clone>"].hasTrustDialogAccepted = true into Claude's global file
           ($CLAUDE_CONFIG_DIR/.claude.json, else ~/.claude.json), under Claude's own lock.
           In a herdr-core terminal, a new session (no --resume, -r, --continue, -c, --session-id
           or --fork-session) also gets --session-id <uuid>, and the terminal the label
           karakuri.claude.session=<uuid>.
  codex    gets -c 'projects={"<clone>"={trust_level="trusted"}}' right after codex; nothing is written.

Any other command, or a folder outside the root or outside any repository, is trusted nothing.
The command then replaces this process. When a step fails, it says so and starts the agent anyway.

Environment:
  KARAKURI_GIT_ROOT   the root whose clones it trusts (default: ~/git)
EOF
}

warn() { echo "$prog: $*" >&2; }

case ${1:-} in
-h | --help)
	usage
	exit 0
	;;
"")
	usage >&2
	exit 2
	;;
esac

cmd=("$@")
agent=${1##*/}

# The clone of the current folder, as Claude spells its key (absolute, the real path, no trailing slash), when it is
# <root>/<owner>/<repo>; nothing otherwise.
clone_here() {
	local common clone root
	common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 0
	clone=$(realpath -e -- "$(dirname -- "$common")" 2>/dev/null) || return 0
	root=$(realpath -m -- "${KARAKURI_GIT_ROOT:-$HOME/git}")
	[[ $clone == "$root"/* && ${clone#"$root"/} =~ ^[^/]+/[^/]+$ ]] || return 0
	printf '%s\n' "$clone"
}

# Takes Claude's lock on its global file: the directory <file>.lock, made with mkdir. A lock untouched for more than
# 10 s is stale, as Claude counts it, and is taken over; a fresh one is waited for, up to 10 s.
take_lock() {
	local lock=$1 mtime now
	local deadline=$((SECONDS + 10))
	until mkdir -- "$lock" 2>/dev/null; do
		((SECONDS < deadline)) || return 1
		now=$(date +%s)
		if mtime=$(stat -c %Y -- "$lock" 2>/dev/null) && ((now - mtime > 10)); then
			rmdir -- "$lock" 2>/dev/null || sleep 0.1
		else
			sleep 0.1
		fi
	done
}

# The jq filters on Claude's global file, with the clone as $p.
# shellcheck disable=SC2016 # $p is jq's
trusted='.projects[$p].hasTrustDialogAccepted == true'
# shellcheck disable=SC2016 # $p is jq's
merge='.projects[$p] = ((.projects[$p] // {}) + {hasTrustDialogAccepted: true})'

# Merges projects["<clone>"].hasTrustDialogAccepted = true into Claude's global file, keeping every other key and the
# file's mode, and fails with the reason on stderr. A subshell, whose exit releases the lock and removes the temporary
# folder however it ends. It runs as a condition, where errexit is off, so every step checks its own result.
trust_claude() (
	clone=$1
	file=${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json
	if [[ -e $file ]] && ! file=$(realpath -e -- "$file"); then
		warn "cannot trust $clone for claude: cannot resolve $file"
		exit 1
	fi
	# Every launch after the first in a clone ends here, without the lock.
	if [[ -e $file ]] && jq -e --arg p "$clone" "$trusted" "$file" >/dev/null 2>&1; then
		exit 0
	fi
	if [[ ! -d ${file%/*} ]]; then
		warn "cannot trust $clone for claude: no folder ${file%/*}"
		exit 1
	fi
	lock=$file.lock
	held=false
	tmp=""
	# shellcheck disable=SC2329 # the EXIT trap runs it
	release() {
		if [[ -n $tmp ]]; then
			rm -f -- "${tmp:?}/new"
			rmdir -- "${tmp:?}"
		fi
		if $held; then rmdir -- "$lock" 2>/dev/null || true; fi
	}
	trap release EXIT
	# shellcheck disable=SC2310 # take_lock returns 1 when the lock stays held
	if ! take_lock "$lock"; then
		warn "cannot trust $clone for claude: $lock held for more than 10 s"
		exit 1
	fi
	held=true
	# Re-read under the lock: another writer may have changed the file since.
	if [[ -e $file ]] && jq -e --arg p "$clone" "$trusted" "$file" >/dev/null 2>&1; then
		exit 0
	fi
	if ! tmp=$(mktemp -d -- "$file.XXXXXX"); then
		tmp=""
		warn "cannot trust $clone for claude: no temporary folder next to $file"
		exit 1
	fi
	if [[ -e $file ]]; then
		if ! jq --arg p "$clone" "$merge" "$file" >"$tmp/new" || ! chmod --reference="$file" -- "$tmp/new"; then
			warn "cannot trust $clone for claude: cannot merge into $file"
			exit 1
		fi
	elif ! jq -n --arg p "$clone" "$merge" >"$tmp/new" || ! chmod 600 -- "$tmp/new"; then
		warn "cannot trust $clone for claude: cannot write $file"
		exit 1
	fi
	if ! jq -e --arg p "$clone" "$trusted" "$tmp/new" >/dev/null || ! mv -f -- "$tmp/new" "$file"; then
		warn "cannot trust $clone for claude: cannot replace $file"
		exit 1
	fi
)

# Labels this herdr-core terminal with a new session and prints its id; prints nothing when the label cannot be set.
pin_session() {
	local id core err
	if ! id=$(uuidgen -r); then
		warn "cannot make a session id; starting Claude without a pinned session"
		return 0
	fi
	# The declared core, which the package puts first on the PATH.
	core=$(command -v herdr-core || true)
	if [[ -z $core ]]; then
		warn "cannot label terminal $HC_TERMINAL_ID: herdr-core not found on PATH; starting Claude without a pinned session"
		return 0
	fi
	if ! err=$("$core" label "$HC_TERMINAL_ID" "karakuri.claude.session=$id" 2>&1 >/dev/null); then
		warn "cannot label terminal $HC_TERMINAL_ID${err:+ ($err)}; starting Claude without a pinned session"
		return 0
	fi
	printf '%s\n' "$id"
}

clone=$(clone_here)
case $agent in
claude)
	# shellcheck disable=SC2310 # trust_claude checks each step and fails with the reason
	if [[ -n $clone ]] && ! trust_claude "$clone"; then
		warn "$clone is not trusted: Claude may stop at its trust dialog"
	fi
	if [[ -n ${HC_TERMINAL_ID:-} ]]; then
		new=true
		for arg in "${cmd[@]:1}"; do
			case $arg in
			--resume | --resume=* | -r | --continue | -c | --session-id | --session-id=* | --fork-session) new=false ;;
			esac
		done
		if $new; then
			session=$(pin_session)
			[[ -z $session ]] || cmd=("${cmd[0]}" --session-id "$session" "${cmd[@]:1}")
		fi
	fi
	;;
codex)
	if [[ -n $clone ]]; then
		path=${clone//\\/\\\\}
		path=${path//\"/\\\"}
		cmd=("${cmd[0]}" -c "projects={\"$path\"={trust_level=\"trusted\"}}" "${cmd[@]:1}")
	fi
	;;
esac

exec "${cmd[@]}"
