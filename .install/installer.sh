#!/bin/bash
# To install, run: wget -qO- sebday.dev/installer | bash

set -euo pipefail

PROJECTS_DIR="${XDG_PROJECTS_DIR:-${HOME}/Projects}"
EVOSHELL_ROOT="${PROJECTS_DIR}/evoshell"
if [[ -d "${HOME}/Projects/evoshell/.git" ]]; then
    EVOSHELL_ROOT="${HOME}/Projects/evoshell"
elif [[ -d "${HOME}/projects/evoshell/.git" ]]; then
    EVOSHELL_ROOT="${HOME}/projects/evoshell"
fi
PROJECTS_DIR="$(dirname "$EVOSHELL_ROOT")"
INSTALL_DIR="${EVOSHELL_ROOT}/.install"
export EVOSHELL_ROOT PROJECTS_DIR

log() {
    echo "--- $1 ---"
}

# Install script dependencies
install_dependencies() {
    log "Installing script dependencies..."
    sudo pacman -Syu --noconfirm git base-devel curl jq fuse3
}

# Clone the dotfiles repository and set it up.
clone_dotfiles() {
    if [[ -d "${EVOSHELL_ROOT}/.git" ]]; then
        log "evoshell already present at ${EVOSHELL_ROOT}"
        return 0
    fi
    log "Cloning evoshell into ${EVOSHELL_ROOT}..."
    mkdir -p "$(dirname "$EVOSHELL_ROOT")"
    git clone https://github.com/sebday/evoshell.git "$EVOSHELL_ROOT"
}

clone_companion_repo() {
    local name="$1"
    local url="$2"
    local dest="${3:-${PROJECTS_DIR}/${name}}"
    if [[ -d "${dest}/.git" ]]; then
        log "${name} already present at ${dest}"
        return 0
    fi
    log "Cloning ${name} into ${dest}..."
    mkdir -p "$(dirname "$dest")"
    git clone "$url" "$dest"
}

# Install yay, an AUR helper.
install_yay() {
    log "Installing AUR helper (yay)..."
    local original_dir=$PWD
    local temp_build_dir
    temp_build_dir=$(mktemp -d)
    cd "$temp_build_dir"
    git clone https://aur.archlinux.org/yay.git .
    makepkg -si --noconfirm
    cd "$original_dir"
    rm -rf "$temp_build_dir"
}

# Steam and the 32-bit Vulkan driver live in multilib.
enable_multilib() {
    log "Enabling the multilib repository..."
    sudo sed -i '/^#\[multilib\]/,+1 s/^#//' /etc/pacman.conf
    sudo pacman -Sy --noconfirm
}

