#!/usr/bin/env bash

install_sonnet() (
    set -euo pipefail

    if (( EUID == 0 )); then
        printf '%s\n' 'Run the Sonnet installer as your desktop user.' >&2
        exit 1
    fi
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} || -n ${WAYLAND_DISPLAY:-} ]]; then
        printf '%s\n' 'Log out of Hyprland and run this command from a TTY.' >&2
        exit 1
    fi

    if ! { exec 3<>/dev/tty; } 2>/dev/null; then
        printf '%s\n' 'The Sonnet installer needs an interactive terminal. For unattended setup, see docs/SETUP.md.' >&2
        exit 1
    fi

    printf '\nSonnet installer\n\n  1) Install Sonnet\n  2) Preview changes\n  3) Exit\n\n' >&3
    local choice
    while true; do
        printf 'Choose an action [2]: ' >&3
        if ! IFS= read -r choice <&3; then exit 0; fi
        choice=${choice:-2}
        case $choice in
            1|2) break ;;
            3) exit 0 ;;
            *) printf 'Choose 1, 2, or 3.\n' >&3 ;;
        esac
    done

    local tool
    local -a dependencies=(git python3)
    if [[ $choice == 1 ]]; then
        dependencies+=(cargo Hyprland hyprctl qs gio gdbus awww awww-daemon wal wl-paste wl-copy cliphist grim slurp kitty)
    fi
    local -a missing=()
    for tool in "${dependencies[@]}"; do
        if ! command -v "$tool" >/dev/null; then
            missing+=("$tool")
        fi
    done
    if (( ${#missing[@]} )); then
        printf 'Missing tools: %s\nSee https://github.com/endlevell/sonnet/blob/main/docs/SETUP.md#prerequisites\n' "${missing[*]}" >&2
        exit 1
    fi

    local checkout="${XDG_DATA_HOME:-$HOME/.local/share}/sonnet/checkout"
    if [[ $choice == 1 && ( -e $checkout || -L $checkout ) ]]; then
        printf 'Sonnet checkout already exists at %s. See the setup guide to continue from that checkout.\n' "$checkout" >&2
        exit 1
    fi

    local staging_parent=${TMPDIR:-/tmp}
    if [[ $choice == 1 ]]; then
        staging_parent=$(dirname -- "$checkout")
        mkdir -p -- "$staging_parent"
    fi
    stage=$(mktemp -d -- "$staging_parent/.sonnet-install.XXXXXXXX")
    trap 'rm -rf -- "$stage"' EXIT
    git clone --depth 1 --branch main https://github.com/endlevell/sonnet.git "$stage/source"
    "$stage/source/integrations/hyprland/desktop" setup preview
    if [[ $choice != 1 ]]; then exit 0; fi

    printf '\nInstall to %s and apply the Sonnet profile? [y/N] ' "$checkout" >&3
    local confirmation
    if ! IFS= read -r confirmation <&3 || [[ ${confirmation,,} != y && ${confirmation,,} != yes ]]; then
        printf 'Installation cancelled.\n' >&3
        exit 0
    fi

    cd -- "$stage/source"
    printf '\nBuilding Sonnet…\n'
    cargo build --locked --release --bins --target-dir target
    mv -T -n -- "$stage/source" "$checkout"
    if [[ -e $stage/source ]]; then
        printf 'Another checkout appeared at %s. Installation stopped.\n' "$checkout" >&2
        exit 1
    fi
    cd -- "$checkout"
    printf '\nApplying the Sonnet desktop profile…\n'
    ./integrations/hyprland/desktop setup install
    printf '\nLog in to Hyprland to start Sonnet.\n'
)

install_sonnet
