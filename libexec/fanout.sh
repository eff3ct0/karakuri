#!/usr/bin/env bash
# karakuri fanout (herdr-fanout): spreads an effort's prepared work into herdr tabs, one tab per free ticket that has a
# role, each running that role's template on its ticket.
#
# The tabs are made from the machine that runs herdr-core, so the Herdr app needs nothing: each role starts in a
# herdr-core terminal labelled herdr.space/herdr.tab, and the space and the named tabs go into the core's `herdr-app`
# document, which holds this machine's spaces and tabs and which the app reads and writes (doc.get, then doc.set with
# the version it returned, retried on `conflict`).
#
# One run, under a lock every run on this machine shares:
#   0. the own-tab pass: the Claude sessions of the tabs a person opened, which `karakuri session-label` labels, lost
#      to a restart or a killed process: one lost during a turn is resumed, at most once per boot; one lost while idle
#      is offered, its resume command left on its zsh prompt; with --own-offers (what `karakuri resume` runs before it
#      waits for GitHub), only the offers, and nothing else happens;
#   1. the sweep: role tabs whose ticket is closed and whose agent has been quiet for an hour end, and leave the
#      document; so does a recovery shell (below) whose ticket is closed or no longer assigned to the runner, at once.
#      An orchestrator's ticket is its effort;
#   2. the resume: the effort's role tabs whose agent was lost (a recovery shell) get their agent back, on its own
#      Claude session, while their ticket is open and still the runner's, and so do the effort's orchestrator while
#      the effort is open and the machine's resources agent; with --resume (`karakuri resume`), every effort's, and
#      nothing else happens;
#   3. the effort's frontier, in map order, each ticket's role from the role table;
#   4. outside the caps, when the frontier is not empty: the effort's orchestrator, in a tab `orchestrator` of the
#      effort's space, when the effort has no live one, and the machine's resources agent, in a tab `resources` of
#      the space `karakuri`, when the machine has no live one; neither while the one step 2 resumed has yet to
#      come up;
#   5. per ticket: skipped without a role or over a cap, else read again, claimed, and its role started; a role that
#      does not take its task is ended and its ticket unclaimed;
#   6. one versioned write of the document; when it fails, every terminal this run started ends and its ticket is
#      unclaimed.
#
# A recovery shell is what herdr-core leaves in a kept terminal whose program is gone, after a restart of the core
# (a reboot) or a lost process: the terminal, its labels, its folder and its tab stay, its argv becomes the shell alone
# and its template field empty. The resume types `cd <folder> && exec <role command> --resume <session> <message>`
# into it, so the tab stays as it was.
# shellcheck disable=SC2310,SC2312 # its functions fail as their last command does, and each caller checks what it needs
set -euo pipefail

# The name this was called by, for its messages: `karakuri fanout`, `karakuri resume`, or the alias herdr-fanout. Not
# passed on to the agents it starts.
prog=${KARAKURI_PROG:-karakuri fanout}
unset KARAKURI_PROG

# The person the agents work for, as the resume line of a hitl tab names them: the package writes its userName, shell
# quoted, in place of the placeholder below, and KARAKURI_USER_NAME, when set, wins.
# shellcheck disable=SC2016 # a name in single quotes, such as one with a $, is meant literally
user_name=${KARAKURI_USER_NAME:-@user@}
unset KARAKURI_USER_NAME

usage() {
	echo "Usage: $prog [options] [<effort>]"
	cat <<'EOF'

Spreads an effort's prepared work: one herdr tab per ticket on its frontier (its open sub-issues
with no open blocker and no assignee, in map order) that has a role, each running that role's
herdr-core template on its ticket. Each ticket is read again and claimed (assigned to you) just
before its role starts, so running it again opens only what is new.

  <effort>          the map, or any parent issue: https://github.com/<owner>/<repo>/issues/<n>
                    or <owner>/<repo>#<n>. Left out inside a tab this started: that tab's effort
                    (a refill)

The role of each ticket:
  under a wayfinder:map   wayfinder:research -> researcher, wayfinder:grilling and
                          wayfinder:prototype -> hitl, wayfinder:task -> implementer
  under any other issue   ready-for-agent -> implementer
  anything else           no role: left on the frontier, and reported

Options:
  --space <name>    the space for a new effort: the one with that name, unless it holds another
                    effort's tabs, else a new one. Later runs find the effort's space by its
                    terminals' karakuri.effort label; --space is required until there is one
  --cwd <dir>       where the roles start (default: the clone of each ticket's repo, from grove clone)
  --prompt <text>   added after each ticket's task; {map}, {url} and {number} are replaced. Kept in
                    the karakuri.prompt label, which a run from one of the effort's tabs reuses when
                    it gets no --prompt
  --limit <n>       at most n tickets
  --max-agents <n>  at most n Claude Code sessions alive on this machine, in every herdr space,
                    counting those already there (every live claude-code terminal, working, blocked
                    or done and waiting: each holds its memory); default 16
  --max-working <n> researcher and implementer start only while fewer than n agents are working on
                    this machine, counting those this run started; default 6. hitl has no such cap
  --dry-run         print what it would do: claims, starts, ends and writes nothing
  --resume          only bring back the lost Claude sessions of own tabs and the lost agents of
                    every effort's role tabs (what `karakuri resume` runs): no effort, nothing spread
  --own-offers      only offer the lost idle Claude sessions of own tabs, which needs no network
                    (what `karakuri resume` runs before it waits for GitHub)
  --task <terminal> only print the task this gives the role of a terminal it started, from its
                    karakuri.role, .ticket, .effort and .prompt labels (what `karakuri handoff` puts
                    before a handed-off role's summary): reads the effort, changes nothing
  -h, --help        this help

Every run first brings back the Claude sessions of your own tabs (the tabs without a karakuri.ticket
or karakuri.role label), which `karakuri session-label` keeps labelled (karakuri.claude.*): a tab
whose own shell is in front again while the Claude process it recorded is gone held a Claude that
was lost. Lost during a turn, it is resumed in that shell, told what happened, at most once per
session per boot; lost while idle, its resume command is left on its zsh prompt, unrun, once per
shell. One that cannot come back is labelled karakuri.claude.stuck=<cause>, its command offered,
and never tried again. A Claude suspended with Ctrl+Z is left alone.

Then it sweeps the tabs of closed tickets: a terminal labelled karakuri.ticket whose ticket
is closed ends once its agent has been idle or done for an hour, and its tab leaves the document;
a finished one is removed. The terminal it runs in, open tickets, working or blocked agents and
terminals without that label are never touched. A recovery shell, the bare shell herdr-core leaves
where a kept terminal's program was lost (a reboot, a killed agent), ends at once when its ticket
is closed or no longer assigned to you.

Then it resumes the effort's role tabs that show a recovery shell, while their ticket is open and
assigned to you: it types the role's command with --resume <its karakuri.claude.session> and a line
saying what happened into that shell. hitl tabs come back without limit, researcher and
implementer within --max-working, the rest on a later run. A tab that cannot come back gets the
label karakuri.stuck=<cause> and one comment on its ticket (a later run posts one that fails), and
its ticket stays claimed. The effort's orchestrator comes back the same way while the effort is
open, and the machine's resources agent always, both without limit; the orchestrator's comment
goes on the effort, the resources agent gets none.

When the frontier is not empty, it starts first, outside --max-agents and --max-working (and
counting against neither): the effort's orchestrator, the agent you talk to for the effort, in a
tab orchestrator of its space, when no live agent carries karakuri.role=orchestrator and the
effort's karakuri.effort; and the machine's resources agent, in a tab resources of the space
karakuri, when no live agent carries karakuri.role=resources. Live means a live terminal whose
agent reports a status. Neither starts while the one this run resumed is still a bare shell or
did not take the resume: the next run types it again; nor does --dry-run announce one while it
would resume one. Both start in the effort's clone (--cwd), from the herdr-core templates
orchestrator and resources; the orchestrator gets the effort and the --prompt words as its task.
EOF
}

# Stops the run. Once the sweep has removed terminals, their tabs still leave the document first.
die() {
	echo "$prog: $*" >&2
	drop_swept
	exit 1
}

# The write a run that stops early after the sweep still owes the document: the swept tabs out (write_doc, below).
swept_pending=false
drop_swept() {
	local why
	$swept_pending || return 0
	swept_pending=false
	why=$(write_doc) || echo "$prog: cannot drop the swept tabs from the herdr-app document: $why" >&2
}

space_name=""
cwd=""
prompt=""
prompt_given=false
limit=""
max_agents=16
max_working=6
dry_run=false
resume_only=false
own_offers_only=false
effort_ref=""
task_for=""
while (($#)); do
	case $1 in
	--space | --cwd | --prompt | --limit | --max-agents | --max-working | --task)
		(($# >= 2)) || die "$1 needs a value"
		case $1 in
		--space) space_name=$2 ;;
		--cwd) cwd=$2 ;;
		--prompt)
			prompt=$2
			prompt_given=true
			;;
		--limit) limit=$2 ;;
		--max-agents) max_agents=$2 ;;
		--max-working) max_working=$2 ;;
		--task) task_for=$2 ;;
		esac
		shift 2
		;;
	--dry-run)
		dry_run=true
		shift
		;;
	--resume)
		resume_only=true
		shift
		;;
	--own-offers)
		resume_only=true
		own_offers_only=true
		shift
		;;
	-h | --help)
		usage
		exit 0
		;;
	-*) die "unknown option $1 (see --help)" ;;
	*)
		[[ -z $effort_ref ]] || die "one effort at a time"
		effort_ref=$1
		shift
		;;
	esac
