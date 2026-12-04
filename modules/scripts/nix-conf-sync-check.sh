#!/usr/bin/env bash
# Is the nix-conf checkout in sync with origin, and is the running system
# built from it? Shared by every host: never edit/rebuild on a stale checkout,
# never leave unpushed work stranded on one machine.
#
#   status  (default) full report, fetches in the foreground if stale
#   shell   for shell init: silent when fine, else one line (repeated only
#           when it changes or every 30 min); never blocks on the network
#           (a stale fetch runs detached in the background)
#   notify  for the systemd timer: fetches, then a desktop notification only
#           when the state changed since the last one
set -euo pipefail

REPO="${NIX_CONF_REPO:-$HOME/nix-conf}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nix-conf-sync-check"
STAMP="$CACHE_DIR/last-fetch"        # "<epoch> ok|fail"
NOTIFIED="$CACHE_DIR/last-notified"  # state key of the last notification
SHOWN="$CACHE_DIR/last-shown"        # "<epoch>\n<line>" last printed by shell mode
LOCK="$CACHE_DIR/lock"               # serialises fetch + fast-forward
SHELL_REPEAT=1800 # shell mode repeats an unchanged line at most this often
FETCH_OK_INTERVAL=900
FETCH_FAIL_BACKOFF=120
DIRTY_LIST_MAX=10

usage() {
  cat <<EOF
usage: nix-conf-sync-check [status|shell|notify|fetch]

  status   full report of $REPO (default); fetches first if stale
  shell    one line only when something needs attention (shell init)
  notify   desktop notification when the state changed (systemd timer)
  fetch    fetch the upstream remote now (used for the background fetch)

Repo: \$NIX_CONF_REPO (default ~/nix-conf). Cache: \$XDG_CACHE_HOME/nix-conf-sync-check.
EOF
}

MODE="${1:-status}"
case "$MODE" in
  status | shell | notify | fetch) ;;
  -h | --help | help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac

# Shell init must never fail, print errors or hang the prompt: whatever
# happens, exit 0 with no stderr. The background fetch is just as quiet.
if [ "$MODE" = shell ] || [ "$MODE" = fetch ]; then
  exec 2>/dev/null
  trap 'exit 0' EXIT
fi

export GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=5"
export GIT_OPTIONAL_LOCKS=0 # status must not fight a concurrent fetch

if [ ! -e "$REPO/.git" ] || ! git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  [ "$MODE" = status ] && echo "nix-conf: no git repository at $REPO"
  exit 0
fi
cd "$REPO"
mkdir -p "$CACHE_DIR"

now=$(date +%s)

plural() { # 3 commit -> "3 commits"
  if [ "$1" -eq 1 ]; then echo "$1 $2"; else echo "$1 ${2}s"; fi
}

# --- fetch -------------------------------------------------------------------

branch=$(git symbolic-ref --quiet --short HEAD || true)
upstream=""
if [ -n "$branch" ]; then
  upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)
fi
remote="origin"
if [ -n "$branch" ]; then
  remote=$(git config "branch.$branch.remote" || echo origin)
fi
[ "$remote" = "." ] && remote="origin"

stamp_time=0
stamp_result=none
if [ -f "$STAMP" ]; then
  read -r stamp_time stamp_result <"$STAMP" || true
  [[ "$stamp_time" =~ ^[0-9]+$ ]] || stamp_time=0
  [ -n "$stamp_result" ] || stamp_result=ok # old stamps held only the time
fi

fetch_due() {
  local wait=$FETCH_OK_INTERVAL
  [ "$stamp_result" = fail ] && wait=$FETCH_FAIL_BACKOFF
  [ $((now - stamp_time)) -ge "$wait" ]
}

# Bounded fetch: BatchMode + ConnectTimeout stop ssh from prompting or
# hanging, timeout kills the whole group if it still stalls. A failure is
# stamped too, so being offline costs one attempt per back-off period.
run_fetch() {
  local result=fail
  if timeout -k 2 10 git fetch --quiet "$remote" >/dev/null 2>&1; then
    result=ok
  fi
  now=$(date +%s)
  echo "$now $result" >"$STAMP"
  stamp_time=$now
  stamp_result=$result
}

# Fetch and fast-forward share one lock so two instances never race on refs.
lock() { # $1: seconds to wait, 0 = do not wait
  exec 9>"$LOCK"
  if [ "$1" -eq 0 ]; then flock -n 9; else flock -w "$1" 9; fi
}

