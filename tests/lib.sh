# shellcheck shell=bash disable=SC2034  # DEVVM, ROOT: used by the test files
# Test helpers, sourced by the test files. A test file defines functions test_*,
# sources this file and ends with: run_tests
# Each test runs in a subshell with errexit, in a fresh environment (setup_env), and
# passes unless it fails or exits non-zero. Output is shown for failing tests only.
# Exit code 77 skips a test (as automake does), e.g. when a prerequisite is missing.

# setup_env replaces HOME; the e2e tests read the real site settings from here
REAL_HOME=$HOME
# Likewise for the e2e settings, which setup_env would unset with the other DEVVM_*
E2E_POOL_DIR=${DEVVM_E2E_POOL_DIR:-}
E2E_REQUIRED=${DEVVM_E2E_REQUIRED:-}
# The guest of the e2e test (default: devvm's), e.g. DEVVM_E2E_IMAGE=rocky:9 in a CI job
E2E_IMAGE=${DEVVM_E2E_IMAGE:-}
TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$TESTS_DIR")
DEVVM=$ROOT/devvm

fail() { echo "FAIL: $*" >&2; exit 1; }
skip() { echo "SKIP: $*" >&2; exit 77; }

assert_eq() {   # ACTUAL EXPECTED [WHAT]
    [ "$1" = "$2" ] || fail "${3:-value}: expected [$2], got [$1]"
}
assert_contains() {   # HAYSTACK NEEDLE
    case "$1" in *"$2"*) ;; *) fail "expected [$2] in: $1" ;; esac
}
assert_not_contains() {
    case "$1" in *"$2"*) fail "unexpected [$2] in: $1" ;; esac
}
# For a stub of qemu-img that makes a disk: create asks qemu-img info for the image's size
# first (image_disk_check); this answers it with a small image and returns 0 for info only
qemu_img_info() { [ "$1" = info ] && echo "virtual size: 3 GiB (3221225472 bytes)"; }
# Runs CMD... in a subshell, which must fail; its output goes to $TMP/out
assert_fails() {
    if ( "$@" ) > "$TMP/out" 2>&1; then
        fail "expected to fail: $* (output: $(cat "$TMP/out"))"
    fi
}

git_q() { git -c user.name=Test -c user.email=test@example.invalid "$@"; }

# N10: FILE, written by root in a machine, is not root's on the host: if it exists, it is
# owned by another user than root, and setgid only to another group than root's
no_setuid_root() {   # FILE
    local s
    [ -e "$1" ] || return 0
    s=$(stat -c '%u %g %A' "$1")
    echo "on the host: $s $1"
    [ "${s%% *}" != 0 ] || fail "owned by root on the host: $s $1"
    case $s in
        *" 0 "??????[sS]*) fail "setgid to root's group on the host: $s $1" ;;
    esac
}

# The passphrase of the tests' key: a throw-away key in the test's own folder, so no secret
TEST_KEY_PASSPHRASE=devvm-test-passphrase

# The tests' key into a fresh ssh-agent of this shell, its passphrase given by SSH_ASKPASS
key_to_agent() {
    eval "$(ssh-agent -s)" > /dev/null
    printf '#!/bin/sh\necho %s\n' "$TEST_KEY_PASSPHRASE" > "$TMP/askpass"
    chmod 700 "$TMP/askpass"
    SSH_ASKPASS=$TMP/askpass SSH_ASKPASS_REQUIRE=force ssh-add -q "$TMP/key" < /dev/null
}

# A command at a pseudo terminal without ssh-agent, the passphrase typed whenever ssh asks:
# its output in $TMP/pty.out, "prompts=N rc=R" in $TMP/pty.status
at_a_terminal_without_agent() {   # SECONDS COMMAND [ARG...]
    local limit=$1
    shift
    # Without an agent and without SSH_ASKPASS: ssh asks at the terminal, as for a person
    env -u SSH_AUTH_SOCK -u SSH_AGENT_PID -u SSH_ASKPASS -u SSH_ASKPASS_REQUIRE python3 -I "$ROOT/tests/pty_drive.py" "$limit" \
        "$TEST_KEY_PASSPHRASE" "$@" > "$TMP/pty.out" 2> "$TMP/pty.status" || true
}

# The e2e step of uellue-bot/werkstatt#114 on the current machine: a person at a terminal
# whose key is not in an ssh-agent. Each command ends within its limit (none waits on a
# prompt it cannot show) and asks at most once
without_agent_at_a_terminal() {
    local c limit status
    echo "--- without ssh-agent, at a terminal: ssh, wait, setup-dev ask for the passphrase at most once"
    for c in "ssh true:60:1" "wait:120:0" "setup-dev:900:1"; do
        limit=${c#*:} limit=${limit%%:*}
        # shellcheck disable=SC2086  # the command's words
        at_a_terminal_without_agent "$limit" "$DEVVM" ${c%%:*}
        status=$(tail -n 1 "$TMP/pty.status")
        case $status in
            "prompts=0 rc=0"|"prompts=1 rc=0") ;;
            *) fail "${c%%:*} without ssh-agent: $status: $(tail -n 20 "$TMP/pty.out")" ;;
        esac
        [ "${c##*:}" = 0 ] || [ "$status" = "prompts=1 rc=0" ] ||
            fail "${c%%:*} without ssh-agent did not ask for the passphrase: $status"
    done
}

