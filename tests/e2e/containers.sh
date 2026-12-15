#!/bin/bash
# Real machines in containers (Werkstatt's change "containers"), one with rootless Podman
# and one with Docker, through their life: create (the image is built on the first run),
# ls -a with the column BACKEND, ssh, provisioning, a shared folder and a volume whose
# files belong to the host user (E91; with Docker the folder is read-only, a writable one
# refused), a file that root makes there is not root's on the host (N10), cp, push and
# fetch, test (refused with a reset, run with --no-reset), the refusal of snapshots,
# stop, start, destroy. Then an agent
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

    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" destroy -y > /dev/null 2>&1 || true
        $tool rm -f '$name' > /dev/null 2>&1 || true
        $tool volume rm '$name-cache' > /dev/null 2>&1 || true
        [ $tool != docker ] || docker network rm 'devvm-$name' > /dev/null 2>&1 || true
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    if [ "$tool" = docker ]; then
        # N10: root of a Docker machine is root of the host, so a writable shared folder is
        # refused, before anything is made; the machine gets the folder read-only
        step "a writable shared folder is refused with Docker (N10)"
        rc=0
        "$DEVVM" create > "$TMP/refused.log" 2>&1 || rc=$?
        cat "$TMP/refused.log"
        [ "$rc" -ne 0 ] || fail "Docker made a machine with a writable shared folder"
        assert_contains "$(cat "$TMP/refused.log")" "Cannot share $TMP/data writable: Docker cannot map the ids of one container"
        ! docker container inspect "$name" > /dev/null 2>&1 || fail "a container was made"
        sed -i "s|source=$TMP/data,target=/data |source=$TMP/data,target=/data,readonly |" .devvm/config.env
    fi

    step "create $name with $tool"
    "$DEVVM" create 2>&1 | tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "devvm create failed: $("$DEVVM" ssh sudo cloud-init status --long 2>&1)"
    out=$(cat "$TMP/create.log")
    assert_contains "$out" "Creating $name as a"
    assert_contains "$out" "left out docker.io of DEVVM_PACKAGES"
    assert_contains "$out" "cloud-init done"
    "$DEVVM" ls -a | grep -q "^\* $name *$tool *running *[0-9.]*:[0-9]" || fail "ls: $("$DEVVM" ls -a)"

    step "the user, provisioning, and no systemd"
    out=$("$DEVVM" ssh id -nG)
    for g in sudo adm; do tr ' ' '\n' <<< "$out" | grep -qx "$g" || fail "not in $g: $out"; done
    assert_eq "$("$DEVVM" ssh id -u)" "$(id -u)" "uid in the machine"
    assert_eq "$("$DEVVM" ssh "cat ~/provisioned")" provisioned "provisioning"
    # The image's init (tini, or catatonit on Rocky 10) under the link it is started by
    assert_eq "$("$DEVVM" ssh 'ps -o comm= -p 1')" devvm-init "PID 1"
    assert_eq "$("$DEVVM" ssh 'readlink /usr/local/sbin/devvm-init')" /usr/bin/tini "the init of Debian's image"
    "$DEVVM" ssh 'sudo -n true' || fail "no sudo"

    step "ip, status -v and use (E90)"
    if [ "$tool" = docker ]; then
        # Review 1, finding 2: its own address, nothing published
        "$DEVVM" ip | grep -qx '[0-9.]*:22' || fail "ip: $("$DEVVM" ip)"
        [ -z "$(docker port "$name")" ] || fail "Docker published a port: $(docker port "$name")"
    else
        "$DEVVM" ip | grep -qx '127\.0\.0\.1:[0-9]*' || fail "ip: $("$DEVVM" ip)"
    fi
    out=$("$DEVVM" status -v)
    assert_contains "$out" "Backend:    $(tr '[:lower:]' '[:upper:]' <<< "${tool:0:1}")${tool:1} container"
    "$DEVVM" use "$name" > /dev/null
    assert_contains "$("$DEVVM" use)" "$name"
    "$DEVVM" use --clear > /dev/null

    if [ "$tool" = podman ]; then
        # E90: setup-dev as on a VM; Podman only, to keep the run short (the same commands over ssh)
        step "setup-dev (E90)"
        "$DEVVM" setup-dev < /dev/null > "$TMP/setup-dev.log" 2>&1 || fail "setup-dev: $(tail -n 20 "$TMP/setup-dev.log")"
        "$DEVVM" ssh 'claude --version' > /dev/null || fail "no claude after setup-dev"
        without_agent_at_a_terminal
    fi

    step "a shared folder and a volume: files of the host user (E91)"
    "$DEVVM" ssh 'touch /var/cache/e2e/x' || fail "cannot write the volume"
    if [ "$tool" = docker ]; then
        ! "$DEVVM" ssh 'touch /data/from-machine' 2> /dev/null || fail "wrote to the read-only folder"
    else
        "$DEVVM" ssh 'touch /data/from-machine' || fail "cannot write"
        u=$(stat -c %u:%g "$TMP/data/from-machine")
        assert_eq "$u" "$(id -u):$(id -g)" "owner on the host"
    fi

    if [ "$tool" = podman ]; then
        step "root in the machine leaves no file of root's in the shared folder (N10)"
        "$DEVVM" ssh 'sudo sh -c "cp /bin/sh /data/suid-sh && chown 0:0 /data/suid-sh && chmod 4755 /data/suid-sh"'
        [ -e "$TMP/data/suid-sh" ] || fail "root in a Podman machine cannot write the shared folder"
        no_setuid_root "$TMP/data/suid-sh"
        "$DEVVM" ssh 'sudo rm -f /data/suid-sh'
    else
        step "root in the machine cannot write the read-only shared folder (N10)"
        ! "$DEVVM" ssh 'sudo touch /data/by-root' 2> /dev/null || fail "root in a Docker machine wrote the read-only folder"
        [ ! -e "$TMP/data/by-root" ] || fail "a file of root's appeared in the read-only folder"
    fi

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
    [ "$tool" != docker ] || ! docker network inspect "devvm-$name" > /dev/null 2>&1 || fail "the network is left"
}

