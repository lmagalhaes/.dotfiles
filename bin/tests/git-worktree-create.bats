#!/usr/bin/env bats
#
# Tests for bin/git-worktree-create
#

bats_require_minimum_version 1.5.0

load test_helper

NEW_BRANCH="prt-5000-new-work"

setup() {
  setup_repo_with_worktrees
  _add_post_create_hook
  PATH="$BIN_DIR:$PATH"
}

# A post-create hook that moves into the new worktree, as project hooks do,
# and records the branch its git commands see and the index file it inherits
_add_post_create_hook() {
  HOOK_LOG="$TEST_ROOT/hook-branch"
  mkdir -p "$REPO/.worktree-hooks"
  cat > "$REPO/.worktree-hooks/post-create" <<EOF
cd "\$WORKTREE_DIR"
git rev-parse --abbrev-ref HEAD > "$HOOK_LOG"
echo "\${GIT_INDEX_FILE-unset}" > "$HOOK_LOG.index"
EOF
  chmod +x "$REPO/.worktree-hooks/post-create"
}

# Runs the script the way `git wt-create` does: as a `!` alias naming it on
# PATH, which exports GIT_DIR for the worktree it was run from
_run_as_git_alias() {
  run --separate-stderr git -c "alias.wt-create=!git-worktree-create" wt-create "$@"
}

_hook_branch() { cat "$HOOK_LOG"; }

# A bare origin whose main is one commit ahead of the local main, so creating
# a branch first fast-forwards main
_add_origin_ahead_of_main() {
  local origin="$TEST_ROOT/origin.git"
  git init -q --bare -b main "$origin"
  git -C "$REPO" remote add origin "$origin"
  LOCAL_MAIN=$(git -C "$REPO" rev-parse main)
  ORIGIN_MAIN=$(git -C "$REPO" commit-tree -p main -m "upstream change" "main^{tree}")
  git -C "$REPO" push -q origin "$ORIGIN_MAIN:refs/heads/main"
}

@test "run from the main checkout, the post-create hook's git sees the new worktree" {
  cd "$REPO"
  _run_as_git_alias "$NEW_BRANCH"
  [ "$(_hook_branch)" = "$NEW_BRANCH" ]
}

@test "run inside another worktree, the post-create hook's git sees the new worktree" {
  cd "$REPO/.worktrees/prt-3038-record-webhooks"
  _run_as_git_alias "$NEW_BRANCH"
  [ "$(_hook_branch)" = "$NEW_BRANCH" ]
}

# `git --git-dir=... --work-tree=...` still starts the alias in the caller's
# directory, which here belongs to another repository
@test "refuses a GIT_DIR for another repository" {
  local other="$TEST_ROOT/other"
  git init -q -b main "$other"
  git -C "$other" -c user.name=Other -c user.email=other@example.com commit -q --allow-empty -m "initial commit"
  cd "$REPO"
  run --separate-stderr git -c "alias.wt-create=!git-worktree-create" --git-dir="$other/.git" --work-tree="$other" wt-create "$NEW_BRANCH"
  [ "$status" -eq 1 ] && [[ "$stderr" == *"GIT_DIR names another repository"* ]]
}

# Its git dir shares a parent folder with the caller's own .git
@test "refuses a GIT_DIR for a repository whose git dir sits beside this one's" {
  local other="$TEST_ROOT/other"
  git init -q -b main --separate-git-dir="$REPO/other.git" "$other"
  git -C "$other" -c user.name=Other -c user.email=other@example.com commit -q --allow-empty -m "initial commit"
  cd "$REPO"
  run --separate-stderr git -c "alias.wt-create=!git-worktree-create" --git-dir="$REPO/other.git" --work-tree="$other" wt-create "$NEW_BRANCH"
  [ "$status" -eq 1 ] && [[ "$stderr" == *"GIT_DIR names another repository"* ]]
}

# macOS volumes are case-insensitive by default, so .GIT is this repo's .git
@test "accepts a GIT_DIR naming this repository with other capitals" {
  [ -d "$REPO/.GIT" ] || skip "needs a case-insensitive filesystem"
  cd "$REPO"
  run --separate-stderr git -c "alias.wt-create=!git-worktree-create" --git-dir="$REPO/.GIT" --work-tree="$REPO" wt-create "$NEW_BRANCH"
  [ -n "$(git -C "$REPO" branch --list "$NEW_BRANCH")" ]
}

# A git hook passes GIT_INDEX_FILE, which would point git at the caller's index
@test "runs the post-create hook without the GIT_INDEX_FILE a git hook passes" {
  cd "$REPO"
  GIT_INDEX_FILE="$REPO/.git/index" _run_as_git_alias "$NEW_BRANCH"
  [ "$(cat "$HOOK_LOG.index")" = "unset" ]
}

@test "run inside another worktree, brings main up to date with origin" {
  _add_origin_ahead_of_main
  cd "$REPO/.worktrees/prt-3038-record-webhooks"
  _run_as_git_alias "$NEW_BRANCH"
  [ "$(git -C "$REPO" rev-parse main)" = "$ORIGIN_MAIN" ]
}

@test "run inside another worktree, leaves that worktree's branch where it was" {
  _add_origin_ahead_of_main
  cd "$REPO/.worktrees/prt-3038-record-webhooks"
  _run_as_git_alias "$NEW_BRANCH"
  [ "$(git -C "$REPO" rev-parse PRT-3038-cost-code-events)" = "$LOCAL_MAIN" ]
}
