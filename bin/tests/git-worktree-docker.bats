#!/usr/bin/env bats
#
# Tests for bin/git-worktree-docker
#

bats_require_minimum_version 1.5.0

load test_helper

SCRIPT="$BIN_DIR/git-worktree-docker"

# The fixture worktree whose folder name differs from its branch
# (PRT-3038-cost-code-events)
FOLDER="prt-3038-record-webhooks"

setup() {
  setup_repo_with_worktrees
  _use_checkout_template
  _add_docker_dir
  cd "$REPO/.worktrees/$FOLDER"
}

# init reads its template from ~/.dotfiles: point that at the checkout under
# test, so the suite needs no installed dotfiles and never reads stale ones
_use_checkout_template() {
  export HOME="$TEST_ROOT/home"
  mkdir -p "$HOME/.dotfiles"
  ln -s "$BIN_DIR/../templates" "$HOME/.dotfiles/templates"
}

# A docker dir holding the repo as a subfolder, as the compose project expects
_add_docker_dir() {
  DOCKER_DIR="$TEST_ROOT/docker"
  mkdir -p "$DOCKER_DIR"
  ln -s "$REPO" "$DOCKER_DIR/crew-api"
  git -C "$REPO" config worktree.dockerDir "$DOCKER_DIR"
}

_env_file() { cat "$DOCKER_DIR/.env.$1"; }

_env_value() {
  sed -n "s/^$2=//p" "$DOCKER_DIR/.env.$1"
}

@test "init writes an env file that points at the worktree's folder, not its branch" {
  run --separate-stderr "$SCRIPT" init
  [ "$(_env_file "$FOLDER")" = "CREW_API_MOUNT_PATH=./crew-api/.worktrees/$FOLDER
CREW_API_GIT_DIR=/opt/crew-api.git/worktrees/$FOLDER
CREW_API_GIT_FILE=./crew-api/.worktrees/$FOLDER/.git.docker" ]
}

@test "init writes .git.docker into the worktree's folder, pointing at its git dir" {
  run --separate-stderr "$SCRIPT" init
  [ "$(cat "$REPO/.worktrees/$FOLDER/.git.docker")" = "gitdir: /opt/crew-api.git/worktrees/$FOLDER" ]
}

@test "init mounts a folder named with capitals by its exact name" {
  _add_worktree "prt-5100-lowercase-branch" "PRT-5100-Mixed-Case"
  cd "$REPO/.worktrees/PRT-5100-Mixed-Case"
  run --separate-stderr "$SCRIPT" init
  [ "$(_env_value prt-5100-mixed-case CREW_API_MOUNT_PATH)" = "./crew-api/.worktrees/PRT-5100-Mixed-Case" ]
}

# wt-create puts a branch like feature/login at .worktrees/feature/login
@test "init mounts a worktree for a branch with a slash at its full path" {
  _add_worktree "feature/login" "feature/login"
  cd "$REPO/.worktrees/feature/login"
  run --separate-stderr "$SCRIPT" init
  [ "$(_env_value feature-login CREW_API_MOUNT_PATH)" = "./crew-api/.worktrees/feature/login" ]
}

# git keeps a moved worktree's git dir under its old name
@test "init points the container at the worktree's git dir after the worktree was moved" {
  git -C "$REPO" worktree move "$REPO/.worktrees/prt-4100-invoice-export" "$REPO/.worktrees/prt-4100-moved"
  cd "$REPO/.worktrees/prt-4100-moved"
  run --separate-stderr "$SCRIPT" init
  [ "$(_env_value prt-4100-moved CREW_API_GIT_DIR)" = "/opt/crew-api.git/worktrees/prt-4100-invoice-export" ]
}

# What a project's post-create hook sees when `git wt-create` ran inside
# another worktree: that worktree's GIT_DIR, exported by the `!` alias
@test "init points at its own git dir when GIT_DIR names another worktree" {
  cd "$REPO/.worktrees/prt-4100-invoice-export"
  GIT_DIR="$REPO/.git/worktrees/$FOLDER" run --separate-stderr "$SCRIPT" init
  [ "$(_env_value prt-4100-invoice-export CREW_API_GIT_DIR)" = "/opt/crew-api.git/worktrees/prt-4100-invoice-export" ]
}