test_podman_machine() { lifecycle podman; }
test_docker_machine() { lifecycle docker; }

# Review 1, finding 3 (b): a machine stopped while its project's provisioning runs: at the
# next start wait returns, with cloud-init's report of the restart and devvm-start's line
# in the output log. cloud-init does not repeat the cut-off module (it counts as run once
# begun, as in a VM), so the provisioning stays unfinished and is said to be.
test_podman_machine_stopped_during_provisioning() {
    local name
    real_tool podman
    name=devvm-e2e-podman-$RANDOM-main
    mkdir .devvm
    printf '%s\n' "DEVVM_VM_PREFIX=${name%main}" DEVVM_BACKEND=podman DEVVM_PACKAGES=git DEVVM_VCPUS=2 \
        DEVVM_RAM_MB=2048 DEVVM_SHARE_WORKSPACE=0 > .devvm/config.env
    cat > .devvm/provision.sh <<'EOF'
#!/bin/bash
touch ~/begun
sleep 20
echo provisioned > ~/provisioned
EOF
    chmod +x .devvm/provision.sh
    git_q add -A
    git_q commit -q -m project
    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" destroy -y > /dev/null 2>&1 || true
        podman rm -f '$name' > /dev/null 2>&1 || true
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "create --no-wait, then stop while the provisioning runs"
    "$DEVVM" create --no-wait
    for _ in $(seq 120); do
        ! "$DEVVM" ssh 'test -e ~/begun' 2> /dev/null || break
        sleep 2
    done
    "$DEVVM" ssh 'test -e ~/begun' || fail "the provisioning did not begin"
    "$DEVVM" ssh 'test ! -e ~/provisioned' || fail "the provisioning ended before the stop"
    "$DEVVM" stop

    step "start, then wait returns and says what happened"
    "$DEVVM" start
    local rc=0
    timeout 300 "$DEVVM" wait > "$TMP/wait.log" 2>&1 || rc=$?
    [ "$rc" != 124 ] || fail "wait did not return after a stop during provisioning"
    [ "$rc" != 0 ] || fail "wait reported success for a cut-off provisioning"
    assert_contains "$(cat "$TMP/wait.log")" "cloud-init reported an error"
    assert_contains "$("$DEVVM" ssh 'cat /var/log/cloud-init-output.log')" "stopped while cloud-init's config and final stages ran"
    assert_contains "$("$DEVVM" ssh 'sudo cloud-init status')" "status: done"
}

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
    key_to_agent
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
