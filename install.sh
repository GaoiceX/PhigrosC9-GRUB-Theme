#!/usr/bin/env bash
set -euo pipefail

THEME_NAME="phigros-c9"
SCRIPT_PATH="$(readlink -f -- "${BASH_SOURCE[0]}")"
SRC_DIR="$(dirname -- "$SCRIPT_PATH")"
ORIGINAL_ARGS=("$@")

THEMES_DIR="${GRUB_THEMES_DIR:-}"
GRUB_CFG="${GRUB_CFG:-}"
THEME_DEFAULTS="${GRUB_DEFAULTS:-/etc/default/grub}"
GFXMODE=""

ASSUME_YES=0
DO_REGEN=1
DO_UNINSTALL=0
DO_CHECK=0
DRY_RUN=0
REMOVE_QUIET_SPLASH=0
SECUREBOOT_CHECK=1

if [ -t 1 ]; then
    C_BOLD=$'\033[1m'; C_CYAN=$'\033[1;36m'; C_YELLOW=$'\033[1;33m'
    C_RED=$'\033[1;31m'; C_GREEN=$'\033[1;32m'; C_RESET=$'\033[0m'
else
    C_BOLD=""; C_CYAN=""; C_YELLOW=""; C_RED=""; C_GREEN=""; C_RESET=""
fi

log()  { printf '%s==>%s %s\n' "$C_CYAN" "$C_RESET" "$*"; }
ok()   { printf '%s  ok%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%swarning:%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
err()  { printf '%serror:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()  { err "$*"; exit 1; }

usage() {
    cat <<EOF
${C_BOLD}Phigros C9 GRUB theme installer${C_RESET}

Usage: sudo ./install.sh [OPTIONS]

Options:
  -y, --yes            Do not ask for confirmation
      --uninstall      Remove the installed theme and its GRUB_THEME entry
      --check          Only validate the theme files, change nothing
      --dry-run        Print the actions without executing them
      --no-regen       Install but do not run update-grub / grub-mkconfig
      --name NAME      Theme directory name (default: $THEME_NAME)
      --themes-dir DIR GRUB themes directory (default: auto-detected)
      --grub-cfg FILE  GRUB config file to regenerate (default: auto-detected)
      --gfxmode MODE   Also set GRUB_GFXMODE, e.g. 1920x1080
      --verbose-boot   Remove "quiet" and "splash" from the kernel command line
                       (alias: --remove-quiet-splash)
  -h, --help           Show this help

Environment:
  GRUB_THEMES_DIR      Same as --themes-dir
  GRUB_CFG             Same as --grub-cfg
  GRUB_DEFAULTS        Alternative GRUB defaults file (default: /etc/default/grub)

The theme is installed to <themes-dir>/<name> and GRUB_THEME is set to
<themes-dir>/<name>/theme.txt in $THEME_DEFAULTS.
A backup of that file is kept as $THEME_DEFAULTS.<name>.bak.
EOF
}


while [ $# -gt 0 ]; do
    case "$1" in
        -y|--yes)        ASSUME_YES=1 ;;
        --uninstall)     DO_UNINSTALL=1 ;;
        --check)         DO_CHECK=1 ;;
        --dry-run)       DRY_RUN=1 ;;
        --no-regen)      DO_REGEN=0 ;;
        --name)          [ $# -ge 2 ] || die "--name needs a value"; THEME_NAME="$2"; shift ;;
        --name=*)        THEME_NAME="${1#*=}" ;;
        --themes-dir)    [ $# -ge 2 ] || die "--themes-dir needs a value"; THEMES_DIR="$2"; shift ;;
        --themes-dir=*)  THEMES_DIR="${1#*=}" ;;
        --grub-cfg)      [ $# -ge 2 ] || die "--grub-cfg needs a value"; GRUB_CFG="$2"; shift ;;
        --grub-cfg=*)    GRUB_CFG="${1#*=}" ;;
        --gfxmode)       [ $# -ge 2 ] || die "--gfxmode needs a value"; GFXMODE="$2"; shift ;;
        --gfxmode=*)     GFXMODE="${1#*=}" ;;
        --verbose-boot|--remove-quiet-splash) REMOVE_QUIET_SPLASH=1 ;;
        -h|--help)       usage; exit 0 ;;
        *)               die "unknown option: $1 (try --help)" ;;
    esac
    shift