done
if [[ -n $task_for ]]; then
	! $resume_only && [[ -z $effort_ref ]] || die "--task takes no effort and no other mode"
elif $resume_only; then
	! $own_offers_only || [[ -z $effort_ref ]] || die "--own-offers takes no effort: it offers in every own tab"
	[[ -z $effort_ref ]] || die "--resume takes no effort: it resumes every effort's tabs"
elif [[ -z $effort_ref && -z ${HC_TERMINAL_ID:-} ]]; then
	usage >&2
	exit 2
fi
[[ -z $limit || $limit =~ ^[1-9][0-9]*$ ]] || die "--limit takes a positive number"
[[ $max_agents =~ ^[1-9][0-9]*$ ]] || die "--max-agents takes a positive number"
[[ $max_working =~ ^[1-9][0-9]*$ ]] || die "--max-working takes a positive number"

# The core the Herdr app runs here: the declared one, which the package puts first on the PATH.
hc_bin=$(command -v herdr-core || true)
[[ -n $hc_bin ]] || die "herdr-core not found on PATH"

# The run's lock (below), when it holds one, is closed for every herdr-core command: one that finds no core running
# starts it, and a core that inherited the lock would hold it for as long as it runs.
lock_fd=""
hc() {
	if [[ -n $lock_fd ]]; then
		"$hc_bin" "$@" {lock_fd}>&-
	else
		"$hc_bin" "$@"
	fi
}

