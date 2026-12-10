#!/bin/bash

set -euo pipefail

source ./utils
export PATH="$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"
PLATFORM=$(platform)
TOOLS_PACKAGE_MANAGER=(zsh git tmux fzf unzip gpg)
DOTFILES=(
  ".tmux.conf $HOME/.tmux.conf"
  "zsh/.zshenv $HOME/.zshenv"
  "zsh/plugins.toml $HOME/.config/sheldon/plugins.toml"
  "zsh/plugins $HOME/.local/share/sheldon/plugins"
  "git/ignore $HOME/.config/git/ignore"
  "mise/config.toml $HOME/.config/mise/config.toml"
  "mise/mise.lock $HOME/.config/mise/mise.lock"
  "nvim $HOME/.config/nvim"
  "claude/scripts/statusline.sh $HOME/.claude/scripts/statusline.sh"
  "claude/keybindings.json $HOME/.claude/keybindings.json"
  "antigravity/scripts/statusline.sh $HOME/.gemini/antigravity-cli/scripts/statusline.sh"
  "antigravity/keybindings.json $HOME/.gemini/antigravity-cli/keybindings.json"
)

is_missing () {
  local tool="$1"

  if ! command -v "$tool" >/dev/null 2>&1; then
    info_log "${tool} will be installed"
    return 0
  fi
  return 1
}

run_cmd () {
  # bash 3.2 (macOS /bin/bash) fails on "${arr[@]}" for an empty array under
  # `set -u`, so branch here instead of building an argv array.
  local with_sudo="$1"
  shift

  if ((with_sudo)); then
    sudo "$@"
  else
    "$@"
  fi
}

ensure_symlink () {
  local with_sudo=0

  while (($#)); do
    case "$1" in
      --sudo)    with_sudo=1; shift ;;
      --)        shift; break ;;  # ここから先はポジション引数
      -*)        echo "Unknown option: $1" >&2; return 2 ;;
      *)         break ;;
    esac
  done

  if (($# != 2)); then
    echo "Usage: ensure_symlink [--sudo] -- <src> <dest>" >&2
    return 2
  fi

  local src=$(realpath "$1")
  local dest="$2"

  if [[ -L "$dest" && $(readlink "$dest") == "$src" ]]; then
    return 0
  fi

  # If the target already exists (but isn't a symlink), back it up or delete it first.
  if [[ -e "$dest" && ! -L "$dest" ]]; then
    echo "Warning: $dest already exists. Backing up to $dest.bak"
    run_cmd "$with_sudo" mv "$dest" "${dest}.bak"
  fi

  run_cmd "$with_sudo" mkdir -p "$(dirname "$dest")"
  run_cmd "$with_sudo" ln -sfn "$src" "$dest"
  info_log "Linked: $dest -> $src"
}

install_file () {
  # Copies instead of symlinking: /etc must not follow the working tree.
  local with_sudo=0

  while (($#)); do
    case "$1" in
      --sudo)    with_sudo=1; shift ;;
      --)        shift; break ;;
      -*)        echo "Unknown option: $1" >&2; return 2 ;;
      *)         break ;;
    esac
  done

  if (($# != 2)); then
    echo "Usage: install_file [--sudo] -- <src> <dest>" >&2
    return 2
  fi

  local src=$(realpath "$1")
  local dest="$2"

  if [[ ! -L "$dest" ]] && cmp -s "$src" "$dest"; then
    return 0
  fi

  if [[ -L "$dest" ]]; then
    # install(1) would write through the symlink back into the repo.
    run_cmd "$with_sudo" rm -f "$dest"
  elif [[ -e "$dest" ]] && ! grep -q "Managed by dotfiles" "$dest" 2>/dev/null; then
    echo "Warning: $dest is not managed yet. Backing up to $dest.bak"
    run_cmd "$with_sudo" cp -p "$dest" "${dest}.bak"
  fi

  # No `install -D`: BSD install (macOS) does not have it.
  run_cmd "$with_sudo" mkdir -p "$(dirname "$dest")"
  run_cmd "$with_sudo" install -m 644 "$src" "$dest"
  info_log "Installed: $dest <- $src"
}

disable_unit () {
  # Skips units that are missing or already disabled.
  (($#)) || return 0

  # --global: user units enabled system-wide via /etc/systemd/user/*.wants.
  # `systemctl --user disable` cannot remove those links; it just prints a note
  # and exits 0, so the unit stays enabled.
  local global_mode=0
  if [[ "$1" == "--global" ]]; then
    global_mode=1
    shift
  fi

  local unit
  for unit in "$@"; do
    if ((global_mode)); then
      systemctl --user list-unit-files "$unit" >/dev/null 2>&1 || continue
      [[ "$(systemctl --global is-enabled "$unit" 2>/dev/null)" == "disabled" ]] && continue
      info_log "Disabling $unit"
      sudo systemctl --global disable "$unit" >/dev/null 2>&1 || warn_log "Failed to disable $unit"
      systemctl --user stop "$unit" >/dev/null 2>&1 || true
    else
      systemctl list-unit-files "$unit" >/dev/null 2>&1 || continue
      [[ "$(systemctl is-enabled "$unit" 2>/dev/null)" == "disabled" ]] && continue
      info_log "Disabling $unit"
      sudo systemctl disable --now "$unit" >/dev/null 2>&1 || warn_log "Failed to disable $unit"
    fi
  done
}

install_package () {
  local tool="$1"

  if ! is_missing "$tool"; then
    info_log "$tool has been installed"
    return 0
  fi

  info_log "Installing $tool with the package manager"
  case $PLATFORM in
    Linux)
      if [[ -z "${APT_UPDATE_DONE:-}" ]]; then
        sudo apt-get update
        APT_UPDATE_DONE=1
      fi
      sudo apt install -y "$tool"
      ;;
    Mac)
      brew install "$tool"
      ;;
  esac
}

if [ $PLATFORM = 'UNKNOWN' ]; then
  error_log 'Failed to identify your platform. exiting...'
  exit -1
fi

if [ $PLATFORM = 'Mac' ]; then
  info_log 'Disable .DS_Store files on network shares'
  defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true

  info_log 'Installing brew'
  # /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/master/install.sh)"
fi

info_log "Installing tools with the setup scripts"
# mise
if is_missing mise; then
  curl https://mise.run | sh
fi

# Claude code
if is_missing claude; then
  curl -fsSL https://claude.ai/install.sh | bash
fi

# Codex CLI
if is_missing codex; then
  curl -fsSL https://chatgpt.com/codex/install.sh | sh
fi

# Antigravity CLI
if is_missing agy; then
  curl -fsSL https://antigravity.google/cli/install.sh | bash
fi

# rustup
[[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"
if is_missing rustup; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  . "$HOME/.cargo/env"
fi

# docker
if is_missing docker; then
  case $PLATFORM in
    Linux)
      info_log "adding keyrings and apt source..."
      # https://docs.docker.com/engine/install/ubuntu/
      sudo apt update
      sudo apt install ca-certificates curl
      sudo install -m 0755 -d /etc/apt/keyrings
      sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
      sudo chmod a+r /etc/apt/keyrings/docker.asc

      # Add the repository to Apt sources:
      sudo tee /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
EOF

      sudo apt update
      sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
      ;;
    Mac)
      info_log "install colima instead of Docker Desktop"
      brew install colima docker docker-buildx
      ;;
  esac
fi

# neovim
if is_missing /opt/nvim-*/bin/nvim; then
  case $PLATFORM in
    Linux)
      curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
    ;;
    Mac)
      curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-macos-arm64.tar.gz
    ;;
  esac
  sudo rm -rf /opt/nvim-*
  sudo tar -C /opt -xzf nvim-*.tar.gz
  rm ./nvim-*.tar.gz