done

[ -n "$THEME_NAME" ] || die "theme name must not be empty"

if [ "$EUID" -ne 0 ] && [ "$DO_CHECK" -eq 0 ] && [ "$DRY_RUN" -eq 0 ] \
   && [ "${PHIGROS_GRUB_ELEVATED:-0}" != "1" ]; then
    command -v sudo >/dev/null 2>&1 || die "root privileges are required; re-run as root."
    log "Root privileges required, re-running with sudo"
    exec sudo -E env PHIGROS_GRUB_ELEVATED=1 bash "$SCRIPT_PATH" "${ORIGINAL_ARGS[@]}"
fi


detect_grub() {
    if [ -z "$THEMES_DIR" ] || [ -z "$GRUB_CFG" ]; then
        if [ -e /boot/grub2/grub.cfg ] || command -v grub2-mkconfig >/dev/null 2>&1; then
            : "${THEMES_DIR:=/boot/grub2/themes}"
            : "${GRUB_CFG:=/boot/grub2/grub.cfg}"
        elif [ -d /boot/grub ] || command -v update-grub >/dev/null 2>&1 \
             || command -v grub-mkconfig >/dev/null 2>&1; then
            : "${THEMES_DIR:=/boot/grub/themes}"
            : "${GRUB_CFG:=/boot/grub/grub.cfg}"
        else
            die "could not locate GRUB. Use --themes-dir and --grub-cfg."
        fi
    fi

    if [ -z "$GRUB_CFG" ]; then
        die "could not determine the GRUB config file. Use --grub-cfg."
    fi

    if command -v update-grub >/dev/null 2>&1 \
       && { [ "$GRUB_CFG" = "/boot/grub/grub.cfg" ] || [ "$GRUB_CFG" = "/boot/grub2/grub.cfg" ]; }; then
        REGEN=(update-grub)
    elif command -v grub2-mkconfig >/dev/null 2>&1; then
        REGEN=(grub2-mkconfig -o "$GRUB_CFG")
    elif command -v grub-mkconfig >/dev/null 2>&1; then
        REGEN=(grub-mkconfig -o "$GRUB_CFG")
    else
        REGEN=()
        warn "no GRUB config generator found; skipping the post-install update"
        DO_REGEN=0
    fi
}

detect_grub
THEMES_DIR="$(readlink -m -- "$THEMES_DIR")"
DEST="$THEMES_DIR/$THEME_NAME"
THEME_TXT="$DEST/theme.txt"
DEFAULTS_BACKUP="$THEME_DEFAULTS.$THEME_NAME.bak"


run() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '    %s[dry-run]%s' "$C_YELLOW" "$C_RESET"
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

confirm() {
    [ "$ASSUME_YES" -eq 1 ] && return 0
    [ -t 0 ] || return 0
    local answer
    printf '%s [y/N] ' "$1"
    read -r answer
    case "$answer" in
        y|Y|yes|YES|Yes) return 0 ;;
        *) return 1 ;;
    esac
}

check_secure_boot() {
    [ "$SECUREBOOT_CHECK" -eq 1 ] || return 0
    command -v mokutil >/dev/null 2>&1 || return 0
    local state
    state="$(mokutil --sb-state 2>/dev/null || true)"
    case "$state" in
        *"SecureBoot enabled"*)
            warn "Secure Boot is enabled. This theme uses external fonts/images and"
            warn "may not load correctly. Disable Secure Boot in your UEFI settings."
            ;;
    esac
}

