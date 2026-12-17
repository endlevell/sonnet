#!/usr/bin/env bash

confirm() {
    local answer
    printf '\n%s [y/N] ' "$1" >&3
    IFS= read -r answer <&3 && [[ ${answer,,} == y || ${answer,,} == yes ]]
}

package_version() {
    local family=$1 package=$2
    case $family in
        apt) LC_ALL=C apt-cache policy "$package" | awk '/Candidate:/ && $2 != "(none)" {print $2; exit}' ;;
        dnf) dnf -q repoquery --latest-limit=1 --queryformat '%{version}' "$package" ;;
        zypper) zypper --non-interactive --no-refresh search --details --match-exact "$package" |
            awk -F '|' -v pkg="$package" '$2 ~ "^ *" pkg " *$" && $3 ~ /package/ {gsub(/ /, "", $4); print $4}' ;;
    esac
}

meets_version() {
    local current=${1##*:} minimum=$2
    [[ $current =~ ^[0-9]+([.][0-9]+)+ ]] || return 1
    [[ $(printf '%s\n' "${BASH_REMATCH[0]}" "$minimum" | sort -V | head -n1) == "$minimum" ]]
}

bundled_tools() {
    local checkout=$1 stage=$2 tools="$1/.sonnet-tools"
    mkdir -p -- "$tools/bin"
    if ! command -v awww >/dev/null || ! command -v awww-daemon >/dev/null; then
        if ! meets_version "$(rustc --version | awk '{print $2}')" 1.89; then
            printf 'Building awww needs Rust 1.89 or newer.\n' >&2
            return 1
        fi
        git clone --depth 1 --branch v0.12.1 https://codeberg.org/LGFae/awww.git "$stage/awww"
        if [[ $(git -C "$stage/awww" rev-parse HEAD) != f66e12a76dbc4c669b2f1375f78bce49f5b19d66 ]]; then
            printf 'The awww source did not match the pinned release.\n' >&2
            return 1
        fi
        cargo build --manifest-path "$stage/awww/Cargo.toml" --locked --release --bins --target-dir "$stage/awww-target"
        install -m 755 -- "$stage/awww-target/release/awww" "$stage/awww-target/release/awww-daemon" "$tools/bin/"
    fi
    if ! command -v wal >/dev/null; then
        local wheel="$stage/pywal16-3.8.15-py3-none-any.whl"
        curl -fsSL -o "$wheel" https://files.pythonhosted.org/packages/eb/bb/6ffe31b21e9f5c06e2eb2b194662e3bae8a37fa7c812625d0b2e0a04c7bb/pywal16-3.8.15-py3-none-any.whl
        printf '%s  %s\n' 7b463c184bffd5c015743f0e9fa0c5983f31928325ca74a011db2c8d70c80a68 "$wheel" | sha256sum -c
        python3 -m zipfile -e "$wheel" "$tools/pywal"
        cat > "$tools/bin/wal" <<'WAL'
#!/bin/sh
PYTHONPATH="$(dirname -- "$0")/../pywal" exec python3 -m pywal "$@"
WAL
        chmod 755 -- "$tools/bin/wal"
    fi
    export PATH="$tools/bin:$PATH"
}

install_dependencies() (
    local distro family tool package version minimum installed
    local -a release=()
    local -a wanted=() missing=() admin=()
    local needs_pywal=false build_awww=false bundle_wal=false
    mapfile -t release < <(. /etc/os-release && printf '%s\n' "${ID:-}" "${ID_LIKE:-}")
    distro="${release[0]:-unknown}"
    case " $distro ${release[1]:-} " in
        *" arch "*) family=arch ;;
        *" void "*) family=void ;;
        *" debian "*|*" ubuntu "*) family=apt ;;
        *" opensuse "*|*" suse "*|*" opensuse-tumbleweed "*|*" opensuse-leap "*) family=zypper ;;
        *" fedora "*) family=dnf ;;
        *) family=manual ;;
    esac
    if [[ -e /run/ostree-booted && $family == dnf ]]; then
        family=manual
    fi
    case $family in
        arch)
            wanted=(base-devel git python lua glib2 hyprland quickshell qt6-wayland qt6-quicktimeline
                    qt6-svg awww imagemagick dbus pipewire pipewire-pulse wireplumber libpulse
                    xdg-desktop-portal-hyprland xdg-desktop-portal-gtk wl-clipboard cliphist grim
                    slurp kitty libnotify polkit-gnome xdg-utils networkmanager bluez bluez-utils ttf-jetbrains-mono-nerd)
            if ! command -v cargo >/dev/null || ! command -v rustc >/dev/null; then
                wanted+=(rust)
            fi
            if ! command -v wal >/dev/null; then
                wanted+=(python-setuptools)
                needs_pywal=true
            fi
            for package in "${wanted[@]}"; do
                pacman -Q -- "$package" >/dev/null 2>&1 || missing+=("$package")
            done
            ;;
        void)
            wanted=(git python3 lua glib gcc make pkgconf hyprland quickshell qt6-wayland
                    qt6-quicktimeline qt6-svg awww ImageMagick dbus pipewire wireplumber
                    pulseaudio-utils xdg-desktop-portal-hyprland xdg-desktop-portal-gtk wl-clipboard
                    cliphist grim slurp kitty libnotify polkit-gnome xdg-utils NetworkManager bluez)
            if ! command -v cargo >/dev/null || ! command -v rustc >/dev/null; then
                wanted+=(rust)
            fi
            if ! command -v wal >/dev/null; then
                wanted+=(pywal)
            fi
            for package in "${wanted[@]}"; do
                xbps-query -- "$package" >/dev/null 2>&1 || missing+=("$package")
            done
            ;;
        apt|dnf|zypper)
            local qt_core
            case $family in
                apt)
                    qt_core=libqt6core6t64
                    wanted=(build-essential git python3 lua5.4 pkg-config libglib2.0-bin
                            qt6-wayland qml6-module-qtquick-timeline libqt6svg6 imagemagick dbus
                            pipewire-bin pipewire-pulse wireplumber pulseaudio-utils xdg-desktop-portal-hyprland
                            xdg-desktop-portal-gtk wl-clipboard cliphist grim slurp kitty libnotify-bin policykit-1-gnome
                            xdg-utils network-manager bluez)
                    ;;
                dnf)
                    qt_core=qt6-qtbase
                    wanted=(gcc gcc-c++ make git python3 lua pkgconf-pkg-config glib2
                            qt6-qtwayland qt6-qtquicktimeline qt6-qtsvg ImageMagick dbus-tools pipewire-utils
                            pipewire-pulseaudio wireplumber pulseaudio-utils xdg-desktop-portal-hyprland
                            xdg-desktop-portal-gtk wl-clipboard cliphist grim slurp kitty libnotify polkit-gnome
                            xdg-utils NetworkManager bluez)
                    ;;
                zypper)
                    qt_core=libQt6Core6
                    wanted=(gcc gcc-c++ make git python3 lua54 pkg-config glib2-tools
                            qt6-wayland qt6-quicktimeline-imports libQt6Svg6 ImageMagick dbus-1 pipewire-tools
                            pipewire-pulseaudio wireplumber pulseaudio-utils xdg-desktop-portal-hyprland
                            xdg-desktop-portal-gtk wl-clipboard cliphist grim slurp kitty libnotify-tools polkit-gnome
                            xdg-utils NetworkManager bluez)
                    ;;
            esac
            local -a incompatible=()
            for package in hyprland quickshell "$qt_core"; do
                case $package in
                    hyprland) minimum=0.56 ;;
                    quickshell) minimum=0.3.2 ;;
                    *) minimum=6.10 ;;
                esac
                case $family in
                    apt) installed=$(dpkg-query -W -f='${Version}' "$package" 2>/dev/null) || installed='' ;;
                    *) installed=$(rpm -q --qf '%{VERSION}' "$package" 2>/dev/null) || installed='' ;;
                esac
                if meets_version "$installed" "$minimum"; then continue; fi
                case $package in
                    hyprland)
                        local runtime="$1/hyprland-probe"
                        mkdir -p -m 700 -- "$runtime" || exit 1
                        version=$(XDG_RUNTIME_DIR="$runtime" Hyprland --version 2>/dev/null |
                            awk '$1 == "Hyprland" {print $2; exit}') || version=''
                        ;;
                    quickshell) version=$(qs --version 2>/dev/null | awk 'NR == 1 {print $2}') || version='' ;;
                    *) version='' ;;
                esac
                if meets_version "$version" "$minimum"; then continue; fi
                version=$(package_version "$family" "$package" | sort -V | tail -n1) || version=''
                if meets_version "$version" "$minimum"; then
                    missing+=("$package")
                else
                    incompatible+=("$package >= $minimum")
                fi
            done
            if (( ${#incompatible[@]} )); then
                printf 'Compatible versions are unavailable from the configured repositories for %s:\n' "$distro" >&2
                printf '  %s\n' "${incompatible[@]}" >&2
                printf 'Check repository metadata or use a release with native-Lua Hyprland and current Qt/QuickShell.\n' >&2
                exit 1
            fi
            if ! command -v awww >/dev/null || ! command -v awww-daemon >/dev/null; then
                if [[ -n $(package_version "$family" awww) ]]; then wanted+=(awww)
                else
                    build_awww=true
                    case $family in
                        apt) wanted+=(libwayland-dev wayland-protocols liblz4-dev) ;;
                        dnf) wanted+=(wayland-devel wayland-protocols-devel lz4-devel) ;;
                        zypper) wanted+=(wayland-devel wayland-protocols-devel liblz4-devel) ;;
                    esac
                fi
            fi
            if ! command -v wal >/dev/null; then bundle_wal=true; fi
            minimum=1.88
            if $build_awww; then minimum=1.89; fi
            if ! command -v cargo >/dev/null || ! meets_version "$(rustc --version 2>/dev/null | awk '{print $2}')" "$minimum"; then
                case $family in
                    zypper) package=rust ;;
                    *) package=rustc ;;
                esac
                version=$(package_version "$family" "$package" | sort -V | tail -n1) || version=''
                if ! meets_version "$version" "$minimum"; then
                    printf 'Rust %s or newer is required. The configured repositories do not offer a compatible compiler.\n' "$minimum" >&2
                    exit 1
                fi
                missing+=("$package" cargo)
            fi
            for package in "${wanted[@]}"; do
                case $family in
                    apt) [[ $(dpkg-query -W -f='${Status}' "$package" 2>/dev/null) == 'install ok installed' ]] || missing+=("$package") ;;
                    *) rpm -q -- "$package" >/dev/null 2>&1 || missing+=("$package") ;;
                esac
            done
            if [[ $family == apt ]] && (( ${#missing[@]} )); then
                apt-get --simulate install -- "${missing[@]}" >/dev/null || exit 1
            fi
            ;;
        *)
            printf 'Automatic package installation is unavailable on this system. Checking for installed tools.\n' >&3
            return 0
            ;;
    esac

    if (( ${#missing[@]} == 0 )) && ! $needs_pywal && ! $build_awww && ! $bundle_wal; then return 0; fi

    printf '\nSonnet dependencies for %s\n' "$distro" >&3
    if (( ${#missing[@]} )); then printf '  Repository packages: %s\n' "${missing[*]}" >&3; fi
    if $needs_pywal; then printf '  AUR package: python-pywal16 (provides wal)\n' >&3; fi
    if $build_awww; then printf '  Build awww 0.12.1 from its pinned source after profile confirmation.\n' >&3; fi
    if $bundle_wal; then printf '  Install pinned Pywal16 into the Sonnet checkout after profile confirmation.\n' >&3; fi
    if (( ${#missing[@]} )) && [[ $family == arch ]]; then
        printf '  pacman will also update the system to avoid a partial upgrade.\n' >&3
    fi
    if ! confirm 'Install these dependencies?'; then
        return 2
    fi

    for tool in sudo doas; do
        if command -v "$tool" >/dev/null; then
            admin=("$tool")
            break
        fi
    done
    if (( ${#admin[@]} == 0 && ${#missing[@]} > 0 )) || { (( ${#admin[@]} == 0 )) && $needs_pywal; }; then
        printf 'Package installation needs sudo or doas.\n' >&2
        exit 1
    fi

    if (( ${#missing[@]} )); then
        case $family in
            arch) "${admin[@]}" pacman -Syu --needed -- "${missing[@]}" <&3 || exit 1 ;;
            void) "${admin[@]}" xbps-install -S -- "${missing[@]}" <&3 || exit 1 ;;
            apt) "${admin[@]}" apt-get install -- "${missing[@]}" <&3 || exit 1 ;;
            dnf) "${admin[@]}" dnf install -- "${missing[@]}" <&3 || exit 1 ;;
            zypper) "${admin[@]}" zypper install -- "${missing[@]}" <&3 || exit 1 ;;
        esac
    fi
    if $needs_pywal; then
        local build_dir archive
        build_dir=$(mktemp -d) || exit 1
        trap 'rm -rf -- "$build_dir"' EXIT
        git clone --depth 1 https://aur.archlinux.org/python-pywal16.git "$build_dir/pywal" || exit 1
        cd -- "$build_dir/pywal" || exit 1
        printf '\nAUR recipe for python-pywal16\n' >&3
        cat -- PKGBUILD >&3 || exit 1
        if ! confirm 'Build and install this AUR package?'; then
            return 2
        fi
        makepkg --cleanbuild <&3 || exit 1
        archive=$(makepkg --packagelist) || exit 1
        if [[ ! -f $archive ]]; then
            printf 'Could not identify the built python-pywal16 package.\n' >&2
            exit 1
        fi
        "${admin[@]}" pacman -U -- "$archive" <&3 || exit 1
    fi
    if $build_awww || $bundle_wal; then
        touch -- "$1/bundled-tools" || exit 1
    fi
)

install_sonnet() (
    set -euo pipefail

    local ref=v0.1.0-preview.3
    case "$#:${1:-}" in
        0:) ;;
        1:--dev) ref=main ;;
        *) printf 'Usage: bash install.sh [--dev]\n' >&2; exit 2 ;;
    esac

    if (( EUID == 0 )); then
        printf '%s\n' 'Run the Sonnet installer as your desktop user.' >&2
        exit 1
    fi
    if ! { exec 3<>/dev/tty; } 2>/dev/null; then
        printf '%s\n' 'The Sonnet installer needs an interactive terminal. For unattended setup, see docs/SETUP.md.' >&2
        exit 1
    fi

    printf '\nSonnet installer · %s\n\n  1) Install Sonnet\n  2) Preview changes\n  3) Exit\n\n' "$ref" >&3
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

    local checkout="${XDG_DATA_HOME:-$HOME/.local/share}/sonnet/checkout"
    local reuse_checkout=false
    if [[ $choice == 1 && ( -e $checkout || -L $checkout ) ]]; then
        if [[ -f $checkout/Cargo.toml && -x $checkout/integrations/hyprland/desktop ]] &&
           grep -q 'version = "0.1.0-preview.3"' "$checkout/Cargo.toml" &&
           confirm "Reuse the existing Sonnet checkout at $checkout and continue setup?"; then
            reuse_checkout=true
        elif confirm "Move the existing Sonnet checkout aside and download the fixed release?"; then
            local old_checkout="${checkout}.before-sonnet-$(date +%Y%m%d%H%M%S)"
            mv -- "$checkout" "$old_checkout"
            printf 'Preserved the previous checkout at %s.\n' "$old_checkout" >&3
        else
            printf 'Sonnet checkout already exists at %s.\n' "$checkout" >&2
            exit 1
        fi
    fi

    local staging_parent=${TMPDIR:-/tmp}
    if [[ $choice == 1 ]]; then
        staging_parent=$(dirname -- "$checkout")
        mkdir -p -- "$staging_parent"
    fi
    stage=$(mktemp -d -- "$staging_parent/.sonnet-install.XXXXXXXX")
    trap 'rm -rf -- "$stage"' EXIT

    if [[ $choice == 1 ]]; then
        local package_status=0
        install_dependencies "$stage" || package_status=$?
        if (( package_status == 2 )); then
            printf 'Installation cancelled.\n' >&3
            exit 0
        fi
        if (( package_status != 0 )); then exit "$package_status"; fi
        hash -r
    fi

    local tool
    local -a dependencies=(git python3)
    if [[ $choice == 1 ]]; then
        dependencies+=(cargo rustc cc make pkg-config Hyprland hyprctl qs gio gdbus
                       wl-paste wl-copy cliphist grim slurp kitty wpctl pactl pw-play notify-send)
        if [[ ! -f $stage/bundled-tools ]]; then dependencies+=(awww awww-daemon wal); fi
    fi
    local -a missing=()
    for tool in "${dependencies[@]}"; do
        if ! command -v "$tool" >/dev/null; then missing+=("$tool"); fi
    done
    if (( ${#missing[@]} )); then
        printf 'Missing tools: %s\nSee https://github.com/endlevell/sonnet/blob/main/docs/SETUP.md#prerequisites\n' "${missing[*]}" >&2
        exit 1
    fi

    local source_dir=$checkout
    if ! $reuse_checkout; then
        source_dir=$stage/source
        local repository=https://github.com/endlevell/sonnet.git
        if [[ $ref == main ]]; then
            git clone --depth 1 --branch main "$repository" "$source_dir"
        else
            git init -q "$source_dir"
            git -C "$source_dir" remote add origin "$repository"
            git -C "$source_dir" fetch --depth 1 origin "refs/tags/$ref:refs/tags/$ref"
            git -C "$source_dir" checkout -q --detach "refs/tags/$ref"
        fi
    fi
    printf 'Source commit: %s\n' "$(git -C "$source_dir" rev-parse HEAD)" >&3
    "$source_dir/integrations/hyprland/desktop" setup preview
    if [[ $choice != 1 ]]; then exit 0; fi

    if ! confirm "Install to $checkout and apply the Sonnet profile?"; then
        printf 'Installation cancelled.\n' >&3
        exit 0
    fi

    cd -- "$source_dir"
    printf '\nBuilding Sonnet…\n'
    cargo build --locked --release --bins --target-dir target
    if [[ -f $stage/bundled-tools ]]; then bundled_tools "$source_dir" "$stage"; fi
    if ! $reuse_checkout; then
        mv -T -n -- "$source_dir" "$checkout"
        if [[ -e $source_dir ]]; then
            printf 'Another checkout appeared at %s. Installation stopped.\n' "$checkout" >&2
            exit 1
        fi
    fi
    cd -- "$checkout"
    if [[ -f $stage/bundled-tools ]]; then export PATH="$checkout/.sonnet-tools/bin:$PATH"; fi
    printf '\nApplying the Sonnet desktop profile…\n'
    ./integrations/hyprland/desktop setup install
    if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && -n ${WAYLAND_DISPLAY:-} ]]; then
        printf '\nSonnet is active. No logout or reboot is required.\n'
    else
        printf '\nLog in to Hyprland to start Sonnet.\n'
    fi
)

install_sonnet "$@"