fi

info_log "Install tools with the package manager"
for tool in ${TOOLS_PACKAGE_MANAGER[@]}; do
  install_package $tool
done

info_log "Replace dotfiles"
for entry in "${DOTFILES[@]}"; do
  ensure_symlink $entry
done

info_log "Install tools with mise"
zsh -c "cd mise; mise install"

# Claude Code statusline (script is symlinked above; point settings.json at it)
info_log "Enable dotfiles-managed Claude Code statusline"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
CLAUDE_STATUSLINE_CMD="bash $HOME/.claude/scripts/statusline.sh"
mkdir -p "$(dirname "$CLAUDE_SETTINGS")"
if [[ -f "$CLAUDE_SETTINGS" ]]; then
  CLAUDE_SETTINGS_TMP=$(mktemp)
  jq --arg cmd "$CLAUDE_STATUSLINE_CMD" \
    '.statusLine = {type: "command", command: $cmd}' "$CLAUDE_SETTINGS" > "$CLAUDE_SETTINGS_TMP" \
    && mv "$CLAUDE_SETTINGS_TMP" "$CLAUDE_SETTINGS"
else
  jq -n --arg cmd "$CLAUDE_STATUSLINE_CMD" \
    '{statusLine: {type: "command", command: $cmd}}' > "$CLAUDE_SETTINGS"
fi

# Codex CLI settings (config.toml is owned by Codex; merge managed keys in)
info_log "Enable dotfiles-managed Codex CLI settings"
uv run --with tomlkit python3 codex/merge-config.py codex/config.toml "$HOME/.codex/config.toml"