validate_theme() {
    local dir="$1" theme bg name found f missing=0

    theme="$dir/theme.txt"
    [ -f "$theme" ] || die "theme.txt not found in $dir"

    bg="$(sed -nE 's/^[[:space:]]*desktop-image:[[:space:]]*"([^"]+)".*/\1/p' "$theme" | head -n 1)"
    if [ -n "$bg" ]; then
        [ -f "$dir/$bg" ] || die "background image '$bg' referenced by theme.txt is missing"
        ok "background: $bg"
    fi

    if ! compgen -G "$dir/*.pf2" >/dev/null; then
        warn "no .pf2 fonts found in $dir; GRUB will use its default font"
        return 0
    fi

    while IFS= read -r name; do
        [ -n "$name" ] || continue
        found=0
        for f in "$dir"/*.pf2; do
            if grep -aqF -- "$name" "$f"; then
                found=1
                break
            fi
        done
        if [ "$found" -eq 1 ]; then
            ok "font: $name"
        else
            warn "font '$name' referenced by theme.txt is not inside any .pf2 file"
            missing=1
        fi
    done < <(grep -oE '(item_font|terminal-font|font)[[:space:]]*=[[:space:]]*"[^"]+"' "$theme" \
             | sed -E 's/.*"([^"]+)"$/\1/' | sort -u)

    [ "$missing" -eq 0 ]
}

sed_escape() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//&/\\&}"
    value="${value//|/\\|}"
    printf '%s' "$value"
}

set_defaults_entry() {
    local key="$1" value="$2" file="$THEME_DEFAULTS" escaped tmp
    escaped="$(sed_escape "$value")"

    if [ "$DRY_RUN" -eq 1 ]; then
        printf '    %s[dry-run]%s set %s="%s" in %s\n' \
               "$C_YELLOW" "$C_RESET" "$key" "$value" "$file"
        return 0
    fi

    [ -f "$file" ] || die "$file not found"
    tmp="$(mktemp "${file}.XXXXXX")"
    if grep -qE "^[[:space:]]*#?[[:space:]]*${key}=" "$file"; then
        sed -E "s|^[[:space:]]*#?[[:space:]]*${key}=.*|${key}=\"${escaped}\"|" \
            "$file" > "$tmp"
    else
        cp -a "$file" "$tmp"
        printf '\n%s="%s"\n' "$key" "$value" >> "$tmp"
    fi
    chmod --reference="$file" "$tmp"
    chown --reference="$file" "$tmp" 2>/dev/null || true
    mv -f "$tmp" "$file"
}

remove_quiet_splash() {
    local file="$THEME_DEFAULTS" raw token new
    local -a tokens=() kept=()

    [ -f "$file" ] || die "$file not found"

    raw="$(sed -nE 's/^[[:space:]]*GRUB_CMDLINE_LINUX_DEFAULT="(.*)"/\1/p' "$file" | tail -n 1)"
    if [ -z "$raw" ]; then
        raw="$(sed -nE 's/^[[:space:]]*GRUB_CMDLINE_LINUX_DEFAULT=(.*)$/\1/p' "$file" | tail -n 1)"
        raw="${raw%\"}"; raw="${raw#\"}"
    fi

    read -r -a tokens <<< "$raw"
    for token in "${tokens[@]}"; do
        case "$token" in
            quiet|splash) ;;
            *) kept+=("$token") ;;
        esac
    done

    if [ "${#kept[@]}" -eq "${#tokens[@]}" ]; then
        log "quiet/splash not present in GRUB_CMDLINE_LINUX_DEFAULT"
        return 0
    fi

    new="${kept[*]}"
    log "Removing quiet/splash from GRUB_CMDLINE_LINUX_DEFAULT"
    [ -n "$new" ] && log "Keeping kernel arguments: $new"
    set_defaults_entry GRUB_CMDLINE_LINUX_DEFAULT "$new"
}

backup_defaults() {
    [ -f "$THEME_DEFAULTS" ] || die "$THEME_DEFAULTS not found"
    if [ -e "$DEFAULTS_BACKUP" ]; then
        log "Keeping existing backup: $DEFAULTS_BACKUP"
        return 0
    fi
    log "Backing up $THEME_DEFAULTS -> $DEFAULTS_BACKUP"
    run cp -a "$THEME_DEFAULTS" "$DEFAULTS_BACKUP"
}

regenerate_grub() {
    if [ "$DO_REGEN" -eq 0 ]; then
        log "Skipping GRUB configuration update (--no-regen)"
        return 0
    fi
    log "Regenerating GRUB configuration: ${REGEN[*]}"
    run "${REGEN[@]}"
}


do_check() {
    log "Theme source: $SRC_DIR"
    log "Install target: $THEME_TXT"
    log "GRUB config:   $GRUB_CFG"
    validate_theme "$SRC_DIR"
    check_secure_boot
    ok "theme files look good"
}

do_install() {
    validate_theme "$SRC_DIR"
    check_secure_boot

    log "Theme:    $THEME_NAME"
    log "Source:   $SRC_DIR"
    log "Target:   $DEST"
    log "GRUB cfg: $GRUB_CFG"
    [ -n "$GFXMODE" ] && log "GFXMODE:  $GFXMODE"

    if [ "$DRY_RUN" -eq 0 ]; then
        confirm "Install this theme and update $THEME_DEFAULTS?" \
            || { log "Aborted."; exit 0; }
    fi

    backup_defaults

    if [ "$SRC_DIR" = "$DEST" ]; then
        log "Theme is already in place; skipping file copy"
    else
        log "Copying theme files"
        run mkdir -p -- "$THEMES_DIR"
        run cp -a -- "$SRC_DIR/." "$DEST/"
    fi

    if [ "$DRY_RUN" -eq 0 ]; then
        chmod -R a+rX "$DEST"
        chown -R root:root "$DEST" 2>/dev/null || true
    fi

    log "Pointing GRUB_THEME at $THEME_TXT"
    set_defaults_entry GRUB_THEME "$THEME_TXT"
    [ -n "$GFXMODE" ] && set_defaults_entry GRUB_GFXMODE "$GFXMODE"
    [ "$REMOVE_QUIET_SPLASH" -eq 1 ] && remove_quiet_splash

    regenerate_grub

    if [ "$DRY_RUN" -eq 1 ]; then
        log "Dry run complete; nothing was changed."
        return 0
    fi

    printf '\n%sTheme installed.%s\n' "$C_GREEN" "$C_RESET"
    printf '  theme:  %s\n' "$THEME_TXT"
    printf '  backup: %s\n' "$DEFAULTS_BACKUP"
    [ "$REMOVE_QUIET_SPLASH" -eq 1 ] && printf '  boot:   quiet/splash disabled\n'
    printf '\nReboot to see the new boot menu:\n  sudo reboot\n'
}

do_uninstall() {
    if [ "$DRY_RUN" -eq 0 ]; then
        confirm "Remove the theme from $DEST and its GRUB_THEME entry?" \
            || { log "Aborted."; exit 0; }
    fi

    if [ -d "$DEST" ]; then
        log "Removing $DEST"
        run rm -rf -- "$DEST"
    else
        warn "theme is not installed at $DEST"
    fi

    if [ -f "$THEME_DEFAULTS" ] && [ "$DRY_RUN" -eq 0 ]; then
        local line="GRUB_THEME=\"$THEME_TXT\"" tmp
        if grep -qxF -- "$line" "$THEME_DEFAULTS"; then
            log "Commenting out the GRUB_THEME entry"
            tmp="$(mktemp "${THEME_DEFAULTS}.XXXXXX")"
            awk -v line="$line" \
                '{ if ($0 == line) print "#" $0; else print }' \
                "$THEME_DEFAULTS" > "$tmp"
            chmod --reference="$THEME_DEFAULTS" "$tmp"
            chown --reference="$THEME_DEFAULTS" "$tmp" 2>/dev/null || true
            mv -f "$tmp" "$THEME_DEFAULTS"
        else
            warn "GRUB_THEME in $THEME_DEFAULTS no longer points to this theme; left unchanged"
        fi
    elif [ "$DRY_RUN" -eq 1 ]; then
        log "Would comment out GRUB_THEME=\"$THEME_TXT\" in $THEME_DEFAULTS"
    fi

    regenerate_grub

    if [ "$DRY_RUN" -eq 1 ]; then
        log "Dry run complete; nothing was changed."
        return 0
    fi

    printf '\n%sTheme removed.%s\n' "$C_GREEN" "$C_RESET"
    if [ -e "$DEFAULTS_BACKUP" ]; then
        printf 'The pre-install GRUB defaults were kept at:\n  %s\n' "$DEFAULTS_BACKUP"
        printf 'Restore them manually if you need the previous settings back.\n'
    fi
    printf '\nReboot to return to the default boot menu:\n  sudo reboot\n'
}


if [ "$DO_CHECK" -eq 1 ]; then
    do_check
elif [ "$DO_UNINSTALL" -eq 1 ]; then
    do_uninstall
else
    do_install
fi