# A fresh HOME with site settings and a key, and a project repository on branch main
# as the current directory; nothing of the caller's DEVVM_* settings
setup_env() {
    local v
    for v in $(compgen -v DEVVM_ || true); do unset "$v"; done
    TMP=$(mktemp -d)
    # Searchable by others, as the folders above a pool must be for create
    # (uellue-bot/devvm#27, point 2); mktemp makes it 0700
    chmod o+x "$TMP"
    export HOME=$TMP/home
    mkdir -p "$HOME/.config/devvm" "$TMP/pool" "$TMP/repo"
    # A key that needs a passphrase, as a person's does: a test that passes only because the
    # key has none would miss what the prompt breaks (uellue-bot/werkstatt#114)
    ssh-keygen -q -t ed25519 -N "$TEST_KEY_PASSPHRASE" -C test -f "$TMP/key"
    cat > "$HOME/.config/devvm/site.env" <<EOF
DEVVM_POOL_DIR=$TMP/pool
DEVVM_SSH_PUBKEY_FILE=$TMP/key.pub
EOF
    # No test reaches the host's Podman or Docker: devvm finds them not installed (exit
    # 127, as the shell's for a missing command), unless a test stubs them
    # shellcheck disable=SC2317  # called by devvm
    podman() { return 127; }
    # shellcheck disable=SC2317  # called by devvm
    docker() { return 127; }
    export -f podman docker
    # Nor the host's virtiofsd: devvm, sourced, serves no share itself (tests/unit/shares.sh
    # asks again, with a fake virtiofsd)
    OWN_VIRTIOFSD=no
    # Nor the host's AppArmor: no kernel feature, no rule files (tests/unit/shares.sh sets
    # them where it asks)
    SHARE_AA_FEATURES=$TMP/apparmor-features SHARE_AA_DIR=$TMP/apparmor.d
    cd "$TMP/repo"
    git_q init -q -b main
    git_q commit -q --allow-empty -m init
}

# Each test reads nothing from the terminal of the person running it: create asks there
# (uellue-bot/devvm#22); a test that needs a terminal plays one with script(1)
# TESTS_JOBS=N runs up to N tests of the file at a time, each in its own environment as above,
# and reports them in the same order (tests/run.sh sets it for the unit tests; the e2e tests
# share the machine's VMs and run one at a time).
run_tests() {
    local t out rc failed=0 passed=0 skipped=0 results='' running=0
    if [ "${TESTS_JOBS:-1}" -gt 1 ] && [ -z "${TESTS_VERBOSE:-}" ]; then
        results=$(mktemp -d)
        trap 'rm -rf "${results:?}"; exit 130' INT TERM
        for t in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do
            if [ "$running" -ge "$TESTS_JOBS" ]; then
                wait -n || true
                running=$((running - 1))
            fi
            (
                set +e
                # An interrupt becomes an exit, so that the EXIT trap removes the test's folder
                out=$(set -e; setup_env; trap 'rm -rf "$TMP"' EXIT; trap 'exit 130' INT TERM
                      "$t" 2>&1 < /dev/null)
                echo $? > "$results/$t.rc"
                printf '%s' "$out" > "$results/$t.out"
            ) &
            running=$((running + 1))
        done
        wait || true
        trap - INT TERM
    fi
    for t in $(declare -F | awk '$3 ~ /^test_/ {print $3}'); do
        # Not in a condition: there, errexit would be off in the subshell
        set +e
        if [ -n "$results" ]; then
            rc=$(cat "$results/$t.rc" 2>/dev/null || echo 1)
            out=$(cat "$results/$t.out" 2>/dev/null)
        elif [ -n "${TESTS_VERBOSE:-}" ]; then
            # Long tests: their output as it comes
            echo "  ...   $t"
            (set -e; setup_env; trap 'rm -rf "$TMP"' EXIT; "$t") < /dev/null 2>&1 | sed -u 's/^/        /'
            rc=${PIPESTATUS[0]}
            out=
        else
            out=$(set -e; setup_env; trap 'rm -rf "$TMP"' EXIT; "$t" 2>&1 < /dev/null)
            rc=$?
        fi
        set -e
        case $rc in
            0) passed=$((passed + 1)); echo "  ok    $t" ;;
            77) skipped=$((skipped + 1)); echo "  skip  $t: ${out##*SKIP: }" ;;
            *) failed=$((failed + 1)); echo "  FAIL  $t (exit $rc)"; printf '        %s\n' "${out//$'\n'/$'\n'        }" ;;
        esac
    done
    [ -z "$results" ] || rm -rf "${results:?}"
    echo "  $(basename "$0"): $passed passed, $failed failed, $skipped skipped"
    [ "$failed" -eq 0 ]
}
