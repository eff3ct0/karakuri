#!/usr/bin/env bash
# Script test of `karakuri trust-clone` (libexec/trust-clone.sh), in scratch folders: a root with a clone and its
# worktree, a fixture Claude global file in a scratch CLAUDE_CONFIG_DIR, fake claude and codex that print what they
# got, and a real herdr-core started in its own HC_SESSION, HOME and XDG paths for the cases in a terminal. Never
# touches a live core: the scratch core's socket is checked to be under the scratch folder before anything runs.
#   trust-clone.sh <herdr-core> <claude> <trust-clone command...>
#
# The locked claude in the build sandbox: it starts. Claude Code (nixpkgs-unstable's, the release the machines that
# follow karakuri's inputs run; 2.1.332 when this was written) starts in the Nix build sandbox with no network and no
# login, inside a scratch herdr-core terminal, and reaches its trust dialog or its prompt within seconds: the dialog
# comes before any network call. herdr-core reports the prompt as the status `idle`, and in 2.1.332 the dialog as
# `blocked` (kind `permission`, "trust this folder"); 2.1.323 reports nothing while the dialog is up, so the test
# then reads its title on the screen. So the last cases run that claude: in a clone outside the root, which it stops at
# the dialog (the check can fail), and through trust-clone in a worktree of a clone under the root, where it meets no
# dialog after the write and runs the session trust-clone labelled its terminal with. A Claude release that changes
# how trust or sessions are kept fails this test when karakuri's lock moves to it. Machines that pin another release
# still have their launcher's own backstop (an agent that never takes its first message).
# shellcheck disable=SC2312,SC2310 # each check compares the output of what it runs: a command that fails fails the check
set -euo pipefail
core=$1
claude=$2
shift 2
tc=("$@")

T=$(mktemp -d)
chmod 700 "$T"
mkdir -p "$T"/{run,config,state,data,home,cfg,bin,fake,out,git,elsewhere,plain}
chmod 700 "$T/run"
# The variables of every run: in scratch folders, with git's own configuration only.
V=(HOME="$T/home" PATH="$T/bin:$PATH" XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state"
	XDG_DATA_HOME="$T/data" HC_SESSION=trustclonetest CLAUDE_CONFIG_DIR="$T/cfg" KARAKURI_GIT_ROOT="$T/git"
	GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 TRUST_CLONE_OUT="$T/out")
# kcov, when it measures this test's coverage, follows the scripts bash runs through BASH_ENV, BASH_XTRACEFD and its
# KCOV_ variables.
for v in BASH_ENV BASH_XTRACEFD $(env | grep -o "^KCOV_[A-Za-z0-9_]*" || true); do
	[[ -z ${!v:-} ]] || V+=("$v=${!v}")