if [ "$MODE" = fetch ]; then
  lock 0 || exit 0
  run_fetch
  exit 0
fi

fetch_note=""
if fetch_due; then
  if [ "$MODE" = shell ]; then
    # Fully detached: own session, no tty, no inherited lock fd, so the
    # prompt never waits for it and fish prints no job-control noise.
    setsid -f "$BASH" "$0" fetch </dev/null >/dev/null 2>&1 9>&- || true
  elif lock 15; then
    run_fetch
    [ "$stamp_result" = ok ] || fetch_note="fetch from $remote failed (offline?); remote state may be out of date"
    exec 9>&-
  else
    fetch_note="another check holds the lock; skipped fetch"
  fi
fi

# --- local state ---------------------------------------------------------------

git_dir=$(git rev-parse --git-dir)
midop=""
if [ -d "$git_dir/rebase-merge" ] || [ -d "$git_dir/rebase-apply" ]; then
  midop="rebase"
  # A rebase detaches HEAD; name the branch being rebased instead.
  onto=$(cat "$git_dir/rebase-merge/head-name" "$git_dir/rebase-apply/head-name" 2>/dev/null || true)
  onto=${onto#refs/heads/}
  [ -n "$onto" ] && [ "$onto" != detached ] && midop="rebase of $onto"
elif [ -f "$git_dir/MERGE_HEAD" ]; then
  midop="merge"
elif [ -f "$git_dir/CHERRY_PICK_HEAD" ]; then
  midop="cherry-pick"
elif [ -f "$git_dir/REVERT_HEAD" ]; then
  midop="revert"
fi

head_rev=$(git rev-parse --verify --quiet HEAD || true)

dirty_raw=$(git status --porcelain --untracked-files=normal || true)
dirty_files=()
if [ -n "$dirty_raw" ]; then
  mapfile -t dirty_files <<<"$dirty_raw"
fi
dirty=${#dirty_files[@]}

ahead=0
behind=0
if [ -n "$upstream" ] && [ -n "$head_rev" ]; then
  read -r ahead behind < <(git rev-list --left-right --count 'HEAD...@{u}' || echo "0 0")
fi

# Auto fast-forward: on a branch, nothing local to lose, no operation in
# progress. Local-only, so shell mode does it too (but never waits for the lock).
pulled=""
ff_skipped=0
if [ -n "$upstream" ] && [ -z "$midop" ] && [ "$behind" -gt 0 ] &&
  [ "$ahead" -eq 0 ] && [ "$dirty" -eq 0 ]; then
  lock_wait=15
  [ "$MODE" = shell ] && lock_wait=0
  if lock "$lock_wait"; then
    old=$head_rev
    if git merge --ff-only --quiet '@{u}' >/dev/null 2>&1; then
      head_rev=$(git rev-parse HEAD)
      pulled="pulled $(plural "$behind" commit) (${old:0:7}..${head_rev:0:7})"
      behind=0
    else
      ff_skipped=1
    fi
    exec 9>&-
  else
    ff_skipped=1
  fi
fi

# --- deployed system vs HEAD ------------------------------------------------------

deployed_raw=""
if command -v nixos-version >/dev/null 2>&1; then
  deployed_raw=$(nixos-version --configuration-revision 2>/dev/null || true)
fi
deployed_dirty=0
deployed_rev=""
if [[ "$deployed_raw" =~ ^([0-9a-f]{7,40})(-dirty)?$ ]]; then
  deployed_rev=${BASH_REMATCH[1]}
  [ -n "${BASH_REMATCH[2]}" ] && deployed_dirty=1
fi

# deploy_state: unknown | current | behind | ahead | foreign | missing
deploy_state=unknown
deploy_n=0
if [ -n "$deployed_rev" ] && [ -n "$head_rev" ]; then
  if ! full=$(git rev-parse --verify --quiet "$deployed_rev^{commit}"); then
    deploy_state=missing
  elif [ "$full" = "$head_rev" ]; then
    deploy_state=current
  elif git merge-base --is-ancestor "$full" HEAD; then
    deploy_state=behind
    deploy_n=$(git rev-list --count "$full..HEAD")
  elif git merge-base --is-ancestor HEAD "$full"; then
    deploy_state=ahead
    deploy_n=$(git rev-list --count "HEAD..$full")
  else
    deploy_state=foreign
  fi
fi

# --- summarise ----------------------------------------------------------------------

parts=() # what is wrong, one short phrase each
hints=() # what to do, in order
keys=()  # change-detection key for notify (categories, not counts)

if [ -z "$branch" ] && [ "${midop%% *}" = rebase ]; then
  : # reported below as the rebase in progress
elif [ -z "$branch" ]; then
  parts+=("detached HEAD at ${head_rev:0:7}")
  hints+=("git switch <branch>")
  keys+=(detached)
elif [ -z "$upstream" ]; then
  parts+=("branch $branch has no upstream")
  hints+=("git push -u $remote $branch")
  keys+=(no-upstream)
fi

if [ -n "$midop" ]; then
  parts+=("$midop in progress")
  keys+=("${midop%% *}")
fi

[ -n "$pulled" ] && parts+=("$pulled")

if [ "$ahead" -gt 0 ] && [ "$behind" -gt 0 ]; then
  parts+=("diverged: $ahead unpushed, $behind behind")
  [ "$dirty" -gt 0 ] && parts+=("$(plural "$dirty" file) dirty")
  [ "$dirty" -gt 0 ] && hints+=("commit or stash")
  hints+=("git pull --rebase" "git push")
  keys+=(diverged)
  [ "$dirty" -gt 0 ] && keys+=(dirty)
else
  if [ "$ahead" -gt 0 ]; then
    parts+=("$ahead unpushed")
    keys+=(ahead)
  fi
  if [ "$behind" -gt 0 ]; then
    parts+=("$behind behind")
    keys+=(behind)
  fi
  if [ "$dirty" -gt 0 ]; then
    parts+=("$(plural "$dirty" file) dirty")
    keys+=(dirty)
  fi
  if [ "$behind" -gt 0 ]; then
    if [ "$dirty" -gt 0 ]; then
      hints+=("commit or stash" "git pull")
    elif [ -z "$midop" ]; then
      hints+=("git pull")
    fi
  fi
  if [ "$ahead" -gt 0 ]; then
    hints+=("git push")
  elif [ "$dirty" -gt 0 ] && [ "$behind" -eq 0 ] && [ -z "$midop" ]; then
    hints+=("commit and push")
  fi
fi

# Mid-operation, the git hints above would only confuse: finish it first.
[ -n "$midop" ] && hints=("finish or abort the ${midop%% *}")

# A system built from a dirty tree (rebuild first, commit after) cannot be
# compared: its recorded commit is the one *before* the changes it contains,
# so it would always look behind. Only `status` mentions it; no nagging.
if [ "$deployed_dirty" -eq 0 ]; then
  case "$deploy_state" in
    behind)
      parts+=("running system is $(plural "$deploy_n" commit) behind HEAD")
      keys+=(rebuild)
      ;;
    ahead)
      parts+=("running system is $(plural "$deploy_n" commit) ahead of HEAD")
      hints+=("git merge ${deployed_rev:0:7}, or rebuild to roll back")
      keys+=(system-ahead)
      ;;
    foreign)
      parts+=("running system built from ${deployed_rev:0:7}, not in HEAD's history")
      keys+=(rebuild)
      ;;
    missing)
      parts+=("running system built from unknown commit ${deployed_rev:0:7}")
      keys+=(rebuild)
      ;;
  esac