# One JSON-RPC call to the core; the params come on stdin, so a large document never hits the argument limit.
# Prints the result, or the error's kind on stderr and fails.
rpc() {
	local reply
	reply=$(jq -c --arg method "$1" '{jsonrpc: "2.0", id: 1, method: $method, params: .}' |
		hc connect | jq -c 'select(.id == 1)')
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

new_id() {
	local hex
	hex=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
	printf '%s%s' "$1" "$hex"
}

# A terminal's labels, {} when it has none or is gone.
labels_of() {
	hc get "$1" --json 2>/dev/null | jq -c '.labels // {}' || echo '{}'
}

# Each ticket's task: its skill, then the rule for heavy jobs, then the words given with --prompt.
# Many agents share this machine: their heavy jobs queue for a slot (`karakuri slot`).
# shellcheck disable=SC2016 # the backticks are text for the agent
slot_rule='Before every heavy job (devenv test, nix flake check, nix build, bats/kcov, sbt, cargo, docker, each side of a critic'"'"'s differential run) take a slot with `karakuri slot run -l "<ticket>: <what>" -- <cmd>` (it may wait: run it in the background), and put this rule in every critic or subagent brief that runs heavy commands.'
# The skill is named in words, not as a slash command: the task reaches the agent after the role's instructions (and
# hc wraps what it sends), so Claude Code never runs a slash command in it, and these skills refuse the Skill tool
# (disable-model-invocation).
skill_task() {
	local skill=$1 args=$2
	# shellcheck disable=SC2016 # the backticks are text for the agent
	printf '%s asks you to run the `%s` skill of mattpocock-skills on %s, as if %s had typed `/mattpocock-skills:%s %s`. It only starts from a typed slash command and the Skill tool refuses it, so read its SKILL.md (the newest version of `~/.claude/plugins/cache/*/mattpocock-skills/*/skills/*/%s/SKILL.md`) and follow it.' \
		"$user_name" "$skill" "$args" "$user_name" "$skill" "$args" "$skill"
}
task_of() {
	local number=$1 url=$2 text
	if [[ $wayfinder == true ]]; then
		text=$(skill_task wayfinder "$effort_url #$number")
	else
		text=$(skill_task implement "$url")
	fi
	text+=$'\n\n'"$slot_rule"
	if [[ -n $prompt ]]; then
		local words=${prompt//\{map\}/$effort_url}
		words=${words//\{url\}/$url}
		words=${words//\{number\}/$number}
		text+=$'\n\n'"$words"
	fi
	printf '%s' "$text"
}
# The orchestrator's task: the effort, then the standing words, their placeholders filled for the effort.
orchestrator_task() {
	local text=$effort_url words
	words=${prompt//\{map\}/$effort_url}
	words=${words//\{url\}/$effort_url}
	words=${words//\{number\}/$map_number}
	[[ -z $words ]] || text+=$'\n\n'"$words"
	printf '%s' "$text"
}
resources_task="Measure this machine now, then answer the orchestrators as they write to you."

# --task: the task of a terminal this started, as its labels say, and nothing else. The resources agent's needs no
# effort; the others' need the effort read, for whether it is a wayfinder map.
task_role=""
task_ticket=""
if [[ -n $task_for ]]; then
	task_rec=$(hc get "$task_for" --json 2>/dev/null) || die "herdr-core does not know the terminal $task_for"
	task_label() { jq -r --arg k "$1" '.labels[$k] // empty' <<<"$task_rec"; }
	task_role=$(task_label karakuri.role)
	task_ticket=$(task_label karakuri.ticket)
	prompt=$(task_label karakuri.prompt)
	effort_ref=$(task_label karakuri.effort)
	[[ -n $task_role ]] || die "$task_for has no karakuri.role label: no role, no task"
	if [[ $task_role == resources ]]; then
		printf '%s' "$resources_task"
		exit 0
	fi
	[[ -n $effort_ref ]] || die "$task_for has no karakuri.effort label: no effort to read"
	[[ $task_role == orchestrator || $task_ticket =~ /issues/[0-9]+$ ]] ||
		die "$task_for has no karakuri.ticket label naming an issue"
fi

# The terminal this runs in, when it runs in one: a refill takes its effort, and a run for that effort its words.
here='{}'
if [[ -n ${HC_TERMINAL_ID:-} ]]; then
	here=$(labels_of "$HC_TERMINAL_ID")
fi
refill=false
if [[ -z $effort_ref ]] && ! $resume_only && [[ -z $task_for ]]; then
	effort_ref=$(jq -r '.["karakuri.effort"] // empty' <<<"$here")
	[[ -n $effort_ref ]] ||
		die "this terminal ($HC_TERMINAL_ID) is not one $prog started: name the effort (see --help)"
	refill=true
fi

if $resume_only; then
	:
elif [[ $effort_ref =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)/?$ ]] ||
	[[ $effort_ref =~ ^([^/#[:space:]]+/[^/#[:space:]]+)#([0-9]+)$ ]]; then
	repo=${BASH_REMATCH[1]}
	map_number=${BASH_REMATCH[2]}
else
	die "not a GitHub issue: $effort_ref"
fi

if [[ -n $task_for ]]; then
	map_json=$(gh api "repos/$repo/issues/$map_number") || die "cannot read $repo#$map_number"
	effort_url=$(jq -r .html_url <<<"$map_json")
	wayfinder=$(jq -r '[.labels[].name] | index("wayfinder:map") != null' <<<"$map_json")
	if [[ $task_role == orchestrator ]]; then
		orchestrator_task
	else
		task_of "${task_ticket##*/}" "$task_ticket"
	fi
	exit 0
fi

# One run at a time on this machine: every session claims as the same GitHub user, so only the lock keeps two runs
# (two tabs refilling at once) off the same ticket, and the cap counts what the run before started.
if ! $dry_run; then
	lock=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/karakuri-fanout.lock
	exec {lock_fd}>>"$lock"
	if ! flock -n "$lock_fd"; then
		echo "$prog: another run holds $lock; waiting for it" >&2
		flock "$lock_fd"
	fi
fi

# The role table: a wayfinder ticket's type, or a plan issue's triage label.
role_of() {
	if [[ $wayfinder == true ]]; then
		jq -r 'if index("wayfinder:research") then "researcher"
			elif index("wayfinder:grilling") or index("wayfinder:prototype") then "hitl"
			elif index("wayfinder:task") then "implementer" else "" end' <<<"$1"
	else
		jq -r 'if index("ready-for-agent") then "implementer" else "" end' <<<"$1"
	fi
}

# A tab's name: `#<n> <title>`, or `<repo>#<n> <title>` for another repo, the title cut at a word boundary so that the
# name fits in 28 characters.
tab_name() {
	jq -rn --arg prefix "$1" --arg title "$2" '
		reduce ($title | [splits("\\s+")][] | select(. != "")) as $w ({name: $prefix, full: false};
			if .full then . elif ((.name + " " + $w) | length) <= 28 then .name += " " + $w else .full = true end)
		| .name'
}

doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || die "cannot read the core's herdr-app document"

# A recovery shell: herdr-core gave the terminal back its shell where its program was lost, so its argv is the shell
# alone (a role's is `sh -c <command>`), and nothing runs in front of it: no foreground yet, or the bare shell. The pid
# alone does not tell: a resumed agent is exec'ed in the shell's place, keeping its pid and its argv.
recovery_shell() {
	jq -e 'def shell: test("(^|/)-?(ba|z|fi|da|k)?sh$");
		.state == "live" and (.argv | length) == 1 and (.argv[0] | shell)
		and (.foreground == null or ((.foreground.argv | length) == 1 and (.foreground.argv[0] | shell)))' \
		<<<"$1" >/dev/null
}

# The GitHub login claims are made as (`@me`), read once.
me=""
my_login() {
	[[ -n $me ]] || me=$(gh api user --jq .login) || return 1
	[[ -n $me ]]
}

# What is known of a ticket, read once per run (in this shell, not a subshell, so the reads are kept), in `whose`:
# closed; open; unknown when it cannot be read; and, when the second argument is true, mine or theirs for an open
# ticket assigned to me or not (open still when the login cannot be read).
declare -A ticket_json=()
whose=""
read_ticket() {
	local ticket=$1 need_mine=${2:-false} state
	if [[ -z ${ticket_json[$ticket]:-} ]]; then
		ticket_json[$ticket]=unknown
		if [[ $ticket =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)$ ]]; then
			ticket_json[$ticket]=$(gh api "repos/${BASH_REMATCH[1]}/issues/${BASH_REMATCH[2]}" |
				jq -c '{state, assignees: [.assignees[]?.login]}') || ticket_json[$ticket]=unknown
		fi
	fi
	whose=unknown
	[[ ${ticket_json[$ticket]} != unknown ]] || return 0
	state=$(jq -r .state <<<"${ticket_json[$ticket]}")
	case $state in
	closed) whose=closed ;;
	open)
		whose=open
		if [[ $need_mine == true ]] && my_login; then
			whose=theirs
			! jq -e --arg me "$me" '.assignees | index($me) != null' <<<"${ticket_json[$ticket]}" >/dev/null ||
				whose=mine
		fi
		;;
	*) ;;
	esac
}

# The run's status: 1 once something it should have done is left for a later run.
failed=0

# The resume, of own tabs and role tabs. What a resumed agent is told, as one line, so that the shell takes it as one
# command, by its kind: a working role's names its ticket (hitl, or afk for the others), an orchestrator's its effort,
# and an own tab's (own) and the resources agent's nothing.
message() {
	local kind=$1 ticket=${2:-} text
	case $kind in
	orchestrator)
		printf '%s' "karakuri resumed this session: $(uname -n) restarted or your process was killed while you ran the effort $ticket. Check the real state before you go on: the effort's tickets and its tracker artifact, its tabs (hc ls --label karakuri.effort=$ticket), and the messages you had not answered yet. Then tell $user_name in two lines where you were, and carry on."
		return 0
		;;
	resources)
		printf '%s' "karakuri resumed this session: $(uname -n) restarted or your process was killed. Measure the machine again before you answer anyone (memory and its pressure, the user managers' app.slice, karakuri slot status), then carry on."
		return 0
		;;
	*) ;;
	esac
	if [[ $kind == own ]]; then
		printf '%s' "karakuri resumed this session: $(uname -n) restarted or your process was killed during your last turn. If $user_name interrupted that turn, or it ended waiting for $user_name's answer, say in one line that you were resumed, and wait. Otherwise check the real state before you go on: your worktree (git status, what is pushed), and what you ran in the background or as hc children, your critic included. Start again only what is gone, say in one line that you were resumed, then carry on with what you were doing."
		return 0
	fi
	text="karakuri resumed this session: $(uname -n) restarted or your process was killed while you worked on $ticket, which is still claimed. Check the real state before you go on: the ticket (still open, still assigned, new comments), your worktree (git status, what is pushed), and what you ran in the background or as hc children, your critic included. Start again only what is gone, then"
	if [[ $kind == hitl ]]; then
		text+=" tell $user_name in two lines where you were, and wait."
	else
		text+=" carry on."
	fi
	printf '%s' "$text"
}

# Where a terminal is shown: `<space> / <tab> (<terminal>)`, from the document, else the terminal alone.
where_of() {
	jq -r --arg t "$1" '[(.value.spaces // [])[] | . as $s | (.tabs // [])[]
		| select([.. | .terminal? // empty] | index($t)) | "\($s.name // "") / \(.name // "")"][0] // empty
		| "\(.) (\($t))"' <<<"$doc" | grep . || echo "$1"
}

# KARAKURI_RESUME_WATCH: how long, in seconds, a resumed agent, own or a role's, has to report its status (60 by
# default; tests shorten it).
watch_s=${KARAKURI_RESUME_WATCH:-60}
[[ $watch_s =~ ^[1-9][0-9]*$ ]] || die "KARAKURI_RESUME_WATCH takes a positive number of seconds"

# The own-tab pass: the Claude sessions of the tabs a person opened (no karakuri.ticket or karakuri.role label), which
# `karakuri session-label` keeps labelled. Such a tab held a Claude that was lost when it still has its
# karakuri.claude.session label, its own shell is in front (the terminal's root process, a shell), and the Claude
# process its karakuri.claude.proc label names is gone: another boot, no such pid, or a pid reused with another start
# time. A Claude suspended with Ctrl+Z still exists, so it is left alone, as is one the person ended (the hook removed
# its labels).
#   lost during a turn (karakuri.claude.turn working, or resuming when a resume did not take): resumed with a message,
#     at most once per session per boot (karakuri.claude.resumed=<boot id>/<session>); lost again in the same boot, it
#     is stuck, so that resuming never feeds the load that killed it;
#   lost while idle: offered, its resume command put on its zsh prompt (print -z), unrun, once per shell
#     (karakuri.claude.offered=<shell pid>); only zsh has print -z, so another shell gets nothing, and the report says so.
# A tab that cannot come back gets karakuri.claude.stuck=<cause> and its command offered; it is never tried again, and
# every run reports it. A new session in the tab clears that label. The cap does not hold own tabs back.
boot_id=$(</proc/sys/kernel/random/boot_id)
own_resumed=0
own_up='[]'

# Whether the Claude process a record's karakuri.claude.proc label names (<boot id>/<pid>/<start time>) still exists.
claude_alive() {
	local b pid start s f
	IFS=/ read -r b pid start < <(jq -r '.labels["karakuri.claude.proc"] // ""' <<<"$1")
	[[ -n ${pid:-} && $b == "$boot_id" ]] || return 1
	s=$(cat "/proc/$pid/stat" 2>/dev/null) || return 1
	read -r -a f <<<"${s##*) }"
	[[ ${f[19]} == "$start" ]]
}

# The command that resumes a record's session, from the labels the hook left: `cd <folder> && claude
# [--dangerously-skip-permissions] --resume <session> [<message>]`. No --model: the session brings its own back. No
# exec: the tab is the person's shell, back in front when Claude exits, as before the loss.
own_command() {
	local rec=$1 folder session flags=""
	folder=$(jq -r '.labels["karakuri.claude.cwd"] // .cwd // "."' <<<"$rec")
	session=$(jq -r '.labels["karakuri.claude.session"]' <<<"$rec")
	[[ $(jq -r '.labels["karakuri.claude.bypass"] // ""' <<<"$rec") != 1 ]] || flags=" --dangerously-skip-permissions"
	printf 'cd %q && claude%s --resume %s' "$folder" "$flags" "$session"
	[[ -z ${2:-} ]] || printf ' %q' "$2"
}

# Offers a record's session on its zsh prompt, once per shell. The leading space keeps the line out of zsh's history
# (HIST_IGNORE_SPACE).
own_offer() {
	local t=$1 rec=$2 where=$3 why=$4 session
	session=$(jq -r '.labels["karakuri.claude.session"]' <<<"$rec")
	if ! jq -e '(.foreground.argv[0] // "") | test("(^|/)-?zsh$")' <<<"$rec" >/dev/null; then
		echo "$where: $why; its Claude session $session is not offered, its shell is not zsh"
		return 0
	fi
	if $dry_run; then
		echo "$where: $why; would offer its Claude session $session on its prompt"
		return 0
	fi
	if hc send "$t" " print -z -- $(printf '%q' "$(own_command "$rec")")" >/dev/null 2>&1 &&
		hc label "$t" "karakuri.claude.offered=$(jq -r .pid <<<"$rec")" >/dev/null 2>&1; then
		echo "$where: $why; its Claude session $session is offered on its prompt"
	else
		echo "$where: $why; cannot offer its Claude session $session, the next run tries again" >&2
		failed=1
	fi
}

# Labels a record's tab stuck with a cause, then offers its command.
own_stuck() {
	local t=$1 rec=$2 where=$3 cause=$4
	if $dry_run; then
		echo "$where: would be labelled stuck, $cause"
		own_offer "$t" "$rec" "$where" "cannot come back, $cause"
		return 0
	fi
	# The mark first: a tab is offered only once it is marked, so that no later run resumes it.
	if ! hc label "$t" "karakuri.claude.stuck=$cause" >/dev/null 2>&1; then
		echo "$where: cannot come back, $cause; cannot mark it stuck, the next run tries again" >&2
		failed=1
		return 0
	fi
	own_offer "$t" "$rec" "$where" "cannot come back, $cause; never tried again"
}

own_tabs() {
	local list t rec labels session where decision why i now outcome screen
	list=$(hc ls --json) || die "cannot list the terminals of herdr-core"
	for t in $(jq -r '.terminals[]?.address' <<<"$list"); do
		[[ $t != "${HC_TERMINAL_ID:-}" ]] || continue
		rec=$(hc get "$t" --json 2>/dev/null) || continue
		labels=$(jq -c '.labels // {}' <<<"$rec")
		# Role tabs come back through their role (resume_tabs, below).
		jq -e 'has("karakuri.ticket") or has("karakuri.role") | not' <<<"$labels" >/dev/null || continue
		session=$(jq -r '.["karakuri.claude.session"] // empty' <<<"$labels")
		[[ -n $session ]] || continue
		where=$(where_of "$t")
		why=$(jq -r '.["karakuri.claude.stuck"] // empty' <<<"$labels")
		if [[ -n $why ]]; then
			echo "$where: left as it is, its Claude session $session could not come back ($why)"
			continue
		fi
		# A core that just started gives a kept terminal its recovery shell a moment after the record: up to 10 s.
		for ((i = 0; i < 50; i++)); do
			jq -e '.foreground != null' <<<"$rec" >/dev/null && break
			sleep 0.2
			rec=$(hc get "$t" --json 2>/dev/null) || continue 2
		done
		jq -e 'def shell: test("(^|/)-?(ba|z|fi|da|k)?sh$");
			.foreground != null and .foreground.pid == .pid and ((.foreground.argv[0] // "") | shell)' \
			<<<"$rec" >/dev/null || continue
		! claude_alive "$rec" || continue
		decision=$(jq -r --arg resumed "$boot_id/$session" --arg pid "$(jq -r .pid <<<"$rec")" '
			if .["karakuri.claude.turn"] == "working" or .["karakuri.claude.turn"] == "resuming" then
				if .["karakuri.claude.resumed"] == $resumed then "again" else "resume" end
			elif .["karakuri.claude.offered"] == $pid then "offered"
			else "offer" end' <<<"$labels")
		# Nothing is typed from a label that is no session id.
		if [[ ! $session =~ ^[A-Za-z0-9-]+$ ]]; then
			$dry_run || hc label "$t" "karakuri.claude.stuck=no session id" >/dev/null 2>&1 || failed=1
			echo "$where: cannot come back, its karakuri.claude.session label is no session id; nothing offered"
			continue
		fi
		case $decision in
		offered) ;;
		offer) own_offer "$t" "$rec" "$where" "its Claude was lost while idle" ;;
		again) own_stuck "$t" "$rec" "$where" "lost again after its resume in this boot" ;;
		resume)
			if $own_offers_only; then
				echo "$where: its Claude was lost while working; resumed once GitHub answers"
				continue
			fi
			if $dry_run; then
				echo "$where: its Claude was lost while working; would resume its session $session"
				continue
			fi
			# karakuri.claude.turn=resuming until the resumed Claude's own hook says otherwise; herdr.seen=0 has the app
			# flag the tab when the resumed turn ends.
			# The once-per-boot mark first: nothing is typed unless it holds, so that a failure later in this run, or
			# a loss of the resumed Claude, never brings a second resume in this boot.
			if ! hc label "$t" herdr.seen=0 karakuri.claude.turn=resuming "karakuri.claude.resumed=$boot_id/$session" \
				>/dev/null 2>&1; then
				echo "$where: its Claude was lost while working; cannot mark its resume, the next run tries again" >&2
				failed=1
				continue
			fi
			outcome=pending
			if hc send "$t" " $(own_command "$rec" "$(message own)")" >/dev/null 2>&1; then
				# Up only on a status of Claude's own: the foreground proves nothing.
				for ((i = 0; i < watch_s * 5; i++)); do
					sleep 0.2
					now=$(hc get "$t" --json 2>/dev/null) || continue
					if jq -e '.status != null' <<<"$now" >/dev/null; then
						outcome=up
						break
					fi
				done
			else
				now=$rec
			fi
			if [[ $outcome == up ]]; then
				echo "$where: its Claude was lost while working; resumed its session $session"
				own_resumed=$((own_resumed + 1))
				own_up=$(jq -c --arg t "$t" '. + [$t]' <<<"$own_up")
			elif jq -e '.foreground.pid == .pid' <<<"$now" >/dev/null; then
				# The shell is back in front with no status: Claude exited at once, or never started.
				why="did not start"
				screen=$(hc read "$t" 2>/dev/null) || screen=""
				[[ $screen != *"No conversation found"* ]] || why="session not found"
				own_stuck "$t" "$now" "$where" "$why"
			else
				hc label "$t" karakuri.claude.stuck=silent >/dev/null 2>&1 || failed=1
				echo "$where: cannot come back, silent: something in front never reported (a sign-in or trust screen?)"
			fi
			;;
		*) ;;
		esac
	done
}

own_tabs
if $own_offers_only; then
	exit "$failed"
fi

# The effort, read after the own-tab pass, which needs no GitHub: its canonical spelling (grove clones by it, and its
# label carries it) and whether it is a wayfinder map.
effort_url=""
if ! $resume_only; then
	map_json=$(gh api "repos/$repo/issues/$map_number") || die "cannot read $repo#$map_number"
	effort_url=$(jq -r .html_url <<<"$map_json")
	[[ $effort_url =~ ^https://github\.com/([^/]+/[^/]+)/issues/ ]] && repo=${BASH_REMATCH[1]}
	wayfinder=$(jq -r '[.labels[].name] | index("wayfinder:map") != null' <<<"$map_json")
	if ! $prompt_given && [[ $(jq -r '.["karakuri.effort"] // empty' <<<"$here") == "$effort_url" ]]; then
		prompt=$(jq -r '.["karakuri.prompt"] // empty' <<<"$here")
	fi
fi

# The sweep: the role tabs of closed tickets, on every run, whatever their effort. An orchestrator's ticket is its
# effort, which is nobody's: only its closing ends it.
now_ms=$(($(date +%s%N) / 1000000))
hour_ms=3600000
swept='[]'
all=$(hc ls --all --json) || die "cannot list the terminals of herdr-core"
mapfile -t addresses < <(jq -r '.terminals[]?.address' <<<"$all")
for t in "${addresses[@]}"; do
	[[ $t != "${HC_TERMINAL_ID:-}" ]] || continue
	rec=$(hc get "$t" --json 2>/dev/null) || continue
	ticket=$(jq -r '.labels["karakuri.ticket"] // empty' <<<"$rec")
	need_mine=true
	if [[ -z $ticket && $(jq -r '.labels["karakuri.role"] // empty' <<<"$rec") == orchestrator ]]; then
		ticket=$(jq -r '.labels["karakuri.effort"] // empty' <<<"$rec")
		need_mine=false
	fi
	[[ $ticket =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)$ ]] || continue
	why=""
	# A recovery shell holds no conversation to protect: it ends at once, when its ticket is closed or not ours.
	if recovery_shell "$rec"; then
		read_ticket "$ticket" "$need_mine"
		case $whose in
		closed) why="$ticket is closed" ;;
		theirs) why="$ticket is no longer assigned to $me" ;;
		*) ;;
		esac
	else
		read_ticket "$ticket"
	fi
	if [[ -z $why && $whose == closed ]]; then
		quiet=$(jq -r --argjson since $((now_ms - hour_ms)) '
			if .state == "finished" then "finished"
			elif (.status.state == "idle" or .status.state == "done") and (.status_ms // $since + 1) <= $since then "quiet"
			else "" end' <<<"$rec")
		[[ -z $quiet ]] || why="$ticket is closed"
	fi
	[[ -n $why ]] || continue
	if $dry_run; then
		echo "$t: would sweep it, $why"
		continue
	fi
	[[ $(jq -r .state <<<"$rec") == finished ]] || hc kill "$t" >/dev/null 2>&1 || true
	if hc rm "$t" >/dev/null 2>&1; then
		echo "$t: swept, $why"
		swept=$(jq -c --arg t "$t" '. + [$t]' <<<"$swept")
	else
		echo "$t: cannot sweep it, $why" >&2
	fi
done
# The swept terminals are gone, so no later run finds their tabs: whatever exit this run takes from here, the next
# document write drops them, in finish, or in drop_swept when the run stops early.
[[ $swept == '[]' ]] || swept_pending=true

# Puts the new tabs into the document and drops the swept ones, in one versioned write. The app may have written it
# meanwhile, even adding the labelled terminals itself under unnamed tabs: then only the names change. Each new tab
# goes into its space (`places`: the effort's, and `karakuri` for the resources agent), which is added when the
# document lacks it, and named when it is new and the app left it unnamed. Prints nothing; fails with the reason.
tabs='[]'
places='[]'
# A tab this run started, for write_doc: add_tab <space> <space name> <space folder> <space new> <tab> <name>
# <terminal> [<ticket number> <ticket repo>].
add_tab() {
	places=$(jq -c --arg id "$1" --arg name "$2" --arg folder "$3" --argjson new "$4" \
		'if any(.[]; .id == $id) then . else . + [{id: $id, name: $name, folder: $folder, new: $new}] end' <<<"$places")
	tabs=$(jq -c --arg space "$1" --arg tab "$5" --arg name "$6" --arg pane "$(new_id p)" --arg terminal "$7" \
		--arg number "${8:-}" --arg repo "${9:-}" \
		'. + [{space: $space, tab: $tab, name: $name, pane: $pane, terminal: $terminal, number: $number, repo: $repo}]' <<<"$tabs")
}
write_doc() {
	local result status
	for _ in 1 2 3 4 5 6 7 8 9 10; do
		set +e
		result=$(jq -c --argjson places "$places" --argjson tabs "$tabs" --argjson swept "$swept" '
			def tab($t): {id: $t.tab, name: $t.name,
				root: {type: "row", id: $t.tab, children: [{type: "block", id: $t.pane, content: {terminal: $t.terminal}}]}};
			def swept: [.. | .terminal? // empty | strings] as $ts | any($ts[]; . as $x | $swept | index($x));
			{name: "herdr-app", version: .version, value: ((.value // {}) | .spaces = (.spaces // [])
				| .spaces |= map(if has("tabs") then .tabs |= map(select(swept | not)) else . end)
				| reduce $places[] as $p (.;
					(if any(.spaces[]; .id == $p.id) then . else .spaces += [{folder: $p.folder, id: $p.id, name: $p.name, tabs: []}] end)
					| .spaces |= map(if .id != $p.id then . else
							(if $p.new and (.name // "") == "" then .name = $p.name else . end)
							| .tabs = (.tabs // [])
							| reduce ($tabs[] | select(.space == $p.id)) as $t (.;
									if any(.tabs[]; .id == $t.tab) then .tabs |= map(if .id == $t.tab then .name = $t.name else . end)
									else .tabs += [tab($t)] end)
						end)))}' <<<"$doc" | rpc doc.set 2>&1)
		status=$?
		set -e
		((status == 0)) && return 0
		[[ $result == conflict ]] || {
			echo "$result"
			return 1
		}
		doc=$(jq -n '{name: "herdr-app"}' | rpc doc.get) || {
			echo "cannot read it again"
			return 1
		}
	done
	echo "it kept changing"
}

# Ends the run: writes the document when this run changed what it shows, and exits with the run's status. A failed
# write ends every terminal this run started and unclaims its ticket, since a terminal under no named tab would carry
# neither its ticket's name nor its effort's space.
finish() {
	local why t
	swept_pending=false
	if [[ $tabs != '[]' || $swept != '[]' ]] && ! $dry_run; then
		if ! why=$(write_doc); then
			while IFS=$'\t' read -r t number issue_repo; do
				hc kill "$t" >/dev/null 2>&1 || true
				hc rm "$t" >/dev/null 2>&1 || true
				[[ -z $number ]] || gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
			done < <(jq -r '.[] | [.terminal, .number, .repo] | @tsv' <<<"$tabs")
			[[ $tabs == '[]' ]] || why+="; the roles it started are ended and their tickets unclaimed again"
			die "cannot write the herdr-app document: $why"
		fi
	fi
	exit "$failed"
}

# The agents alive and working on this machine, before this run starts any: the resume and the spread count against
# them.
live=$(hc ls --json) || die "cannot count the agents running in herdr-core"
# The orchestrators and the resources agent are outside the caps: they count against neither.
outside=$({ hc ls --json --label karakuri.role=orchestrator && hc ls --json --label karakuri.role=resources; } |
	jq -sc '[.[].terminals[]?.address]') || die "cannot count the agents running in herdr-core"
running=$(jq --argjson out "$outside" '[.terminals[]? | select(.agent == "claude-code" and .state == "live"
	and (.address as $t | $out | index($t) | not))] | length' <<<"$live")
# The own tabs resumed above count as working, whatever they report yet.
working=$(jq --argjson own "$own_up" --argjson out "$outside" '[.terminals[]? | select(.state == "live"
	and .status == "working" and (.address as $t | ($own + $out) | index($t) | not))] | length' <<<"$live")
working=$((working + own_resumed))
afk=0

# The agent a role's command runs: its first word, past `karakuri trust-clone`.
agent_of() {
	local -a words
	read -ra words <<<"$1"
	if [[ ${words[0]##*/} == karakuri && ${words[1]:-} == trust-clone ]]; then
		words=("${words[@]:2}")
	elif [[ ${words[0]##*/} == trust-clone ]]; then
		words=("${words[@]:1}")
	fi
	printf '%s\n' "${words[0]##*/}"
}

# A tab that cannot come back: the label karakuri.stuck=<cause>, which later runs report without trying the tab
# again, with karakuri.stuck.comment=pending, then one comment on its ticket, which removes that second label. A
# comment that fails leaves it: the tab may be finished (its agent exited) or have a silent agent in front, so no
# later run would find it as a recovery shell, but every later run finds the label and posts the comment then. Its
# ticket stays claimed: the lost session may have left work a fresh agent would not know about.
# The resources agent has no ticket: it gets the label alone. An orchestrator's ticket is its effort.
stuck() {
	local t=$1 where=$2 ticket=$3 cause=$4 role=${5:-}
	if $dry_run; then
		echo "$where: cannot come back, $cause${ticket:+: $ticket}"
		return 0
	fi
	if [[ -z $ticket ]]; then
		hc label "$t" "karakuri.stuck=$cause" >/dev/null 2>&1 || true
		echo "$where: cannot come back, $cause"
		return 0
	fi
	hc label "$t" "karakuri.stuck=$cause" karakuri.stuck.comment=pending >/dev/null 2>&1 || true
	if tell "$t" "$where" "$ticket" "$cause" "$role"; then
		if [[ $role == orchestrator ]]; then
			echo "$where: cannot come back, $cause; said so on its effort, $ticket"
		else
			echo "$where: cannot come back, $cause; said so on $ticket, which stays claimed"
		fi
	else
		echo "$where: cannot come back, $cause; its ticket cannot be told yet, the next run tries again: $ticket" >&2
		failed=1
	fi
}

# The comment on the ticket of a tab that cannot come back, and the pending mark off once it is posted.
tell() {
	local t=$1 where=$2 ticket=$3 cause=$4 role=${5:-} body
	[[ $ticket =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)$ ]] || return 1
	if [[ $role == orchestrator ]]; then
		body="karakuri could not bring back the orchestrator of this effort on $(uname -n), $where: $cause. The next \`karakuri fanout\` for this effort starts a new orchestrator; resume this one's session by hand to keep what it knew."
	else
		body="karakuri could not bring back the agent of this ticket's tab on $(uname -n), $where: $cause. The ticket stays assigned. Unassign it and the next refill spreads it to a fresh agent, or resume its session by hand."
	fi
	gh issue comment "${BASH_REMATCH[2]}" -R "${BASH_REMATCH[1]}" --body "$body" >/dev/null || return 1
	hc label "$t" karakuri.stuck.comment= >/dev/null 2>&1 || true
}

# Whether a lost role tab's work still wants its agent, by the kind of role (its ticket, and its role label): the
# resources agent always; an orchestrator while its effort (its ticket here) is open; a ticket's role while the ticket
# is open and assigned to me. Closed or no longer mine, the sweep ends it (a dry run only says so). Another role with
# no ticket has no rule, and is left as it is.
wanted_back() {
	local where=$1 ticket=$2 role=$3
	case $role in
	resources) return 0 ;;
	orchestrator)
		[[ -n $ticket ]] || return 1
		read_ticket "$ticket"
		case $whose in
		open) return 0 ;;
		closed) return 1 ;;
		*)
			echo "$where: left for the next run, cannot read $ticket" >&2
			failed=1
			return 1
			;;
		esac
		;;
	*) ;;
	esac
	[[ -n $ticket ]] || return 1
	read_ticket "$ticket" true
	case $whose in
	mine) return 0 ;;
	closed | theirs) return 1 ;;
	open)
		echo "$where: left for the next run, cannot tell whether $ticket is still assigned to you (gh api user)" >&2
		failed=1
		return 1
		;;
	*)
		echo "$where: left for the next run, cannot read $ticket" >&2
		failed=1
		return 1
		;;
	esac
}

# Brings back the agents of the role tabs that show a recovery shell: every effort's (no argument) or one effort's,
# and the machine's resources agent in either case. A tab comes back when wanted_back says so; hitl, the orchestrator
# and the resources agent without limit, the others while fewer than --max-working agents work, counting those
# resumed here. Each comes back in the terminal it had: the role's own
# command with --resume <session>, exec'ed in the shell's place, so that the tab closes when the agent exits.
# An orchestrator or a resources agent whose resume was typed or tried but has not come up yet, or that a dry run would
# resume, stays in held, by role: the run starts (or announces) no second one beside it.
resumed=0
resumed_outside=0
declare -A held=()
templates=""
resume_tabs() {
	local effort=$1 t rec labels ticket where cause role command agent session cwd kind capped line now outcome i
	for t in "${addresses[@]}"; do
		[[ $t != "${HC_TERMINAL_ID:-}" ]] || continue
		rec=$(hc get "$t" --json 2>/dev/null) || continue
		labels=$(jq -c '.labels // {}' <<<"$rec")
		# A role tab: a terminal karakuri started for a ticket, or for a role alone.
		ticket=$(jq -r '.["karakuri.ticket"] // empty' <<<"$labels")
		role=$(jq -r '.["karakuri.role"] // empty' <<<"$labels")
		[[ -n $ticket || -n $role ]] || continue
		# The machine's resources agent belongs to no effort: every run brings it back.
		[[ -z $effort || $role == resources || $(jq -r '.["karakuri.effort"] // empty' <<<"$labels") == "$effort" ]] ||
			continue
		# An orchestrator's ticket is its effort: it comes back while the effort is open, and is told on it.
		[[ -n $ticket || $role != orchestrator ]] || ticket=$(jq -r '.["karakuri.effort"] // empty' <<<"$labels")
		where=$(where_of "$t")
		cause=$(jq -r '.["karakuri.stuck"] // empty' <<<"$labels")
		if [[ -n $cause ]]; then
			if [[ $(jq -r '.["karakuri.stuck.comment"] // empty' <<<"$labels") != pending ]] || $dry_run; then
				echo "$where: left as it is, it could not come back ($cause)${ticket:+: $ticket}"
			elif tell "$t" "$where" "$ticket" "$cause" "$role"; then
				echo "$where: left as it is, it could not come back ($cause); said so on $ticket now"
			else
				echo "$where: left as it is, it could not come back ($cause); its ticket cannot be told yet: $ticket" >&2
				failed=1
			fi
			continue
		fi
		recovery_shell "$rec" || continue
		wanted_back "$where" "$ticket" "$role" || continue
		# After a restart the template field is empty: the role is karakuri's own label.
		[[ -n $role ]] || role=$(jq -r '.template // empty' <<<"$rec")
		if [[ -z $role ]]; then
			stuck "$t" "$where" "$ticket" "no role recorded (no karakuri.role label)" "$role"
			continue
		fi
		# The role's command as its template has it now: the same launcher, flags and model.
		[[ -n $templates ]] || templates=$(hc templates --json) || {
			templates=""
			echo "$where: left for the next run, cannot read herdr-core's templates" >&2
			failed=1
			continue
		}
		command=$(jq -r --arg role "$role" '[.templates[]? | select(.name == $role) | .command][0] // empty' <<<"$templates")
		if [[ -z $command ]]; then
			stuck "$t" "$where" "$ticket" "no template for its role, $role" "$role"
			continue
		fi
		agent=$(agent_of "$command")
		if [[ $agent != claude ]]; then
			stuck "$t" "$where" "$ticket" "its role, $role, runs $agent, which karakuri cannot resume" "$role"
			continue
		fi
		session=$(jq -r '.["karakuri.claude.session"] // empty' <<<"$labels")
		if [[ ! $session =~ ^[A-Za-z0-9-]+$ ]]; then
			stuck "$t" "$where" "$ticket" "no Claude session recorded (no karakuri.claude.session label)" "$role"
			continue
		fi
		# The folder the agent ran in: gone, the line's cd would fail and leave the shell bare for good.
		cwd=$(jq -r '.cwd // empty' <<<"$rec")
		if [[ -z $cwd || ! -d $cwd ]]; then
			stuck "$t" "$where" "$ticket" "its folder, ${cwd:-unrecorded}, is gone" "$role"
			continue
		fi
		# What it is told, and whether the cap holds it back: hitl, the orchestrator and the resources agent come back
		# without limit.
		kind=afk
		capped=true
		case $role in
		hitl | orchestrator | resources)
			kind=$role
			capped=false
			;;
		*) ;;
		esac
		if $capped && ((working + afk >= max_working)); then
			echo "$where: left for a later run, $((working + afk)) agents working (--max-working $max_working): $ticket"
			continue
		fi
		if $dry_run; then
			echo "$where: would resume $role on its session $session${ticket:+: $ticket}"
			! $capped || afk=$((afk + 1))
			[[ $role != orchestrator && $role != resources ]] || held[$role]=$t
			continue
		fi
		# The shell must be in front before it can take the line: a restarted core starts it after the record.
		for ((i = 0; i < 50; i++)); do
			hc get "$t" --json 2>/dev/null | jq -e '.foreground.pid != null' >/dev/null && break
			sleep 0.2
		done
		line="cd $(printf '%q' "$cwd") && exec $command --resume $session $(printf '%q' "$(message "$kind" "$ticket")")"
		hc label "$t" herdr.seen=0 >/dev/null 2>&1 || true
		outcome=unsent
		if hc send "$t" "$line" >/dev/null 2>&1; then
			outcome=pending
			# Up only once the agent reports a status of its own: one about to exit sits in front for most of a second
			# first. A finished terminal is no recovery shell, so no later run would see it: it is handled now.
			for ((i = 0; i < watch_s * 5; i++)); do
				now=$(hc get "$t" --json 2>/dev/null) || now='{"state": "finished"}'
				if [[ $(jq -r .state <<<"$now") == finished ]]; then
					outcome="exited $(jq -r '.exit_code // "?"' <<<"$now")"
					break
				fi
				if jq -e '.status != null' <<<"$now" >/dev/null; then
					outcome=up
					break
				fi
				sleep 0.2
			done
			if [[ $outcome == pending ]] && ! recovery_shell "$now"; then
				outcome=silent
			fi
		fi
		case $outcome in
		up)
			echo "$where: resumed $role on its session $session${ticket:+: $ticket}"
			resumed=$((resumed + 1))
			if $capped; then
				afk=$((afk + 1))
			else
				[[ $role == hitl ]] || resumed_outside=$((resumed_outside + 1))
			fi
			;;
		exited*)
			stuck "$t" "$where" "$ticket" "its agent exited at once (exit ${outcome#exited }) when resumed on its session $session" "$role"
			;;
		silent)
			stuck "$t" "$where" "$ticket" "its agent, resumed on its session $session, reported nothing for $watch_s s (stopped at a screen?)" "$role"
			;;
		pending)
			echo "$where: still a bare shell $watch_s s after the resume was typed; the next run tries again${ticket:+: $ticket}"
			[[ $role != orchestrator && $role != resources ]] || held[$role]=$t
			;;
		*)
			echo "$where: its shell did not take the resume (hc send failed); the next run tries again${ticket:+: $ticket}"
			[[ $role != orchestrator && $role != resources ]] || held[$role]=$t
			;;
		esac
	done
}

