#!/usr/bin/env bash

install_sonnet() {
    set -euo pipefail

    if (( EUID == 0 )); then
        printf '%s\n' 'Run the Sonnet installer as your desktop user.' >&2
        exit 1
    fi
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} || -n ${WAYLAND_DISPLAY:-} ]]; then
        printf '%s\n' 'Log out of Hyprland and run this command from a TTY.' >&2
        exit 1
    fi

    local tool
    for tool in git cargo python3 Hyprland hyprctl qs gio gdbus awww awww-daemon wal wl-paste wl-copy cliphist grim slurp; do
        if ! command -v "$tool" >/dev/null; then
            printf 'Missing dependency: %s. See https://github.com/endlevell/sonnet/blob/main/docs/SETUP.md#prerequisites\n' "$tool" >&2
            exit 1
        fi
    done

    local checkout="${XDG_DATA_HOME:-$HOME/.local/share}/sonnet/checkout"
    if [[ -e $checkout || -L $checkout ]]; then
        printf 'Sonnet checkout already exists at %s. See the setup guide to continue from that checkout.\n' "$checkout" >&2
        exit 1
    fi

    mkdir -p -- "$(dirname -- "$checkout")"
    git clone --depth 1 --branch main https://github.com/endlevell/sonnet.git "$checkout"
    cd -- "$checkout"
    cargo build --locked --release --bins --target-dir target
    ./integrations/hyprland/desktop setup install
}

install_sonnet
