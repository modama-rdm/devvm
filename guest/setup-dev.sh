#!/bin/bash
# Runs inside the VM (run by `devvm setup-dev`): git identity, Claude Code, and the tools
# of the kaizen:hallway-test skill for judging a terminal by eye (Xvfb, xterm, xdotool,
# ImageMagick), the kaizen plugin of the author's skills (github.com/uellue/skills) and
# the two companions it recommends: Matt Pocock's skills (github.com/mattpocock/skills)
# and OpenSpec (github.com/Fission-AI/OpenSpec) with Node.js, telemetry off.
# Usage: setup-dev.sh GIT_USER_NAME GIT_USER_EMAIL [--parts LIST] [--claude-token-stdin]
# --parts: the parts to install, comma-separated, of git, screenshots, claude, kaizen,
# mattpocock, openspec; the others are skipped (default: all; `devvm setup-dev` resolves
# its --parts and DEVVM_SETUP_DEV_PARTS into this list, uellue-bot/devvm#39).
# With --claude-token-stdin, a Claude Code token (from `claude setup-token` on the host)
# is read from stdin and exported as CLAUDE_CODE_OAUTH_TOKEN to the VM user's shells.
set -euo pipefail

user_name=${1:-} user_email=${2:-}
shift $(($# < 2 ? $# : 2))
parts=git,screenshots,claude,kaizen,mattpocock,openspec token_stdin=
while [ $# -gt 0 ]; do
    case $1 in
        --parts) parts=$2; shift 2 ;;
        --claude-token-stdin) token_stdin=1; shift ;;
        *) echo "setup-dev.sh: unknown argument $1" >&2; exit 1 ;;
    esac
done
want() { case ",$parts," in *",$1,"*) ;; *) return 1 ;; esac; }

if want git; then
    [ -z "$user_name" ] || git config --global user.name "$user_name"
    [ -z "$user_email" ] || git config --global user.email "$user_email"
fi

if [ -n "$token_stdin" ]; then
    token_file=~/.config/devvm/claude-oauth-token
    mkdir -p "$(dirname "$token_file")"
    (umask 077 && tr -d '[:space:]' > "$token_file")
    [ -s "$token_file" ] || { echo "Empty Claude Code token" >&2; exit 1; }
    # At the top of .bashrc, before its early return for non-interactive shells: also
    # commands run with `devvm ssh CMD` get the token. Login shells source .bashrc too.
    # shellcheck disable=SC2016  # expanded by .bashrc, not here
    line='[ -r ~/.config/devvm/claude-oauth-token ] && export CLAUDE_CODE_OAUTH_TOKEN="$(cat ~/.config/devvm/claude-oauth-token)"  # devvm setup-dev'
    touch ~/.bashrc
    if ! grep -qF 'export CLAUDE_CODE_OAUTH_TOKEN=' ~/.bashrc; then
        rc=$(cat ~/.bashrc)
        printf '%s\n%s\n' "$line" "$rc" > ~/.bashrc
    fi
    echo "Claude Code token installed in $token_file"
fi

# The tools of claude and openspec go into ~/.local/bin. Debian's ~/.profile adds it to
# the PATH only in login shells and only if it existed at login [#13]; at the top of
# .bashrc like the token above, so that every later shell and `devvm ssh CMD` find them.
# With ~/bin and the guard against a second copy as in Fedora's .bashrc. [owner, 2026-12-07]
if want claude || want openspec; then
    # shellcheck disable=SC2016  # expanded by .bashrc, not here
    line='[[ "$PATH" =~ "$HOME/.local/bin:$HOME/bin:" ]] || export PATH="$HOME/.local/bin:$HOME/bin:$PATH"  # devvm setup-dev'
    touch ~/.bashrc
    if ! grep -qF "$line" ~/.bashrc; then
        rc=$(cat ~/.bashrc)
        printf '%s\n%s\n' "$line" "$rc" > ~/.bashrc
    fi
fi

