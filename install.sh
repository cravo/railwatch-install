#!/usr/bin/env bash
# RailWatch public bootstrap. Only this file belongs in the public repository.
# Keep the invocation last so an incomplete download cannot start installation.
set +x
set -euo pipefail

fail() { printf 'RailWatch: %s\n' "$*" >&2; exit 1; }

require_package() {
  local answer
  command -v "$1" >/dev/null && return
  command -v apt-get >/dev/null || fail "Install $1, then rerun this command."
  read -r -p "Install $1 using apt? [y/N] " answer || exit 1
  [[ $answer == [yY] ]] || fail "$1 is required."
  local -a root=()
  if (( EUID )); then root=(sudo); fi
  "${root[@]}" apt-get update
  "${root[@]}" apt-get install -y "$1"
}

railwatch_install() {
  exec </dev/tty || fail 'Open an interactive terminal. For SSH, allocate a terminal with ssh -t.'
  umask 077
  local url=https://github.com/cravo/railwatch.git ssh=git@github.com:cravo/railwatch.git
  local dir method answer remote
  local -a client=(git)
  printf '\nRailWatch  /  Setup for Ubuntu and WSL 2\n\n'
  read -r -p "Installation directory [$HOME/railwatch]: " dir || exit 1
  dir=${dir:-"$HOME/railwatch"}
  if [[ $dir == \~/* ]]; then dir="$HOME/${dir:2}"; fi
  [[ $dir == /* && $dir != / && ! -L $dir ]] || fail 'Use an absolute path to a directory you control.'
  require_package git
  if [[ -e $dir && ! -d $dir/.git ]]; then
    [[ -d $dir && -z $(ls -A -- "$dir") ]] || fail 'Choose an empty directory or a RailWatch checkout.'
  fi
  if [[ -d $dir/.git ]]; then
    [[ -O $dir && -O $dir/.git ]] || fail 'Run as the checkout owner.'
    remote=$(git -C "$dir" config --get remote.origin.url) || fail 'Missing Git origin.'
    [[ $remote == "$url" || $remote == "$ssh" ]] || fail 'Different origin. Choose another directory.'
    [[ $(git -C "$dir" branch --show-current) == main && -z $(git -C "$dir" status --porcelain) ]] ||
      fail 'Commit or move local changes and switch to main first. No changes made.'
    read -r -p 'Update this checkout from private GitHub and run setup? [Y/n] ' answer || exit 1
    [[ $answer == [nN] ]] && exit 0
    url=$remote
  fi
  printf '\nPrivate project: github.com/cravo/railwatch\n'
  if [[ $url != "$ssh" ]] && ! GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git ls-remote --exit-code "$url" refs/heads/main >/dev/null 2>&1; then
    if grep -qi microsoft /proc/sys/kernel/osrelease && command -v git.exe >/dev/null &&
       GIT_TERMINAL_PROMPT=0 GCM_INTERACTIVE=never git -c credential.helper= -c 'credential.helper=!git.exe credential-manager' ls-remote --exit-code "$url" refs/heads/main >/dev/null 2>&1; then
      client=(git -c credential.helper= -c 'credential.helper=!git.exe credential-manager')
    else
      client=()
    fi
  fi
  if (( ! ${#client[@]} )); then
    client=(git)
    if [[ -z ${remote:-} ]]; then
      read -r -p 'Access via 1) GitHub browser sign-in or 2) configured SSH key [1]: ' method || exit 1
      case ${method:-1} in
        1) ;;
        2) url=$ssh ;;
        *) fail 'Choose 1 or 2.' ;;
      esac
    fi
    if [[ $url != "$ssh" ]]; then
      require_package gh
      if ! gh auth status --hostname github.com >/dev/null 2>&1; then
        gh auth login --hostname github.com --web --git-protocol https
      fi
      client=(git -c credential.helper= -c 'credential.helper=!gh auth git-credential')
      GIT_TERMINAL_PROMPT=0 "${client[@]}" ls-remote --exit-code "$url" refs/heads/main >/dev/null 2>&1 ||
        fail 'Sign in with a GitHub account that can read cravo/railwatch and try again.'
    fi
  fi
  if [[ -n ${remote:-} ]]; then
    "${client[@]}" -C "$dir" fetch --no-tags origin refs/heads/main
    git -C "$dir" merge --ff-only FETCH_HEAD
    [[ $(git -C "$dir" rev-parse HEAD) == "$(git -C "$dir" rev-parse FETCH_HEAD)" ]] ||
      fail 'Local commits differ from GitHub. Use a separate directory.'
  else
    "${client[@]}" clone --branch main --single-branch "$url" "$dir"
  fi
  cd -- "$dir"
  git ls-files --error-unmatch setup.sh >/dev/null || fail 'Missing installer in private checkout.'
  git diff --quiet HEAD -- setup.sh || fail 'Unexpected local installer changes.'
  exec bash ./setup.sh
}

railwatch_install