fi
if [ -n "$pulled" ] || [[ " ${keys[*]} " == *" rebuild "* ]]; then
  hints+=("rebuild")
fi

join() { # $1: separator, rest: items
  local sep=$1 out="" item
  shift
  for item in "$@"; do out+="${out:+$sep}$item"; done
  printf '%s' "$out"
}

summary=""
if [ "${#parts[@]}" -gt 0 ]; then
  summary=$(join ", " "${parts[@]}")
  [ "${#hints[@]}" -gt 0 ] && summary+=" -> $(join ", then " "${hints[@]}")"
fi

# --- output ---------------------------------------------------------------------------

age() { # seconds -> "5m ago"
  local s=$1
  if [ "$s" -lt 60 ]; then echo "${s}s ago"
  elif [ "$s" -lt 3600 ]; then echo "$((s / 60))m ago"
  elif [ "$s" -lt 86400 ]; then echo "$((s / 3600))h ago"
  else echo "$((s / 86400))d ago"
  fi
}

case "$MODE" in
  shell)
    # Not in every new terminal/pane: only when the line changed, or again
    # after SHELL_REPEAT. Back in sync forgets it, so a new problem shows at once.
    if [ -z "$summary" ]; then
      rm -f "$SHOWN"
      exit 0
    fi
    shown_time=0
    shown_summary=""
    if [ -f "$SHOWN" ]; then
      { read -r shown_time && read -r shown_summary; } <"$SHOWN" || true
      [[ "$shown_time" =~ ^[0-9]+$ ]] || shown_time=0
    fi
    if [ "$summary" != "$shown_summary" ] || [ $((now - shown_time)) -ge "$SHELL_REPEAT" ]; then
      echo "nix-conf: $summary"
      printf '%s\n%s\n' "$now" "$summary" >"$SHOWN" || true
    fi
    exit 0
    ;;

  notify)
    key=$(join "," "${keys[@]+"${keys[@]}"}")
    [ -n "$key" ] || key=ok
    last=""
    [ -f "$NOTIFIED" ] && last=$(cat "$NOTIFIED")
    [ -n "$last" ] || last=ok # first run: only problems are news
    body=""
    urgency=normal
    if [ -n "$pulled" ] || [ "$key" != "$last" ]; then
      if [ -n "$summary" ]; then
        body=$summary
      else
        body="back in sync"
        urgency=low
      fi
    fi
    if [ -n "$body" ]; then
      command -v notify-send >/dev/null 2>&1 || exit 0
      # Not recorded on failure, so the next timer run tries again.
      notify-send -a nix-conf -u "$urgency" "nix-conf" "$body" || exit 0
    fi
    echo "$key" >"$NOTIFIED"
    exit 0
    ;;