# The tools by the package tool of the guest's family, from /etc/os-release (Werkstatt's
# change "distros", decisions 10 and 11); stdin from /dev/null, as stdin may carry the
# token above
if want screenshots; then
    os_id=$(. /etc/os-release && echo " ${ID:-} ${ID_LIKE:-} ")
    missing=()
    case $os_id in
        *" debian "*|*" ubuntu "*)
            for p in xvfb xterm xdotool imagemagick; do
                dpkg -s "$p" > /dev/null 2>&1 || missing+=("$p")
            done
            if [ ${#missing[@]} -gt 0 ]; then
                sudo apt-get update -qq < /dev/null
                sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${missing[@]}" < /dev/null
            fi ;;
        *" rhel "*|*" fedora "*)
            for p in xorg-x11-server-Xvfb xterm xdotool ImageMagick; do
                rpm -q "$p" > /dev/null 2>&1 || missing+=("$p")
            done
            if [ ${#missing[@]} -gt 0 ]; then
                # xdotool and ImageMagick come from EPEL, some of their dependencies from CRB
                if ! rpm -q epel-release > /dev/null 2>&1; then
                    sudo dnf install -y -q epel-release < /dev/null
                fi
                sudo crb enable < /dev/null > /dev/null
                available=() none=()
                for p in "${missing[@]}"; do
                    if dnf -q list --available "$p" > /dev/null 2>&1; then available+=("$p"); else none+=("$p"); fi
                done
                [ ${#available[@]} -eq 0 ] || sudo dnf install -y -q "${available[@]}" < /dev/null
                # Rocky 10 has no Xvfb and no xdotool, not even in EPEL
                [ ${#none[@]} -eq 0 ] ||
                    echo "No package of ${none[*]} for this guest: the kaizen hallway test by eye cannot run in this VM."
            fi ;;
        *)
            echo "setup-dev installs packages with apt or dnf, and this guest ($os_id) has neither family;" \
                "install Xvfb, xterm, xdotool and ImageMagick yourself for the kaizen hallway test by eye." ;;
    esac
fi

claude=$HOME/.local/bin/claude
if want claude; then
    if [ ! -x "$claude" ]; then
        curl -fsSL https://claude.ai/install.sh | bash
    fi
    "$claude" --version
fi

# Dieter Weber's personal skills, at user scope; skipped when already installed
if want kaizen && ! "$claude" plugin list 2> /dev/null | grep -q 'kaizen@uellue'; then
    "$claude" plugin marketplace add uellue/skills < /dev/null
    "$claude" plugin install kaizen@uellue --scope user < /dev/null
fi

# The companions kaizen recommends; Matt Pocock's skills at user scope like kaizen
if want mattpocock && ! "$claude" plugin list 2> /dev/null | grep -q 'mattpocock-skills@mattpocock'; then
    "$claude" plugin marketplace add mattpocock/skills < /dev/null
    "$claude" plugin install mattpocock-skills@mattpocock --scope user < /dev/null
fi

want openspec || exit 0
# OpenSpec needs Node.js >= 22.12; Debian 13's is older. The latest 22 LTS from
# nodejs.org, checksum verified, into ~/.local (no root, no apt source); the guest is amd64.
if [ ! -x "$HOME/.local/bin/node" ]; then
    version=$(curl -fsS https://nodejs.org/dist/index.json |
        python3 -c 'import json, sys; print(next(r["version"] for r in json.load(sys.stdin) if r["version"].startswith("v22.") and r["lts"]))')
    tarball=node-$version-linux-x64.tar.xz
    download=$(mktemp -d)
    curl -fsSo "$download/$tarball" "https://nodejs.org/dist/$version/$tarball"
    curl -fsSo "$download/SHASUMS256.txt" "https://nodejs.org/dist/$version/SHASUMS256.txt"
    (cd "$download" && grep " $tarball\$" SHASUMS256.txt | sha256sum -c --quiet -)
    mkdir -p ~/.local/lib/nodejs ~/.local/bin
    tar -xJf "$download/$tarball" -C ~/.local/lib/nodejs
    rm -r -- "${download:?}"
    for b in node npm npx; do
        ln -sfn "$HOME/.local/lib/nodejs/node-$version-linux-x64/bin/$b" ~/.local/bin/$b
    done
fi
# npm and openspec start with `env node`
export PATH=$HOME/.local/bin:$PATH
node --version

# Telemetry is on unless this is set; at the top of .bashrc like the token above, so that
# non-interactive shells and Claude Code started from them get it too
export OPENSPEC_TELEMETRY=0
touch ~/.bashrc
if ! grep -qF 'export OPENSPEC_TELEMETRY=0' ~/.bashrc; then
    rc=$(cat ~/.bashrc)
    printf '%s\n%s\n' 'export OPENSPEC_TELEMETRY=0  # devvm setup-dev' "$rc" > ~/.bashrc
fi
if [ ! -x "$HOME/.local/bin/openspec" ]; then
    npm config set prefix "$HOME/.local"
    npm install -g --no-fund @fission-ai/openspec < /dev/null
fi
openspec --version