resume_tabs "$effort_url"
if $resume_only; then
	echo "$prog: $((own_resumed + resumed)) agent(s) resumed"
	finish
fi

# The frontier, as docs/agents/issue-tracker.md defines it (native blocking only). A ticket may live in another repo.
subs=$(gh api "repos/$repo/issues/$map_number/sub_issues" --paginate --jq '.[]
  | select(.state == "open" and (.assignees | length) == 0 and (.issue_dependencies_summary.blocked_by // 0) == 0)
  | {number, html_url, title, labels: [.labels[]?.name]} | tojson') || die "cannot read the sub-issues of $effort_url"
frontier=()
[[ -z $subs ]] || mapfile -t frontier <<<"$subs"
[[ -z $limit ]] || frontier=("${frontier[@]:0:limit}")
if ((${#frontier[@]} == 0)); then
	echo "$prog: nothing on the frontier of $effort_url"
	finish
fi

# The effort's space: the one its live terminals are in, while the document still holds it.
space=""
new_space=false
mine=$(hc ls --json --label "karakuri.effort=$effort_url") || die "cannot list the terminals of herdr-core"
while read -r t; do
	[[ -n $t ]] || continue
	id=$(labels_of "$t" | jq -r '.["herdr.space"] // empty')
	[[ -n $id ]] || continue
	name=$(jq -r --arg id "$id" '[(.value.spaces // [])[] | select(.id == $id) | .name][0] // empty' <<<"$doc")
	if [[ -n $name ]] || jq -e --arg id "$id" 'any((.value.spaces // [])[]; .id == $id)' <<<"$doc" >/dev/null; then
		space=$id
		space_name=$name
		break
	fi
done < <(jq -r '.terminals[]?.address' <<<"$mine")
if [[ -z $space ]]; then
	if $refill; then
		echo "$prog: the space of $effort_url is closed; nothing spread"
		finish
	fi
	[[ -n $space_name ]] || die "$effort_url has no space yet: pass --space <name>"
	space=$(jq -r --arg name "$space_name" '[(.value.spaces // [])[] | select(.name == $name) | .id][0] // empty' <<<"$doc")
	if [[ -n $space ]]; then
		theirs=$(hc ls --json --label "herdr.space=$space") || die "cannot list the terminals of herdr-core"
		while read -r t; do
			[[ -n $t ]] || continue
			other=$(labels_of "$t" | jq -r '.["karakuri.effort"] // empty')
			[[ -z $other || $other == "$effort_url" ]] ||
				die "the space $space_name holds the tabs of another effort, $other: pick another name"
		done < <(jq -r '.terminals[]?.address' <<<"$theirs")
	else
		space=$(new_id sp)
		new_space=true
	fi
fi

# Where roles on a repo start: --cwd, else that repo's clone.
folder_of() {
	if [[ -n $cwd ]]; then
		echo "$cwd"
	elif $dry_run; then
		echo "$HOME/git/$1"
	else
		grove clone "$1" | tail -n 1
	fi
}
folder=$(folder_of "$repo") || die "cannot clone $repo"
[[ $dry_run == true || -d $folder ]] || die "no such folder: $folder"

new_note=""
if $new_space; then new_note=", new"; fi
echo "space: ${space_name:-(unnamed)} ($space$new_note)"
echo "folder: $folder"

# The first live agent carrying every label given, if any: a live terminal whose agent reports a status, as
# `karakuri msg` finds its addressees. The bare shell left once an agent exits is not one.
live_agent() {
	local args=() l
	for l in "$@"; do args+=(--label "$l"); done
	hc ls --json "${args[@]}" |
		jq -r '[.terminals[]? | select(.state == "live" and .status != null) | .address][0] // empty'
}

# Starts a role outside the caps in a tab named after it, from its template, in the effort's clone (a clone, so that
# `karakuri trust-clone` takes the agent past its trust dialog): start_outside <role> <space> <space name> <space new>
# <task> [<label>...]. One that does not start, or does not take its task, is ended and reported; the run goes on.
start_outside() {
	local role=$1 sp=$2 sp_name=$3 sp_new=$4 task=$5 tab out terminal why
	shift 5
	if $dry_run; then
		echo "$role: would start it in $sp_name / $role"
		return 0
	fi
	tab=$(new_id tb)
	if ! out=$(hc run --bg --keep --no-parent --json --cwd "$folder" --label "herdr.space=$sp" --label "herdr.tab=$tab" \
		--label herdr.seen=0 --label "karakuri.role=$role" "$@" -- "$role" "$task"); then
		echo "$role: did not start" >&2
		failed=1
		return 0
	fi
	terminal=$(jq -r .address <<<"$out")
	if [[ $(jq -r '.first_message.sent // false' <<<"$out") != true ]]; then
		why=$(jq -r '.first_message.reason // "no reason given"' <<<"$out")
		hc kill "$terminal" >/dev/null 2>&1 || true
		hc rm "$terminal" >/dev/null 2>&1 || true
		echo "$role: did not take its task ($why); ended" >&2
		failed=1
		return 0
	fi
	echo "$role: $sp_name / $role ($terminal), started"
	add_tab "$sp" "$sp_name" "$folder" "$sp_new" "$tab" "$role" "$terminal"
}

# The effort's orchestrator first, then the machine's resources agent, each when none is live and none was resumed
# above without coming up yet: that one may still come up, and the next run types its resume again. The orchestrator's
# task is orchestrator_task's.
found=$(live_agent karakuri.role=orchestrator "karakuri.effort=$effort_url") || die "cannot list the terminals of herdr-core"
if [[ -n $found ]]; then
	echo "orchestrator: $(where_of "$found"), live"
elif [[ -n ${held[orchestrator]:-} ]]; then
	if $dry_run; then
		echo "orchestrator: $(where_of "${held[orchestrator]}"), would be resumed; none started"
	else
		echo "orchestrator: $(where_of "${held[orchestrator]}"), resumed, not up yet"
	fi
else
	task=$(orchestrator_task)
	run_labels=(--label "karakuri.effort=$effort_url")
	[[ -z $prompt ]] || run_labels+=(--label "karakuri.prompt=$prompt")
	start_outside orchestrator "$space" "${space_name:-(unnamed)}" "$new_space" "$task" "${run_labels[@]}"
fi
found=$(live_agent karakuri.role=resources) || die "cannot list the terminals of herdr-core"
if [[ -n $found ]]; then
	echo "resources: $(where_of "$found"), live"
elif [[ -n ${held[resources]:-} ]]; then
	if $dry_run; then
		echo "resources: $(where_of "${held[resources]}"), would be resumed; none started"
	else
		echo "resources: $(where_of "${held[resources]}"), resumed, not up yet"
	fi
else
	# The space karakuri, made when the document has none.
	kspace=$(jq -r '[(.value.spaces // [])[] | select(.name == "karakuri") | .id][0] // empty' <<<"$doc")
	knew=false
	[[ -n $kspace ]] || {
		kspace=$(new_id sp)
		knew=true
	}
	start_outside resources "$kspace" karakuri "$knew" "$resources_task"
fi

# Room under --max-agents: every live Claude Code session in any herdr space counts against it, idle (done) ones too,
# and so do the agents this run resumed. The cap on working agents counts every terminal whose agent reports working,
# whoever started it, and the researchers and implementers this run resumed. The orchestrators and the resources
# agent count against neither.
running=$((running + resumed - resumed_outside))
room=$((max_agents - running))
((room > 0)) || room=0
echo "agents: $running alive, at most $max_agents, room for $room"
echo "working: $((working + afk)), researcher and implementer start while fewer than $max_working"
if ((room == 0)); then
	echo "$prog: no room for another agent (--max-agents $max_agents); nothing opened"
	finish
fi

started=0
for line in "${frontier[@]}"; do
	number=$(jq -r .number <<<"$line")
	url=$(jq -r .html_url <<<"$line")
	[[ $url =~ ^https://github\.com/([^/]+/[^/]+)/issues/[0-9]+$ ]] || {
		echo "not an issue: $url, skipped" >&2
		failed=1
		continue
	}
	# A ticket in another repo is claimed there, its role starts in that repo's clone, and its tab says which repo.
	issue_repo=${BASH_REMATCH[1]}
	prefix="#$number"
	[[ $issue_repo == "$repo" ]] || prefix="${issue_repo#*/}#$number"
	name=$(tab_name "$prefix" "$(jq -r '.title // ""' <<<"$line")")
	labels=$(jq -c .labels <<<"$line")
	role=$(role_of "$labels")
	if [[ -z $role ]]; then
		echo "$name: not spread, no role for its labels ($(jq -r 'if . == [] then "none" else join(", ") end' <<<"$labels")): $url"
		continue
	fi
	if [[ $role != hitl ]] && ((working + afk >= max_working)); then
		echo "$name: not spread, $((working + afk)) agents working (--max-working $max_working): $url"
		continue
	fi
	if ((started >= room)); then
		echo "$name: not spread, no room for another agent (--max-agents $max_agents): $url"
		continue
	fi
	issue_folder=$folder
	if [[ $issue_repo != "$repo" ]]; then
		if ! issue_folder=$(folder_of "$issue_repo") || [[ $dry_run == false && ! -d $issue_folder ]]; then
			echo "$name: no clone of $issue_repo, skipped" >&2
			failed=1
			continue
		fi
	fi
	text=$(task_of "$number" "$url")
	if $dry_run; then
		where=""
		[[ $issue_folder == "$folder" ]] || where=" in $issue_folder"
		printf '%s: would claim %s and start %s%s: %q\n' "$name" "$url" "$role" "$where" "$text"
		started=$((started + 1))
		[[ $role == hitl ]] || afk=$((afk + 1))
		continue
	fi
	# The frontier may be minutes old by now: the ticket must still be open, unclaimed and unblocked.
	if ! now=$(gh api "repos/$issue_repo/issues/$number"); then
		echo "$name: cannot read $url again, skipped" >&2
		failed=1
		continue
	fi
	gone=$(jq -r 'if .state != "open" then "closed" elif (.assignees | length) > 0 then "claimed"
		elif (.issue_dependencies_summary.blocked_by // 0) > 0 then "blocked" else "" end' <<<"$now")
	if [[ -n $gone ]]; then
		echo "$name: not spread, $gone meanwhile: $url"
		continue
	fi
	gh issue edit "$number" -R "$issue_repo" --add-assignee @me >/dev/null || {
		echo "$name: cannot claim $url, skipped" >&2
		failed=1
		continue
	}
	tab=$(new_id tb)
	run_labels=(--label "herdr.space=$space" --label "herdr.tab=$tab" --label herdr.seen=0
		--label "karakuri.effort=$effort_url" --label "karakuri.ticket=$url" --label "karakuri.role=$role")
	[[ -z $prompt ]] || run_labels+=(--label "karakuri.prompt=$prompt")
	if ! out=$(hc run --bg --keep --no-parent --json --cwd "$issue_folder" "${run_labels[@]}" -- "$role" "$text"); then
		echo "$name: $role did not start; $url is unclaimed again" >&2
		gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
		failed=1
		continue
	fi
	terminal=$(jq -r .address <<<"$out")
	# A role that did not take its task (stuck at a dialog, say) is ended, so the ticket goes back to the frontier.
	if [[ $(jq -r '.first_message.sent // false' <<<"$out") != true ]]; then
		why=$(jq -r '.first_message.reason // "no reason given"' <<<"$out")
		hc kill "$terminal" >/dev/null 2>&1 || true
		hc rm "$terminal" >/dev/null 2>&1 || true
		gh issue edit "$number" -R "$issue_repo" --remove-assignee @me >/dev/null || true
		echo "$name: $role did not take its task ($why); ended, and $url is unclaimed again" >&2
		failed=1
		continue
	fi
	echo "$name: $role in $terminal, $url"
	started=$((started + 1))
	[[ $role == hitl ]] || afk=$((afk + 1))
	add_tab "$space" "$space_name" "$folder" "$new_space" "$tab" "$name" "$terminal" "$number" "$issue_repo"
done
finish