esac

# status
echo "nix-conf: $REPO"
if [ -n "$branch" ]; then
  echo "  branch:   $branch -> ${upstream:-(no upstream)}"
else
  echo "  branch:   (detached HEAD at ${head_rev:0:7})"
fi
[ -n "$midop" ] && echo "  state:    $midop in progress"
if [ -n "$upstream" ]; then
  diverged=""
  [ "$ahead" -gt 0 ] && [ "$behind" -gt 0 ] && diverged=" (diverged)"
  echo "  commits:  $ahead ahead (unpushed), $behind behind$diverged"
fi
[ -n "$pulled" ] && echo "  pulled:   ${pulled#pulled }"
[ "$ff_skipped" -eq 1 ] && echo "  note:     fast-forward skipped (locked or failed)"
if [ "$dirty" -eq 0 ]; then
  echo "  worktree: clean"
else
  echo "  worktree: $(plural "$dirty" file) dirty"
  for f in "${dirty_files[@]:0:$DIRTY_LIST_MAX}"; do
    echo "              $f"
  done
  [ "$dirty" -gt "$DIRTY_LIST_MAX" ] && echo "              ... and $((dirty - DIRTY_LIST_MAX)) more"
fi
if [ "$stamp_time" -eq 0 ]; then
  echo "  fetched:  never"
elif [ "$stamp_result" = fail ]; then
  echo "  fetched:  last attempt $(age $((now - stamp_time))) failed, retrying after ${FETCH_FAIL_BACKOFF}s"
else
  echo "  fetched:  $(age $((now - stamp_time)))"
fi
[ -n "$fetch_note" ] && echo "  note:     $fetch_note"
case "$deploy_state" in
  unknown)
    if [ -n "$deployed_raw" ] && [ -z "$deployed_rev" ]; then
      echo "  system:   unknown revision ($deployed_raw)"
    else
      echo "  system:   unknown revision (no system.configurationRevision)"
    fi
    ;;
  current) echo "  system:   built from HEAD (${head_rev:0:7})" ;;
  behind) echo "  system:   built from ${deployed_rev:0:7}, $(plural "$deploy_n" commit) behind HEAD (${head_rev:0:7})" ;;
  ahead) echo "  system:   built from ${deployed_rev:0:7}, $(plural "$deploy_n" commit) ahead of HEAD (${head_rev:0:7})" ;;
  foreign) echo "  system:   built from ${deployed_rev:0:7}, not in HEAD's history" ;;
  missing) echo "  system:   built from ${deployed_rev:0:7}, a commit not in this repo" ;;
esac
[ "$deploy_state" != unknown ] && [ "$deployed_dirty" -eq 1 ] && echo "            (plus uncommitted changes at build time, so not compared)"
if [ -n "$summary" ]; then
  if [ "${#hints[@]}" -gt 0 ]; then
    echo "  next:     $(join ", then " "${hints[@]}")"
  else
    echo "  next:     look at the state above"
  fi
else
  echo "  next:     nothing, in sync"
fi