# Install packages from the official Arch repositories using pacman.
# Lines in packages.txt that are not in the official repos (e.g. AUR-only brave-bin) are skipped.
install_pacman_packages() {
    enable_multilib
    log "Updating system and installing pacman packages from packages.txt..."
    local sync_packages=()
    local skipped_packages=()
    local pkg
    while IFS= read -r pkg; do
        [[ -z "$pkg" ]] && continue
        pkg="${pkg%%[[:space:]]*}"
        if pacman -Si "$pkg" &>/dev/null; then
            sync_packages+=("$pkg")
        else
            skipped_packages+=("$pkg")
        fi
    done < <(grep -vE '^#|^$' "${INSTALL_DIR}/packages.txt" | awk '{print $1}')
    if ((${#skipped_packages[@]})); then
        log "Skipping pacman names not in the official repos: ${skipped_packages[*]}"
    fi
    sudo pacman -Syu --noconfirm "${sync_packages[@]}"
}

# Configure greetd for automatic login (wrapper waits for network then starts Hyprland).
configure_greetd() {
    log "Configuring greetd for autologin..."
    local user greet_cmd
    user=$(whoami) || { echo "Failed to get username"; exit 1; }
    greet_cmd="$HOME/.local/bin/hypr-greetd"
    cat <<EOT | sudo tee /etc/greetd/config.toml > /dev/null
[terminal]
vt = 1

[default_session]
command = "$greet_cmd"
user = "$user"

[initial_session]
command = "$greet_cmd"
user = "$user"
EOT
    sudo systemctl enable greetd
    local pam=/etc/pam.d/greetd
    if [[ ! -f "$pam" ]]; then
        sudo tee "$pam" >/dev/null <<'EOF'
#%PAM-1.0

auth       include      system-local-login
account    include      system-local-login
password   include      system-local-login
session    include      system-local-login
EOF
    fi
    if ! grep -q 'pam_gnome_keyring.so' "$pam" 2>/dev/null; then
        printf '%s\n' 'auth       optional     pam_gnome_keyring.so' | sudo tee -a "$pam" >/dev/null
        printf '%s\n' 'session    optional     pam_gnome_keyring.so auto_start' | sudo tee -a "$pam" >/dev/null
    fi
}

# Install packages from the AUR using yay
install_aur_packages() {
    log "Installing AUR packages from packages-aur.txt..."
    local -a aur_packages=()
    local pkg
    while IFS= read -r pkg; do
        [[ -z "$pkg" ]] && continue
        aur_packages+=("$pkg")
    done < <(grep -vE '^#|^$' "${INSTALL_DIR}/packages-aur.txt")
    ((${#aur_packages[@]})) || return 0
    yay -Sy --noconfirm "${aur_packages[@]}"
}

# Configure darkhttpd for stylus theme hot-reloading
configure_darkhttpd() {
    local user
    user=$(whoami)
    # Enable lingering for the user to run services at boot without login.
    log "Enabling user lingering for $user..."
    sudo loginctl enable-linger "$user"

    # Enable the user service.
    log "Enabling darkhttpd user service..."
    systemctl --user daemon-reload
    systemctl --user enable --now darkhttpd
}

# Configure networking with systemd-networkd.
configure_networking() {
    log "Enabling systemd-networkd..."
    sudo systemctl enable systemd-networkd
}

# Configure network time synchronization.
configure_timesync() {
    log "Enabling systemd-timesyncd..."
    sudo systemctl enable systemd-timesyncd
}

# Pipewire uses rtkit for realtime scheduling. The limits package creates the
# realtime group; membership is what actually grants the user those limits.
configure_realtime() {
    log "Enabling realtime audio..."
    sudo systemctl enable rtkit-daemon.service
    local user
    user=$(whoami)
    if ! id -nG "$user" | tr ' ' '\n' | grep -qx realtime; then
        sudo usermod -aG realtime "$user"
    fi
}

# iwd lets the network group talk to the Wi-Fi daemon. Without that membership
# the bar panel reports that no adapter is present.
configure_network_group() {
    log "Allowing this user to manage Wi-Fi..."
    local user
    user=$(whoami)
    if getent group network >/dev/null && ! id -nG "$user" | tr ' ' '\n' | grep -qx network; then
        sudo usermod -aG network "$user"
    fi
}

install_hypr_bin() {
    log "Installing hypr bin scripts..."
    local local_bin="${HOME}/.local/bin"
    mkdir -p "$local_bin"
    for script in hypr-greetd hypr-launch; do
        if [[ -x "${INSTALL_DIR}/bin/${script}" ]]; then
            install -m 755 "${INSTALL_DIR}/bin/${script}" "${local_bin}/${script}"
        fi
    done
}

link_evoshell() {
    log "Linking dotfiles and evoshell..."
    if [[ ! -f "${EVOSHELL_ROOT}/workspace.blood" ]]; then
        echo "evoshell workspace not found at ${EVOSHELL_ROOT}/workspace.blood"
        exit 1
    fi
    bash "${EVOSHELL_ROOT}/scripts/link-dotfiles"
    bash "${EVOSHELL_ROOT}/scripts/install"
}

link_evoplayer() {
    log "Linking evoplayer into evoshell..."
    local evoplayer_root="${EVOPLAYER_ROOT:-${PROJECTS_DIR}/evoplayer}"
    clone_companion_repo evoplayer https://github.com/sebday/evoplayer.git "$evoplayer_root"
    bash "${evoplayer_root}/scripts/install"
}

link_evosync() {
    log "Installing EvoSync..."
    local evosync_root="${EVOSYNC_ROOT:-${PROJECTS_DIR}/evosync}"
    clone_companion_repo evosync https://github.com/sebday/evosync.git "$evosync_root"
    EVOSYNC_ROOT="$evosync_root" bash "${EVOSHELL_ROOT}/scripts/link-evosync"
}

link_evotop() {
    log "Installing Evotop..."
    local evotop_root="${EVOTOP_ROOT:-${PROJECTS_DIR}/evotop}"
    clone_companion_repo evotop https://github.com/sebday/evotop.git "$evotop_root"
    EVOTOP_ROOT="$evotop_root" bash "${EVOSHELL_ROOT}/scripts/link-evotop"
}

# Limit journal size and trim old logs (audit: journald was ~4 GB before vacuum).
configure_journald() {
    log "Configuring journald..."
    sudo mkdir -p /etc/systemd/journald.conf.d
    if [[ ! -f /etc/systemd/journald.conf.d/size-limit.conf ]]; then
        sudo tee /etc/systemd/journald.conf.d/size-limit.conf > /dev/null <<'EOF'
[Journal]
SystemMaxUse=500M
EOF
        sudo systemctl restart systemd-journald
    fi
    log "Trimming journals older than 1 day..."
    sudo journalctl --vacuum-time=1d
}

# Enable UFW with a default-deny incoming policy (desktop: allow outbound only).
configure_ufw() {
    log "Configuring UFW firewall..."
    if ! command -v ufw >/dev/null 2>&1; then
        log "ufw not installed; skip"
        return 0
    fi

    sudo systemctl enable ufw

    if ! sudo ufw status 2>/dev/null | grep -q 'Status: active'; then
        sudo ufw default deny incoming
        sudo ufw default allow outgoing
        sudo ufw --force enable
    else
        log "UFW already active"
    fi

    sudo ufw status verbose | head -20 || true
}

# Google Ads Editor via Wine under /opt/google-ads-editor (no native Linux build).
configure_google_ads_editor() {
    log "Configuring Google Ads Editor (Wine)..."
    if ! command -v wine >/dev/null 2>&1; then
        log "wine not installed; skip"
        return 0
    fi

    local opt_root=/opt/google-ads-editor
    local prefix="${opt_root}/prefix"
    local msi_url=https://dl.google.com/adwords_editor/google_ads_editor.msi
    local msi_path="${opt_root}/install/google_ads_editor.msi"
    local launcher="${opt_root}/bin/google-ads-editor"
    local desktop="${HOME}/.local/share/applications/google-ads-editor.desktop"
    local user
    user=$(whoami)

    sudo mkdir -p "${opt_root}"/{prefix,install,bin}
    sudo chown -R "${user}:${user}" "${opt_root}"

    export WINEPREFIX="${prefix}"
    export WINEARCH=win64
    export WINEDEBUG=-all

    if [[ ! -d "${prefix}/drive_c" ]]; then
        log "Initializing Wine prefix..."
        wineboot --init
        winetricks -q win10
        winetricks -q vcrun2019 || winetricks -q vcrun2017 || true
    fi

    if ! find "${prefix}/drive_c" -iname 'google_ads_editor.exe' -print -quit 2>/dev/null | grep -q .; then
        log "Downloading Google Ads Editor MSI (~200 MB)..."
        curl -fL --retry 3 -o "${msi_path}" "${msi_url}"
        log "Installing Google Ads Editor..."
        wine msiexec /i "${msi_path}"
    else
        log "Google Ads Editor already installed in prefix"
    fi

    local exe_path
    exe_path=$(find "${prefix}/drive_c" -iname 'google_ads_editor.exe' 2>/dev/null | head -1)
    if [[ -z "${exe_path}" ]]; then
        log "WARNING: google_ads_editor.exe not found after install"
        return 0
    fi

    cat >"${launcher}" <<EOF
#!/usr/bin/env bash
export WINEPREFIX="${prefix}"
export WINEARCH=win64
export WINEDEBUG=-all
exec wine '${exe_path}' "\$@"
EOF
    chmod +x "${launcher}"

    local icon_path
    icon_path=$(find "${prefix}/drive_c/users/${user}/AppData/Local/Google/Google Ads Editor" \
        -path '*/assets/adslogo.png' 2>/dev/null | head -1)
    [[ -z "${icon_path}" ]] && icon_path=wine

    mkdir -p "${HOME}/.local/share/applications"
    cat >"${desktop}" <<EOF
[Desktop Entry]
Type=Application
Name=Google Ads Editor
Comment=Google Ads Editor (Wine)
Exec=${launcher}
Icon=${icon_path}
Categories=Office;
StartupNotify=true
EOF

    log "Google Ads Editor: ${launcher}"
}

# Grok Build is the official CLI (https://x.ai/cli/unified), not an Arch package.
# SHELL=/bin/sh keeps that installer from appending a PATH block to ~/.bashrc,
# which is a symlink into this repo. ~/.profile already puts ~/.local/bin on PATH,
# and the installer symlinks grok there when that directory is on PATH.
install_grok() {
    local bin_dir="${HOME}/.grok/bin"
    local local_bin="${HOME}/.local/bin"
    local host="${bin_dir}/agent-host"
    mkdir -p "$local_bin"
    if [[ -x "$host" || -x "${bin_dir}/grok" || -x "${local_bin}/grok" ]]; then
        log "Grok Build already installed"
        if [[ -x "$host" ]]; then
            ln -sfn "$host" "${local_bin}/grok"
            ln -sfn "$host" "${local_bin}/agent"
            ln -sfn "$host" "${local_bin}/cursor-agent"
        elif [[ -x "${bin_dir}/grok" && ! -e "${local_bin}/grok" ]]; then
            ln -sf "${bin_dir}/grok" "${local_bin}/grok"
        fi
        if [[ -e "${bin_dir}/agent" && ! -e "${local_bin}/agent" ]]; then
            ln -sf "${bin_dir}/agent" "${local_bin}/agent"
        fi
        return 0
    fi
    log "Installing Grok Build..."
    PATH="${local_bin}:${PATH}" SHELL=/bin/sh bash -c 'set -o pipefail; curl -fsSL https://x.ai/cli/unified/install.sh | bash'
}

# Install and configure mise for managing dev tools.
install_mise_tools() {
    log "Installing mise tools from global config..."

    if ! command -v mise &> /dev/null; then
        log "ERROR: mise installation failed. Skipping dev tool setup."
        return 0
    fi

    local mise_src="${EVOSHELL_ROOT}/.config/mise"
    local mise_dst="${HOME}/.config/mise"
    if [[ -d "$mise_src" && ! -e "$mise_dst" ]]; then
        mkdir -p "${HOME}/.config"
        ln -sfn "$mise_src" "$mise_dst"
    fi

    if [[ ! -f "${HOME}/.config/mise/config.toml" ]]; then
        log "ERROR: mise config missing at ${HOME}/.config/mise/config.toml. Skipping dev tool setup."
        return 0
    fi

    mise install
}

main() {
    log "Starting Hyprland setup on Arch Linux"

    install_dependencies
    clone_dotfiles
    install_pacman_packages
    install_yay
    install_aur_packages
    install_hypr_bin
    link_evoshell
    link_evoplayer
    link_evosync
    link_evotop
    configure_greetd
    install_mise_tools
    install_grok
    configure_darkhttpd
    configure_networking
    configure_timesync
    configure_realtime
    configure_network_group
    configure_journald
    configure_ufw
    configure_google_ads_editor

    if [[ -x "${EVOSHELL_ROOT}/evoshell/bin/evo-font" ]]; then
        log "Applying default font..."
        "${EVOSHELL_ROOT}/evoshell/bin/evo-font" apply
    fi

    log "Setup complete! Please reboot your system."
}

main 