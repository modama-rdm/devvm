#!/bin/bash
# Real machines in containers (Werkstatt's change "containers"), one with rootless Podman
# and one with Docker, through their life: create (the image is built on the first run),
# ls -a with the column BACKEND, ssh, provisioning, a shared folder and a volume whose
# files belong to the host user (E91), cp, push and fetch, test (refused with a reset,
# run with --no-reset), the refusal of snapshots, stop, start, destroy. Then an agent
# machine with Podman, made from a local remote (E95).
#
# Needs Podman (rootless, with /etc/subuid entries) and Docker (a member of the group
# docker); the image of devvm's Containerfile is built from docker.io/library/debian:13,
# which needs the network. Host keys go to the test's own pool; the machine uses a fresh
# key, served by its own ssh-agent.
# shellcheck disable=SC1090,SC2031  # SC2031: the runner sets HOME, TMP in a subshell
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"
TESTS_VERBOSE=1

step() { echo "--- $*"; }

# A missing prerequisite skips the test, unless DEVVM_E2E_REQUIRED is set: then it fails
unmet() {
    if [ -n "$E2E_REQUIRED" ]; then fail "$*"; else skip "$*"; fi
}

# The real tools, not lib.sh's stand-ins for tools that are not installed. Rootless
# Podman keeps its images and containers under the real home, not the test's HOME.
real_tool() {   # TOOL
    unset -f podman docker
    export XDG_DATA_HOME=$REAL_HOME/.local/share XDG_CONFIG_HOME=$REAL_HOME/.config
    command -v "$1" > /dev/null || unmet "$1 is not installed"
    "$1" info > /dev/null 2>&1 || unmet "$1 does not answer ($1 info failed)"
}

# One machine through its life with TOOL
lifecycle() {   # TOOL
    local tool=$1 name out rc u
    real_tool "$tool"
    name=devvm-e2e-$tool-$RANDOM-main
    mkdir .devvm "$TMP/data"
    cat > .devvm/config.env <<EOF
DEVVM_VM_PREFIX=${name%main}
DEVVM_BACKEND=$tool
DEVVM_PACKAGES="git docker.io"
DEVVM_VCPUS=2
DEVVM_RAM_MB=2048
DEVVM_SHARE_WORKSPACE=0
DEVVM_TEST_COMMAND=./run.sh
DEVVM_MOUNTS='source=$TMP/data,target=/data source=cache,target=/var/cache/e2e,type=volume'
EOF
    cat > .devvm/provision.sh <<'EOF'
#!/bin/bash
echo provisioned > ~/provisioned
EOF
    printf '#!/bin/sh\nprintf "[%%s]" "$@"; echo\n' > run.sh
    chmod +x run.sh .devvm/provision.sh
    git_q add -A
    git_q commit -q -m project

    eval "$(ssh-agent -s)" > /dev/null
    ssh-add -q "$TMP/key"
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" destroy -y > /dev/null 2>&1 || true
        $tool rm -f '$name' > /dev/null 2>&1 || true
        $tool volume rm '$name-cache' > /dev/null 2>&1 || true
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "create $name with $tool"
    "$DEVVM" create 2>&1 | tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "devvm create failed: $("$DEVVM" ssh sudo cloud-init status --long 2>&1)"
    out=$(cat "$TMP/create.log")
    assert_contains "$out" "Creating $name as a"
    assert_contains "$out" "left out docker.io of DEVVM_PACKAGES"
    assert_contains "$out" "cloud-init done"
    "$DEVVM" ls -a | grep -q "^\* $name *$tool *running *127\.0\.0\.1:[0-9]" || fail "ls: $("$DEVVM" ls -a)"

    step "the user, provisioning, and no systemd"
    out=$("$DEVVM" ssh id -nG)
    for g in sudo adm; do tr ' ' '\n' <<< "$out" | grep -qx "$g" || fail "not in $g: $out"; done
    assert_eq "$("$DEVVM" ssh id -u)" "$(id -u)" "uid in the machine"
    assert_eq "$("$DEVVM" ssh "cat ~/provisioned")" provisioned "provisioning"
    assert_eq "$("$DEVVM" ssh 'ps -o comm= -p 1')" tini "PID 1"
    "$DEVVM" ssh 'sudo -n true' || fail "no sudo"

    step "a shared folder and a volume: files of the host user (E91)"
    "$DEVVM" ssh 'touch /data/from-machine /var/cache/e2e/x' || fail "cannot write"
    u=$(stat -c %u:%g "$TMP/data/from-machine")
    assert_eq "$u" "$(id -u):$(id -g)" "owner on the host"

    step "cp in and out"
    echo hello > "$TMP/in.txt"
    "$DEVVM" cp "$TMP/in.txt" :in.txt
    "$DEVVM" cp :in.txt "$TMP/out.txt"
    assert_eq "$(cat "$TMP/out.txt")" hello "cp"

    step "push and fetch"
    "$DEVVM" push
    "$DEVVM" ssh "cd ~/repo && git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m in-machine"
    "$DEVVM" fetch
    assert_eq "$(git log -1 --format=%s "$name/main")" in-machine "fetched commit"
    git merge -q --ff-only "$name/main"

    step "test: refused with a reset, run with --no-reset (E93)"
    rc=0
    "$DEVVM" test > "$TMP/test.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "test reset a container"
    assert_contains "$(cat "$TMP/test.log")" "test --no-reset"
    assert_eq "$("$DEVVM" test --no-reset a b | tail -n 1)" "[a][b]" "test output"

    step "snapshots are refused (E92)"
    rc=0
    "$DEVVM" snapshot > "$TMP/snap.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "snapshot of a container"
    assert_contains "$(cat "$TMP/snap.log")" "snapshots are not offered for containers"

    step "stop and start"
    "$DEVVM" stop
    assert_contains "$("$DEVVM" status)" "State:      shut off"
    "$DEVVM" start
    assert_eq "$("$DEVVM" ssh "cat ~/provisioned")" provisioned "after a restart"
    "$DEVVM" wait > /dev/null || fail "wait after a restart"

    step "destroy"
    assert_contains "$("$DEVVM" destroy -y)" "Destroyed $name"
    ! "$tool" container exists "$name" 2> /dev/null || fail "the container is left"
    ! "$tool" volume inspect "$name-cache" > /dev/null 2>&1 || fail "the volume is left"
}