done
E=(env -i "${V[@]}" TERM=dumb SHELL="$(command -v bash)")
stop() {
	"${E[@]}" "$core" server stop --json >/dev/null 2>&1 || true
	jobs -p | xargs -r kill 2>/dev/null || true
	case "${T:?}" in
	/tmp/* | "${TMPDIR:-/tmp}"/*) rm -rf "${T:?}" ;;
	*) echo "not removing $T: not a scratch folder" >&2 ;;
	esac
}
trap stop EXIT

fails=0
check() {
	local what=$1
	shift
	if "$@"; then echo "ok: $what"; else
		echo "FAIL: $what"
		fails=$((fails + 1))
	fi
}

# trust-clone finds the scratch core on the PATH, as the package's does.
ln -s "$core" "$T/bin/herdr-core"
# The agents: each prints its folder and arguments, one per line, to stdout and to out/<its terminal or "direct">.
for agent in claude codex other; do
	cat >"$T/fake/$agent" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$PWD" "$@" | tee "$TRUST_CLONE_OUT/${HC_TERMINAL_ID:-direct}"
EOF
done
# Their shebangs name the bash that runs this test: /usr/bin/env is not in the Nix build sandbox.
sed -i "1s|.*|#!$(command -v bash)|" "$T"/fake/*
chmod +x "$T"/fake/*

# The root holds the clone acme/widgets, a folder in it, a repository nested in it, and a grove worktree of it.
g() { "${E[@]}" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t git "$@"; }
C=$T/git/acme/widgets
WT=$T/git/acme/widgets.wt/agent-x
mkdir -p "$C/sub"
g -C "$C" init -q
g -C "$C" commit -q --allow-empty -m init
g -C "$C" worktree add -q -b agent/x "$WT"
mkdir -p "$C/vendor/lib"
g -C "$C/vendor/lib" init -q
# Outside the root: a clone, and a folder that is no repository.
O=$T/elsewhere/acme/gadgets
mkdir -p "$O"
g -C "$O" init -q

# Claude's global file: account state, another project, and the clone's entry, untrusted, with keys of its own.
F=$T/cfg/.claude.json
fixture() {
	jq -n --arg c "$C" '{hasCompletedOnboarding: true, numStartups: 7, oauthAccount: {emailAddress: "a@example.com"},
		projects: {($c): {allowedTools: ["Bash"], hasTrustDialogAccepted: false, lastSessionId: "s0"},
			"/elsewhere": {hasTrustDialogAccepted: true}}}' >"$F"
	chmod 640 "$F"
}
trusted() { jq -e --arg c "$C" '.projects[$c].hasTrustDialogAccepted == true' "$F" >/dev/null; }

# tc <dir> [VAR=value...] -- <agent command...>: trust-clone run there, its stderr in $T/err.
tc() {
	local dir=$1 vars=()
	shift
	while [[ $1 != -- ]]; do
		vars+=("$1")
		shift
	done
	shift
	(cd "$dir" && "${E[@]}" "${vars[@]}" "${tc[@]}" "$@" 2>"$T/err")
}
lines() { printf '%s\n' "$@"; }
same_file() { cmp -s "$1" "$2"; }

echo "=== claude in the main checkout"
fixture
cp "$F" "$T/before"
out=$(tc "$C" -- "$T/fake/claude" --dangerously-skip-permissions --model opus)
check "the agent runs there with its arguments as they were" test "$out" = "$(lines "$C" --dangerously-skip-permissions --model opus)"
check "the clone's entry is trusted" trusted
check "every other key is kept" test "$(jq -S --arg c "$C" '.projects[$c].hasTrustDialogAccepted = true' "$T/before")" = "$(jq -S . "$F")"
check "the file's mode is kept" test "$(stat -c %a "$F")" = 640
check "the lock is released and no temporary file is left" test "$(ls -A "$T/cfg")" = .claude.json
check "nothing on stderr" test ! -s "$T/err"

echo "=== a clone already trusted, from a folder inside it"
inode=$(stat -c %i "$F")
cp "$F" "$T/before"
out=$(tc "$C/sub" -- "$T/fake/claude")
check "the agent runs" test "$out" = "$C/sub"
check "the file is not rewritten" test "$(stat -c %i "$F")" = "$inode"
check "nor changed" same_file "$F" "$T/before"

echo "=== a worktree resolves to its main checkout"
fixture
jq --arg c "$C" 'del(.projects[$c])' "$F" >"$T/f" && cat "$T/f" >"$F"
out=$(tc "$WT" -- "$T/fake/claude")
check "the agent runs in the worktree" test "$out" = "$WT"
check "the main checkout's entry is trusted" test "$(jq -c --arg c "$C" '.projects[$c]' "$F")" = '{"hasTrustDialogAccepted":true}'
check "no entry names the worktree" test "$(jq '[.projects | keys[] | select(contains(".wt"))] | length' "$F")" = 0

echo "=== folders it leaves alone, their command still run"
fixture
cp "$F" "$T/before"
for dir in "$O" "$T/plain" "$T/git/acme" "$C/vendor/lib"; do
	out=$(tc "$dir" -- "$T/fake/claude" -x)
	check "${dir#"$T"/}: the agent runs" test "$out" = "$(lines "$dir" -x)"
	check "${dir#"$T"/}: the file is untouched" same_file "$F" "$T/before"
done
check "nothing on stderr" test ! -s "$T/err"

echo "=== no global file yet"
rm "$F"
out=$(tc "$C" -- "$T/fake/claude")
check "the agent runs" test "$out" = "$C"
check "the file holds the clone's entry alone" test "$(jq -c . "$F")" = "$(jq -nc --arg c "$C" '{projects: {($c): {hasTrustDialogAccepted: true}}}')"
check "readable by its owner only" test "$(stat -c %a "$F")" = 600

echo "=== Claude's lock"
fixture
mkdir -p "$F.lock"
(
	sleep 2
	rmdir "$F.lock"
) &
start=$SECONDS
out=$(tc "$C" -- "$T/fake/claude")
check "a fresh lock is waited for" test $((SECONDS - start)) -ge 2
check "then the entry is written" trusted
check "and the agent runs" test "$out" = "$C"
check "and the lock is released" test ! -e "$F.lock"
wait

fixture
mkdir -p "$F.lock"
touch -d '1 minute ago' "$F.lock"
start=$SECONDS
out=$(tc "$C" -- "$T/fake/claude")
check "a stale lock is taken over at once" test $((SECONDS - start)) -lt 5
check "and the entry written" trusted
check "and the lock released" test ! -e "$F.lock"

fixture
cp "$F" "$T/before"
mkdir -p "$F.lock"
(for _ in $(seq 20); do
	touch "$F.lock"
	sleep 1
done) &
toucher=$!
start=$SECONDS
out=$(tc "$C" -- "$T/fake/claude")
took=$((SECONDS - start))
check "a lock kept fresh is waited for 10 s at most ($took s)" test "$took" -ge 9 -a "$took" -le 12
check "then it says so" grep -q "held for more than 10 s" "$T/err"
check "writes nothing" same_file "$F" "$T/before"
check "and still runs the agent" test "$out" = "$C"
kill "$toucher" && wait "$toucher" || true
rmdir "$F.lock" 2>/dev/null || true

echo "=== codex"
fixture
cp "$F" "$T/before"
out=$(tc "$WT" -- "$T/fake/codex" --no-daemon -m gpt)
check "the clone's trust table goes right after codex" test "$out" = "$(lines "$WT" -c "projects={\"$C\"={trust_level=\"trusted\"}}" --no-daemon -m gpt)"
out=$(tc "$WT" -- "$T/fake/codex" resume --last)
check "before a subcommand too" test "$out" = "$(lines "$WT" -c "projects={\"$C\"={trust_level=\"trusted\"}}" resume --last)"
out=$(tc "$O" -- "$T/fake/codex" --no-daemon)
check "outside the root its arguments stay as they were" test "$out" = "$(lines "$O" --no-daemon)"
check "Claude's file is untouched" same_file "$F" "$T/before"

echo "=== any other command"
out=$(tc "$C" -- "$T/fake/other" a 'b c')
check "runs unchanged" test "$out" = "$(lines "$C" a 'b c')"
check "Claude's file is untouched" same_file "$F" "$T/before"
out=$(tc "$C" KARAKURI_PROG=x -- env)
no_prog() { ! grep -q "^KARAKURI_PROG=" <<<"$out"; }
check "the agent gets no KARAKURI_PROG" no_prog

echo "=== the command line"
usage_fails() {
	local status=0
	tc "$C" -- || status=$?
	[[ $status == 2 ]] && grep -q "^Usage: karakuri trust-clone <agent command...>" "$T/err"
}
check "no command: the usage, exit 2" usage_fails
out=$(tc "$C" -- --help)
check "--help: the usage" grep -q "^Usage: karakuri trust-clone <agent command...>" <<<"$out"

echo "=== in a herdr-core terminal"
hc() { "${E[@]}" "$core" "$@"; }
hc server start --json >/dev/null
socket=$(hc server status --json | jq -r '.socket // empty')
[[ -z $socket || $socket == "$T"/* ]] || {
	echo "ABORT: the core answering is not the scratch one ($socket)"
	exit 1
}
[[ -n $(find "$T/run" -type s) ]] || {
	echo "ABORT: no scratch core socket under $T/run"
	exit 1
}
# term <name> <dir> <agent command...>: trust-clone in a new terminal there; prints the terminal's address.
term() {
	local name=$1 dir=$2
	shift 2
	hc run --bg --json --name "$name" --cwd "$dir" -- env "${V[@]}" "${tc[@]}" "$@" | jq -r .address
}
# got <terminal>: what the fake agent printed there.
got() {
	local _
	for _ in $(seq 50); do
		[[ -s $T/out/$1 ]] && break
		sleep 0.2
	done
	cat "$T/out/$1" 2>/dev/null
}
label() { hc get "$1" --json | jq -r '.labels["karakuri.claude.session"] // empty'; }
uuid='^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'

fixture
t=$(term new "$WT" "$T/fake/claude" --dangerously-skip-permissions)
args=$(got "$t")
id=$(label "$t")
check "a new session: the terminal is labelled with a new id" grep -Eq "$uuid" <<<"$id"
check "and Claude gets it as --session-id, first" test "$args" = "$(lines "$WT" --session-id "$id" --dangerously-skip-permissions)"
check "and the clone is trusted" trusted

n=0
for resume in "--resume abc" "--resume=abc" "-r" "--continue" "-c" "--session-id 0f0e" "--session-id=0f0e" "--fork-session -r abc"; do
	n=$((n + 1))
	# shellcheck disable=SC2086 # split on purpose: the flag and its value
	t=$(term "resume-$n" "$C" "$T/fake/claude" --dangerously-skip-permissions $resume)
	# shellcheck disable=SC2086 # split on purpose, as above
	check "$resume: no new id, the arguments as they were" test "$(got "$t")" = "$(lines "$C" --dangerously-skip-permissions $resume)"
	check "$resume: no label" test -z "$(label "$t")"
done

out=$(tc "$C" HC_TERMINAL_ID=t999 -- "$T/fake/claude" -x)
check "a label that cannot be written: it says so" grep -q "cannot label terminal t999" "$T/err"
check "and starts Claude without --session-id" test "$out" = "$(lines "$C" -x)"

echo "=== the locked claude: $claude"
printf '{"skipDangerousModePermissionPrompt":true}\n' >"$T/cfg/settings.json"
# real <name> <dir>: the real claude through trust-clone in a new terminal; prints its address.
real() { term "$1" "$2" "$claude" --dangerously-skip-permissions; }
# settle <terminal>: waits up to 60 s for Claude to reach its prompt or its trust dialog, and prints which: idle,
# dialog, or what it reports otherwise. The dialog is the status blocked/permission; earlier releases (2.1.323) report
# nothing while it is up, so then it is its title on the screen.
settle() {
	local st _
	for _ in $(seq 120); do
		st=$(hc get "$1" --json | jq -r '.status // {} | if .state == "blocked" and .kind == "permission" then "dialog" else .state // "" end')
		case $st in idle | dialog) break ;; esac
		if [[ -z $st ]] && hc read "$1" 2>/dev/null | grep -q 'Accessing workspace:'; then
			st=dialog
			break
		fi
		sleep 0.5
	done
	echo "${st:-nothing}"
}

fixture
t=$(real untrusted "$O")
st=$(settle "$t")
check "outside the root it stops at the trust dialog ($st)" test "$st" = dialog
[[ $st == dialog ]] || hc read "$t" || true
hc kill "$t" >/dev/null 2>&1 || true

fixture
t=$(real trusted "$WT")
st=$(settle "$t")
id=$(label "$t")
pid=$(hc get "$t" --json | jq -r .pid)
check "in a worktree of a clone under the root it meets no dialog ($st)" test "$st" = idle
[[ $st == idle ]] || hc read "$t" || true
check "the clone's entry is trusted" trusted
check "its terminal is labelled with a new id" grep -Eq "$uuid" <<<"$id"
check "and Claude runs that session" test "$(jq -r .sessionId "$T/cfg/sessions/$pid.json" 2>/dev/null)" = "${id:-no label}"
hc kill "$t" >/dev/null 2>&1 || true

echo
if ((fails)); then
	echo "$fails failed"
	exit 1
fi
echo "all passed"
