#!/bin/bash
# container/devvm-start, the first process tini runs in a container machine (Werkstatt's
# change "containers", decision 4; review 1, finding 3): cloud-init's stages until they have
# finished, not only begun; the seed's user-data removed once the host key is installed; a
# clear message where sshd cannot start. Run with DEVVM_START_ROOT, a folder that stands for
# the container's /, and stubs of cloud-init and sshd that log their calls.
# shellcheck disable=SC2016,SC2317  # SC2016: the stubs' text expands when they run; SC2317: called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

START=$ROOT/container/devvm-start

# The container's files, and stubs: cloud-init's init writes the host key unless
# $TMP/init-fails; while $TMP/final-killed, the final stage kills the background stages
# half-way, as a stop of the container does
start_stubs() {
    R=$TMP/root
    mkdir -p "$R/var/lib/cloud/seed/nocloud" "$R/etc/ssh" "$R/usr/sbin" "$R/var/log" "$TMP/bin"
    echo "private key" > "$R/var/lib/cloud/seed/nocloud/user-data"
    cat > "$TMP/bin/cloud-init" << 'EOF'
#!/bin/sh
echo "cloud-init $*" >> "$TMP/calls"
case "$*" in
    "init") [ -e "$TMP/init-fails" ] || : > "$DEVVM_START_ROOT/etc/ssh/ssh_host_ed25519_key" ;;
    "modules --mode=final") [ ! -e "$TMP/final-killed" ] || { kill -9 "$PPID"; exit 137; } ;;
esac
exit 0
EOF
    printf '#!/bin/sh\necho "sshd $*" >> "$TMP/calls"\n' > "$R/usr/sbin/sshd"
    chmod +x "$TMP/bin/cloud-init" "$R/usr/sbin/sshd"
    export TMP
}
start() {   # runs the script, waits for its background stages; status in RC
    RC=0
    DEVVM_START_ROOT=$R PATH=$TMP/bin:$PATH sh "$START" > "$TMP/out" 2>&1 || RC=$?
    for _ in $(seq 50); do
        grep -q -- "--mode=final" "$TMP/calls" 2> /dev/null && break
        sleep 0.1
    done
    sleep 0.2
}

test_a_first_start_provisions_and_a_second_runs_sshd_only() {
    start_stubs
    start
    assert_eq "$RC" 0 "$(cat "$TMP/out")"
    assert_eq "$(grep -c '^cloud-init' "$TMP/calls")" 4 "stages: $(cat "$TMP/calls")"
    [ ! -e "$R/var/lib/cloud/seed/nocloud/user-data" ] || fail "user-data with the private key stayed"
    : > "$TMP/calls"
    start
    assert_eq "$(cat "$TMP/calls")" "sshd -D -e"
}

# Finding 3 (a): the init stages did not finish; the next start runs them again
test_unfinished_init_stages_run_again_and_sshd_says_why() {
    start_stubs
    touch "$TMP/init-fails"
    start
    [ "$RC" != 0 ] || fail "started without a host key"
    assert_contains "$(cat "$TMP/out")" "no SSH host key"
    assert_not_contains "$(cat "$TMP/calls")" "sshd"
    [ -e "$R/var/lib/cloud/seed/nocloud/user-data" ] || fail "user-data removed before the key was installed"
    rm "$TMP/init-fails"
    : > "$TMP/calls"
    start
    assert_eq "$RC" 0 "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/calls")" "cloud-init init --local"
    assert_contains "$(cat "$TMP/calls")" "sshd -D -e"
    [ ! -e "$R/var/lib/cloud/seed/nocloud/user-data" ] || fail "user-data stayed"
}

# Finding 3 (b): the machine stopped during the config and final stages; they run again
test_unfinished_final_stages_run_again() {
    start_stubs
    touch "$TMP/final-killed"
    start
    rm "$TMP/final-killed"
    : > "$TMP/calls"
    start
    assert_contains "$(cat "$TMP/calls")" "cloud-init modules --mode=config"
    assert_contains "$(cat "$TMP/calls")" "cloud-init modules --mode=final"
    assert_not_contains "$(cat "$TMP/calls")" "cloud-init init"
    assert_contains "$(cat "$R/var/log/cloud-init-output.log")" "stopped while cloud-init's config and final stages ran"
    : > "$TMP/calls"
    start
    assert_eq "$(cat "$TMP/calls")" "sshd -D -e"
}

run_tests