test_podman_machine() { lifecycle podman; }
test_docker_machine() { lifecycle docker; }

# E95: an agent machine with Podman, from a local remote: it shares nothing, ssh -A is
# refused whatever the site allows, status names it
test_podman_agent_machine() {
    local name out rc work=https://devvm-e2e.invalid/o/src
    real_tool podman
    name=devvm-e2e-agent-$RANDOM
    git_q init -q -b main "$TMP/src"
    mkdir "$TMP/src/.devvm"
    printf '%s\n' DEVVM_PACKAGES=git DEVVM_VCPUS=2 DEVVM_RAM_MB=2048 > "$TMP/src/.devvm/config.env"
    git_q -C "$TMP/src" add -A
    git_q -C "$TMP/src" commit -q -m definition
    git_q clone -q --bare "$TMP/src" "$TMP/src.git"
    echo DEVVM_SSH_FORWARD_AGENT=1 >> "$HOME/.config/devvm/site.env"
    eval "$(ssh-agent -s)" > /dev/null
    ssh-add -q "$TMP/key"
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" -n '$name' destroy -y > /dev/null 2>&1 || true
        podman rm -f '$name' > /dev/null 2>&1 || true
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "create --agent --from with Podman"
    "$DEVVM" -n "$name" create --agent --backend podman --trust-unread-definition --from "$TMP/src.git" --work "$work" < /dev/null 2>&1 |
        tee "$TMP/create.log"
    # The work remote does not exist: the clone fails, the machine is made
    assert_contains "$(cat "$TMP/create.log")" "shares no folder with the host, since it is an agent machine"
    assert_contains "$(cat "$TMP/create.log")" "without a checkout"
    out=$("$DEVVM" -n "$name" status)
    assert_contains "$out" "Backend:    Podman container"
    assert_contains "$out" "Kind:       agent machine"
    [ "$(podman inspect --format '{{len .Mounts}}' "$name")" = 0 ] || fail "the agent machine has mounts"

    step "ssh -A is refused"
    rc=0
    "$DEVVM" -n "$name" ssh -A true > "$TMP/ssh.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "ssh -A into an agent machine"
    assert_contains "$(cat "$TMP/ssh.log")" "is an agent machine"

    step "destroy removes the host key and the definition"
    "$DEVVM" -n "$name" destroy -y
    [ ! -e "$TMP/pool/$name.hostkey" ] || fail "the host key of the agent machine is left"
    [ ! -e "$TMP/pool/$name.definition" ] || fail "the definition is left"
}

run_tests