# Antigravity CLI statusline (script is symlinked above; settings.json is owned
# by the CLI, so only the statusLine key is merged in. Keep the 0600 mode the
# CLI writes it with.)
info_log "Enable dotfiles-managed Antigravity CLI statusline"
AGY_SETTINGS="$HOME/.gemini/antigravity-cli/settings.json"
AGY_STATUSLINE_CMD="bash $HOME/.gemini/antigravity-cli/scripts/statusline.sh"
mkdir -p "$(dirname "$AGY_SETTINGS")"
if [[ -f "$AGY_SETTINGS" ]]; then
  AGY_SETTINGS_TMP=$(mktemp)
  jq --arg cmd "$AGY_STATUSLINE_CMD" \
    '.statusLine = {type: "command", command: $cmd}' "$AGY_SETTINGS" > "$AGY_SETTINGS_TMP" \
    && mv "$AGY_SETTINGS_TMP" "$AGY_SETTINGS"
else
  jq -n --arg cmd "$AGY_STATUSLINE_CMD" \
    '{statusLine: {type: "command", command: $cmd}}' > "$AGY_SETTINGS"
fi
chmod 600 "$AGY_SETTINGS"

# python
if [[ "$(command -v python3)" != *"/.local/bin/"* ]]; then
  info_log "Use uv's python and python3, overwriting the current ones."
  uv python install --default
fi

# haskell
if [[ ! -f "$HOME/.ghcup/env" ]]; then
  if [[ "$PLATFORM" == "Linux" ]]; then
    install_package build-essential
  fi
  ghcup install ghc --set recommended
  ghcup install cabal --set recommended
  ghcup install hls --set recommended
  # ~/.ghcup/env is not installed in ghcup 0.1.50.2 when using mise
  cp ghcup/ghcup-env ~/.ghcup/env
fi

# WSL
if [[ -f /proc/sys/fs/binfmt_misc/WSLInterop ]]; then
  info_log "WSL detected. Run \"wsl --shutdown\" to apply the settings when it's updated."
  install_file --sudo wsl.conf /etc/wsl.conf

  # Trim boot time: WSL waits only ~19s for the uid 1000 user session, otherwise
  # it logs "Failed to start the systemd user session".
  install_file --sudo systemd/journald-size.conf /etc/systemd/journald.conf.d/90-size.conf
  # Let docker.socket start dockerd on demand (~15s off boot).
  if systemctl is-enabled docker.socket >/dev/null 2>&1; then
    disable_unit docker.service
  fi
  # Crash reporting and telemetry are not needed here.
  disable_unit apport.service apport-autoreport.timer apport-autoreport.path apport-forward.socket
  disable_unit --global ubuntu-insights-collect.timer ubuntu-insights-upload.timer
  # appendWindowsPath is false, so manually set symlink for launching windows apps
  # (vscode only, at the time of writing)
  if [[ -f "/mnt/c/Users/$USER/AppData/Local/Programs/Microsoft VS Code/bin/code" ]]; then
    ensure_symlink --sudo "/mnt/c/Users/$USER/AppData/Local/Programs/Microsoft VS Code/bin/code" /usr/local/bin/code
  fi
  # Remind user to create Windows-native symlink manually (requires admin privileges)
  WIN_TARGET=$(wslpath -w "$(realpath "$(dirname "$0")/wezterm")")
  WIN_DEST="C:\\Users\\$USER\\.config\\wezterm"
  WIN_DEST_LINUX="/mnt/c/Users/$USER/.config/wezterm"
  if [[ ! -L "$WIN_DEST_LINUX" ]]; then
    warn_log "================================================================"
    warn_log "ACTION REQUIRED: Create wezterm symlink as Administrator"
    warn_log ""
    warn_log "Run the following in PowerShell (as Administrator):"
    warn_log ""
    printf '\033[38;5;220m[!]   \033[1mNew-Item -Force -ItemType SymbolicLink -Path "%s" -Target "%s"\033[0m\n' "$WIN_DEST" "$WIN_TARGET"
    warn_log ""
    warn_log "================================================================"
  fi
else
  ensure_symlink wezterm "$HOME/.config/wezterm"
fi

info_log "Configure git"
git config --global pull.rebase true
git config --global user.name "keis94"
git config --global user.email "keis.vivi@gmail.com"
git config --global core.editor "nvim"

# Initialize sheldon plugins
zsh -c "sheldon lock"

if ! (locale -a | grep -i en_us.UTF-8 > /dev/null 2>&1); then
  case $PLATFORM in
    Linux)
      info_log "Generate locale en_US.UTF-8"
      if is_missing locale-gen; then
        install_package locales
      fi
      sudo locale-gen en_US.UTF-8
      ;;
    Mac)
      error_log """locale en_US.UTF-8 is not found. Create it manually
      see: https://apple.stackexchange.com/questions/384388/how-to-add-a-new-locale-to-macos-catalina
      """
      ;;
  esac
fi

# chsh
current_shell=$(
  grep "$USER" /etc/passwd | awk -F':' '{print $7}'
)
zsh_path="$(command -v zsh)"
if [[ "$current_shell" != "$zsh_path" ]]; then
  info_log "Set zsh as default shell. Input password for chsh:"
  chsh -s "$zsh_path"
fi

exec zsh -l
