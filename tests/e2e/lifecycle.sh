#!/bin/bash
# A real VM through its life: create (with wait and snapshot), ssh, the hints that
# create prints, provisioning, the shared workspace and a further shared folder (also
# one that is missing or removed), setup-dev, snapshots, save and restore, use across
# a branch switch, test with reset, destroy.
#
# Needs KVM, libvirt (member of the libvirt group), virt-install and virtiofsd. The
# project is a small throw-away repository; the VM uses a fresh key with a passphrase,
# served by its own ssh-agent, and one step runs without the agent at a pseudo terminal,
# typing the passphrase (uellue-bot/werkstatt#114). Disks go to DEVVM_E2E_POOL_DIR, default the
# DEVVM_POOL_DIR of your site settings, where the base image is downloaded once. The guest:
# DEVVM_E2E_IMAGE (a SPEC of create --image), default debian:13.
# shellcheck disable=SC1090,SC2031  # SC2031: the runner sets HOME, TMP in a subshell
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"
TESTS_VERBOSE=1

step() { echo "--- $*"; }

# A missing prerequisite skips the test, unless DEVVM_E2E_REQUIRED is set (in CI, where
# a skipped e2e test would go unnoticed): then it fails
unmet() {
    if [ -n "$E2E_REQUIRED" ]; then fail "$*"; else skip "$*"; fi
}

e2e_prerequisites() {
    local pool=$E2E_POOL_DIR
    command -v virt-install > /dev/null || unmet "no virt-install"
    [ -x /usr/libexec/virtiofsd ] || [ -x /usr/lib/qemu/virtiofsd ] || unmet "no virtiofsd"
    id -nG | tr ' ' '\n' | grep -qx libvirt || unmet "not in the libvirt group"
    if [ -z "$pool" ] && [ -f "$REAL_HOME/.config/devvm/site.env" ]; then
        pool=$(. "$REAL_HOME/.config/devvm/site.env" && echo "${DEVVM_POOL_DIR:-}")
    fi
    [ -n "$pool" ] || unmet "no pool: set DEVVM_E2E_POOL_DIR or run devvm setup"
    echo "$pool"
}

test_lifecycle() {
    local pool name out rc
    pool=$(e2e_prerequisites)
    name=devvm-e2e-$RANDOM-main
    # Throw-away project: few packages, small VM, provisioning and a test command
    sed -i "s|^DEVVM_POOL_DIR=.*|DEVVM_POOL_DIR=$pool|" "$HOME/.config/devvm/site.env"
    mkdir .devvm
    cat > .devvm/config.env <<EOF
DEVVM_VM_PREFIX=${name%main}
DEVVM_IMAGE=${E2E_IMAGE:-debian:13}
DEVVM_PACKAGES=git
DEVVM_VCPUS=2
DEVVM_RAM_MB=2048
DEVVM_DISK_GB=10
DEVVM_TEST_COMMAND=./run.sh
DEVVM_MOUNTS='source=../data,target=/data source=../ro,target=/ro,readonly'
EOF
    cat > .devvm/provision.sh <<'EOF'
#!/bin/bash
echo provisioned > ~/provisioned
mkdir -p ~/.local/bin
EOF
    # Prints its arguments, whether the state of a test before is gone and the login
    # PATH; exits with the first argument
    cat > run.sh <<'EOF'
#!/bin/sh
[ -e "$HOME/leftover" ] && echo "leftover from before the reset"
case ":$PATH:" in *":$HOME/.local/bin:"*) echo "login PATH" ;; esac
printf '[%s]' "$@"; echo
exit "${1:-0}"
EOF
    chmod +x run.sh

    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" destroy -y > /dev/null 2>&1 || true
        rm -f '$pool/$name'.hostkey* '$pool/$name'.known_hosts
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "a VM above the site's limit is refused, before anything is created"
    rc=0
    DEVVM_MAX_RAM_MB=512 "$DEVVM" create > "$TMP/limit.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "create ignored DEVVM_MAX_RAM_MB"
    assert_contains "$(cat "$TMP/limit.log")" "is above this site's limit DEVVM_MAX_RAM_MB=512"
    ! virsh -c qemu:///system dominfo "$name" > /dev/null 2>&1 || fail "$name was created"

    step "a missing mount source is refused, before anything is created"
    rc=0
    "$DEVVM" create > "$TMP/nodata.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "create ignored the missing mount source"
    assert_contains "$(cat "$TMP/nodata.log")" "No folder $TMP/data for the mount"
    ! virsh -c qemu:///system dominfo "$name" > /dev/null 2>&1 || fail "$name was created"
    mkdir "$TMP/data" "$TMP/ro"

    step "create $name"
    # tee would hide create's exit status: take it from PIPESTATUS
    "$DEVVM" create 2>&1 | tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "devvm create failed"
    "$DEVVM" ls | grep -q "^\* $name *libvirt *running" || fail "ls does not show $name running"

    step "the command create prints to watch cloud-init"
    out=$(sed -n 's/.*To watch: //p' "$TMP/create.log")
    [ -n "$out" ] || fail "no 'To watch:' hint"
    out=${out/tail -f/tail -n 1}
    read -ra words <<< "$out"
    "$DEVVM" "${words[@]:1}" || fail "the hint failed: $out"

    assert_contains "$(cat "$TMP/create.log")" "Creating $name: 2 vCPUs, 2048 MB RAM, 10 GB disk"
    assert_not_contains "$(cat "$TMP/create.log")" "reconnect to the console"
    # N10: devvm serves the shares as the user, where virtiofsd can map ids (1.13 and
    # later); with an older one libvirt does, and the writable ones are named in a warning
    if /usr/libexec/virtiofsd --help 2>&1 | grep -q -- --translate-uid ||
        /usr/lib/qemu/virtiofsd --help 2>&1 | grep -q -- --translate-uid; then
        assert_contains "$(cat "$TMP/create.log")" "  serves them as you (virtiofsd "
        assert_not_contains "$(cat "$TMP/create.log")" "Warning: root in the VM"
        local own=1
    else
        assert_contains "$(cat "$TMP/create.log")" "Warning: root in the VM can leave a program in $TMP/repo, $TMP/data that runs as root on this host"
        local own=''
    fi
    out=$("$DEVVM" status)
    assert_contains "$out" "State:      running"
    assert_contains "$out" "Size:       2 vCPUs, 2048 MB RAM"

    step "VM user and provisioning"
    out=$("$DEVVM" ssh id -nG)
    # The family's admin group: wheel on Rocky, sudo elsewhere (Werkstatt's change "distros",
    # decision 9; first run with a Rocky guest in CI, modama-rdm/devvm#28)
    local admin=sudo
    case ${E2E_IMAGE:-debian:13} in rocky:*) admin=wheel ;; esac
    for g in "$admin" docker adm; do
        tr ' ' '\n' <<< "$out" | grep -qx "$g" || fail "VM user not in $g: $out"
    done
    "$DEVVM" ssh tail -n 1 /var/log/cloud-init-output.log > /dev/null
    assert_eq "$("$DEVVM" ssh "cat ~/provisioned")" provisioned "provisioning"

    step "no agent is forwarded: harmless inputs of uellue-bot/devvm#4"
    # ssh reads the home of the user database, not $HOME: -F stands for a ~/.ssh/config
    # that forwards the agent to all hosts; the agent of this test is running
    printf 'Host *\n    ForwardAgent yes\n' > "$TMP/forwarding_config"
    [ -n "${SSH_AUTH_SOCK:-}" ] || fail "no agent is running"
    # shellcheck disable=SC2016  # expanded in the VM
    local socket_or_none='echo ${SSH_AUTH_SOCK:-none}' has_socket='test -n "$SSH_AUTH_SOCK"'
    assert_eq "$("$DEVVM" ssh -F "$TMP/forwarding_config" "$socket_or_none")" none "agent socket in the VM"
    rc=0
    "$DEVVM" ssh -A true > "$TMP/forward.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "devvm ssh -A was not refused"
    assert_contains "$(cat "$TMP/forward.log")" "DEVVM_SSH_FORWARD_AGENT=1"
    cp "$HOME/.config/devvm/site.env" "$TMP/site.env.before"
    echo DEVVM_SSH_FORWARD_AGENT=1 >> "$HOME/.config/devvm/site.env"
    "$DEVVM" ssh -A "$has_socket" 2> "$TMP/forward.log" || fail "-A did not forward where the site allows it"
    assert_contains "$(cat "$TMP/forward.log")" "every process in the VM can use your keys"
    assert_eq "$("$DEVVM" ssh -F "$TMP/forwarding_config" "$socket_or_none")" none "agent socket in the VM, without -A, where -A is allowed"
    cp "$TMP/site.env.before" "$HOME/.config/devvm/site.env"

    step "shared workspace"
    assert_eq "$("$DEVVM" ssh pwd)" /workspaces/repo "ssh CMD runs in the workspace"
    "$DEVVM" ssh "touch from-vm"
    [ -O from-vm ] || fail "file from the VM missing or not owned by $(id -un)"
    if [ -n "$own" ]; then
        # N10: root's copy of a shell, setuid, is the user's on the host (more: shares.sh)
        "$DEVVM" ssh 'sudo sh -c "cp /bin/sh suid; chown root:root suid; chmod 4755 suid"' || true
        no_setuid_root suid
        rm -f suid
    fi

    # N10, review M2: a read-only share holds against root in the VM, also after a remount
    # read-write in the VM (virtiofsd --readonly on the host)
    step "root in the VM cannot write a read-only shared folder, not even after remounting it"
    # Mounted again by its tag without ro, so that only the host can refuse the write
    "$DEVVM" ssh 'sudo umount /ro && sudo mount -t virtiofs devvm-m2 /ro'
    assert_contains "$("$DEVVM" ssh 'findmnt -no OPTIONS /ro')" "rw"
    rc=0
    "$DEVVM" ssh 'sudo sh -c "cp /bin/sh /ro/suid-sh && chmod 4755 /ro/suid-sh"' > "$TMP/ro.log" 2>&1 || rc=$?
    cat "$TMP/ro.log"
    [ "$rc" -ne 0 ] || fail "root in the VM wrote to the read-only shared folder"
    [ ! -e "$TMP/ro/suid-sh" ] || { no_setuid_root "$TMP/ro/suid-sh"; fail "a file appeared in the read-only folder on the host"; }

    step "cp: a file and a folder into the VM and back out [uellue-bot/devvm#5]"
    mkdir -p "$TMP/cp/site/sub" "$TMP/cp/site/empty"
    echo report > "$TMP/cp/report.md"; chmod 640 "$TMP/cp/report.md"
    echo one > "$TMP/cp/site/with space"
    printf '#!/bin/sh\n' > "$TMP/cp/site/sub/run"; chmod 755 "$TMP/cp/site/sub/run"
    ln -s 'with space' "$TMP/cp/site/link"
    # Modes without group or other write: cp keeps modes under the umask where it unpacks
    # (design/spec.md, "cp"), and a Rocky guest's is 022 where the host's may be 002
    chmod 755 "$TMP/cp/site" "$TMP/cp/site/sub" "$TMP/cp/site/empty"
    chmod 644 "$TMP/cp/site/with space"
    "$DEVVM" cp "$TMP/cp/report.md" :back.md
    assert_eq "$("$DEVVM" ssh "stat -c '%a %s' ~/back.md")" "640 7" "back.md in the VM"
    "$DEVVM" cp :back.md "$TMP/cp/again.md"
    cmp "$TMP/cp/report.md" "$TMP/cp/again.md" || fail "the file came back changed"
    "$DEVVM" cp "$TMP/cp/site" :site
    "$DEVVM" cp :site "$TMP/cp/site-back"
    tree() { (cd "$1" && find . -printf '%p %y %m %l\n' | sort && find . -type f -exec md5sum {} + | sort); }
    assert_eq "$(tree "$TMP/cp/site-back")" "$(tree "$TMP/cp/site")" "the folder after the round trip"

    step "cp: the second copy through a link stops (harmless input of d5)"
    mkdir "$TMP/cp/outside-marker"
    # shellcheck disable=SC2088  # the VM's shell expands the tilde
    "$DEVVM" ssh "mkdir ~/out && ln -s ../outside-marker ~/out/d"
    "$DEVVM" cp :out "$TMP/cp/x"
    assert_eq "$(readlink "$TMP/cp/x/d")" ../outside-marker "the link after the first copy"
    # shellcheck disable=SC2088
    "$DEVVM" ssh "rm ~/out/d && mkdir ~/out/d && touch ~/out/d/f ~/out/g"
    rc=0
    "$DEVVM" cp :out/. "$TMP/cp/x" > "$TMP/cp.log" 2>&1 || rc=$?
    cat "$TMP/cp.log"
    [ "$rc" -ne 0 ] || fail "the second copy did not stop"
    assert_contains "$(cat "$TMP/cp.log")" "$TMP/cp/x/d is a link"
    [ -z "$(ls -A "$TMP/cp/outside-marker")" ] || fail "written through the link"
    [ ! -e "$TMP/cp/x/g" ] || fail "x/g was written"

    step "setup-dev: screenshot tools, kaizen and its companions"
    "$DEVVM" setup-dev
    # By program, the same on every family (Rocky 10 has no Xvfb and no xdotool: not in the CI sample)
    "$DEVVM" ssh command -v Xvfb xterm xdotool convert > /dev/null || fail "tools not installed"
    # shellcheck disable=SC2088  # the VM's shell expands the tilde
    plugins=$("$DEVVM" ssh '~/.local/bin/claude plugin list')
    assert_contains "$plugins" "kaizen@uellue"
    assert_contains "$plugins" "mattpocock-skills@mattpocock"
    # devvm ssh CMD is no login shell: the PATH comes from .bashrc [#13]
    "$DEVVM" ssh openspec --version > /dev/null || fail "openspec not found by devvm ssh CMD"
    # shellcheck disable=SC2016  # expanded in the VM
    assert_eq "$("$DEVVM" ssh 'case ":$PATH:" in *":$HOME/.local/bin:$HOME/bin:"*) echo yes ;; esac')" \
        yes "the folders in the home on the PATH of devvm ssh CMD"
    # shellcheck disable=SC2016
    assert_eq "$("$DEVVM" ssh 'echo "$OPENSPEC_TELEMETRY"')" "0"
    "$DEVVM" setup-dev > /dev/null
    assert_eq "$("$DEVVM" ssh "grep -c 'export PATH=.*devvm setup-dev' ~/.bashrc")" 1 \
        "the PATH line in .bashrc after setup-dev twice"
    # uellue-bot/devvm#39: one part only; the script skips the others in a real guest
    "$DEVVM" setup-dev --parts git > "$TMP/parts.log" 2>&1 || fail "setup-dev --parts git: $(cat "$TMP/parts.log")"
    assert_eq "$(head -n 1 "$TMP/parts.log")" \
        "setup-dev installs: git (not: screenshots, claude, kaizen, mattpocock, openspec; from --parts git)"
    assert_not_contains "$(cat "$TMP/parts.log")" "(Claude Code)"
    assert_not_contains "$(cat "$TMP/parts.log")" "then: claude"
    without_agent_at_a_terminal

    step "snapshots: create, list, refuse duplicate, update, reset, delete"
    "$DEVVM" ssh "echo v1 > ~/snapmark"
    "$DEVVM" snapshot dev
    "$DEVVM" ssh "echo v2 > ~/snapmark"
    rc=0
    "$DEVVM" snapshot dev > "$TMP/dup.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "snapshot dev over an existing one succeeded"
    assert_contains "$(cat "$TMP/dup.log")" "snapshot -u dev"
    out=$("$DEVVM" snapshot -l)
    assert_contains "$out" "clean"
    assert_contains "$out" "dev"
    assert_contains "$("$DEVVM" ls)" "clean, dev"
    "$DEVVM" snapshot -u dev
    "$DEVVM" ssh "echo v3 > ~/snapmark"
    "$DEVVM" reset dev
    assert_eq "$("$DEVVM" ssh "cat ~/snapmark")" v2 "state after reset to the updated snapshot"
    "$DEVVM" snapshot -u fresh   # -u creates a missing snapshot
    "$DEVVM" snapshot -d dev fresh
    out=$("$DEVVM" snapshot -l)
    assert_not_contains "$out" $'\ndev '   # one snapshot per line, after a header
    assert_not_contains "$out" "fresh"
    assert_contains "$out" "clean"
    ! "$DEVVM" snapshot -d nosuch > /dev/null 2>&1 || fail "deleting a missing snapshot succeeded"

    step "stop and start wait for the VM"
    "$DEVVM" stop
    assert_contains "$("$DEVVM" status)" "State:      shut off"
    "$DEVVM" start 2>&1 | tee "$TMP/start.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "start failed"
    if [ -n "$own" ]; then
        assert_not_contains "$(cat "$TMP/start.log")" "Warning: root in the VM"
    else
        assert_contains "$(cat "$TMP/start.log")" "Warning: root in the VM can leave a program in $TMP/repo, $TMP/data"
    fi
    assert_eq "$("$DEVVM" ssh echo up)" up "ssh right after start"

    step "save keeps the memory, start restores it and sets the clock; reset drops it"
    # /dev/shm is in RAM: it survives only a restore, not a boot
    "$DEVVM" ssh "echo in-ram > /dev/shm/mark"
    "$DEVVM" save
    "$DEVVM" ls | grep -q "^\* $name *libvirt *saved " || fail "ls does not show $name saved"
    assert_contains "$("$DEVVM" status)" "State:      saved"
    rc=0
    "$DEVVM" ssh true > "$TMP/saved-ssh.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "ssh to a saved VM succeeded"
    assert_contains "$(cat "$TMP/saved-ssh.log")" "is saved to disk, see: "
    sleep 15   # let the guest clock fall behind
    assert_contains "$("$DEVVM" start)" "Restored $name from its saved state"
    assert_eq "$("$DEVVM" ssh cat /dev/shm/mark)" in-ram "memory after the restore"
    out=$(( $("$DEVVM" ssh date +%s) - $(date +%s) ))
    [ "${out#-}" -le 3 ] || fail "guest clock off by $out s after the restore"
    "$DEVVM" save
    # A saved VM cannot be looked into: reset asks, so a script says -y
    assert_contains "$("$DEVVM" reset -y)" "Discarded the saved state"
    virsh -c qemu:///system dominfo "$name" | grep -x 'Managed save: *no' > /dev/null ||
        fail "a save image survived the reset"
    "$DEVVM" ssh "test ! -e /dev/shm/mark" || fail "memory of before the reset"
    virsh -c qemu:///system suspend "$name" > /dev/null
    assert_contains "$("$DEVVM" status)" "State:      paused"
    assert_contains "$("$DEVVM" start)" "Resumed $name, which was paused"
    assert_eq "$("$DEVVM" ssh echo up)" up "ssh after a pause"

    step "use keeps the VM across a branch switch"
    git_q switch -q -c next
    rc=0
    "$DEVVM" status > "$TMP/next.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "status found a VM for branch next"
    assert_contains "$(cat "$TMP/next.log")" "or keep using an existing VM: devvm use VM"
    "$DEVVM" use "$name"
    assert_contains "$("$DEVVM" status)" "VM:         $name (set with devvm use)"
    "$DEVVM" ssh "test -d /workspaces/repo/.git" || fail "workspace after the switch"
    "$DEVVM" use --clear
    git_q switch -q main

    step "a shared folder removed from the host: start and reset refuse, the VM survives"
    "$DEVVM" ssh "touch /data/from-vm"
    [ -e "$TMP/data/from-vm" ] || fail "file in the shared folder missing on the host"
    mv "$TMP/data" "$TMP/data.away"
    assert_contains "$("$DEVVM" status)" "Missing:    $TMP/data is shared but no longer exists"
    rc=0
    "$DEVVM" reset > "$TMP/gone-reset.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "reset with a missing shared folder succeeded"
    assert_contains "$(cat "$TMP/gone-reset.log")" "Cannot reset $name: the folder $TMP/data"
    assert_contains "$("$DEVVM" status)" "State:      running"
    "$DEVVM" stop
    rc=0
    "$DEVVM" start > "$TMP/gone-start.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "start with a missing shared folder succeeded"
    assert_contains "$(cat "$TMP/gone-start.log")" "Cannot start $name: the folder $TMP/data"
    mv "$TMP/data.away" "$TMP/data"
    "$DEVVM" start
    assert_eq "$("$DEVVM" ssh ls /data)" from-vm "shared folder after the restore"

    step "test: reset, arguments, login shell"
    "$DEVVM" ssh "touch ~/leftover"
    out=$("$DEVVM" test 0 'a b' "c'd")
    assert_not_contains "$out" "leftover"
    assert_contains "$out" "login PATH"
    assert_contains "$out" "[0][a b][c'd]"

    step "test: exit status"
    "$DEVVM" ssh "touch ~/leftover"
    rc=0
    out=$("$DEVVM" test --no-reset 3) || rc=$?
    assert_eq "$rc" 3 "exit status of devvm test"
    assert_contains "$out" "leftover"

    step "reset and test ask before they delete unpushed work, and fail without a terminal"
    "$DEVVM" ssh "git init -q -b main ~/scratch && git -C ~/scratch -c user.name=T -c user.email=t@example.invalid commit -q --allow-empty -m unpushed"
    for c in reset test; do
        rc=0
        "$DEVVM" $c < /dev/null > "$TMP/ask-$c.log" 2>&1 || rc=$?
        [ "$rc" -ne 0 ] || fail "$c without a terminal reverted a VM with an unpushed commit"
        assert_contains "$(cat "$TMP/ask-$c.log")" "scratch: main: not fetched to the host"
        assert_contains "$(cat "$TMP/ask-$c.log")" "$c -y skips the question"
        "$DEVVM" ssh "git -C ~/scratch log --format=%s" | grep -qx unpushed || fail "the commit is gone after $c"
    done
    assert_contains "$("$DEVVM" reset -y < /dev/null)" "not fetched to the host"
    "$DEVVM" ssh "test ! -e ~/scratch" || fail "the repository survived reset -y"

    step "destroy, of a saved VM"
    "$DEVVM" save
    assert_contains "$("$DEVVM" destroy -y)" "Destroyed $name"
    rc=0
    "$DEVVM" status > "$TMP/gone.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "status of a destroyed VM succeeded"
    assert_contains "$(cat "$TMP/gone.log")" "No VM $name"
    ! virsh -c qemu:///system dominfo "$name" > /dev/null 2>&1 || fail "$name still exists"
    [ ! -e "$pool/$name.qcow2" ] || fail "disk still exists"
}

# create --from a local bare repository, trusted unread, with a work remote whose host
# does not exist (no address outside the machine): the clone in the VM fails, and create
# says so after the snapshot. Then status shows the stored definition and no checkout,
# and destroy removes the definition.
test_create_from_a_remote() {
    local pool name out rc work=https://devvm-e2e.invalid/o/src
    pool=$(e2e_prerequisites)
    name=devvm-e2e-from-$RANDOM
    sed -i "s|^DEVVM_POOL_DIR=.*|DEVVM_POOL_DIR=$pool|" "$HOME/.config/devvm/site.env"
    git_q init -q -b main "$TMP/src"
    mkdir "$TMP/src/.devvm"
    printf '%s\n' DEVVM_PACKAGES=git DEVVM_VCPUS=2 DEVVM_RAM_MB=2048 DEVVM_DISK_GB=8 > "$TMP/src/.devvm/config.env"
    git_q -C "$TMP/src" add -A
    git_q -C "$TMP/src" commit -q -m definition
    git_q clone -q --bare "$TMP/src" "$TMP/src.git"
    # The current folder's .devvm/ is not this VM's
    mkdir .devvm
    echo 'echo checkout-marker' > .devvm/commands.sh

    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" -n '$name' destroy -y > /dev/null 2>&1 || true
        rm -rf '$pool/$name'.definition
        rm -f '$pool/$name'.hostkey* '$pool/$name'.known_hosts
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "create --from without a terminal and without trust makes nothing"
    rc=0
    "$DEVVM" -n "$name" create --from "$TMP/src.git" --work "$work" < /dev/null > "$TMP/untrusted.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "create made a VM without trust"
    assert_contains "$(cat "$TMP/untrusted.log")" "--trust-unread-definition"
    ! virsh -c qemu:///system dominfo "$name" > /dev/null 2>&1 || fail "$name was created"

    step "create --trust-unread-definition --from: the clone in the VM fails"
    "$DEVVM" -n "$name" create --trust-unread-definition --from "$TMP/src.git" --work "$work" < /dev/null 2>&1 |
        tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -ne 0 ] || fail "create succeeded although the work remote does not exist"
    out=$(cat "$TMP/create.log")
    assert_contains "$out" "Creating $name: 2 vCPUs, 2048 MB RAM, 8 GB disk"
    assert_contains "$out" "without a checkout"
    assert_contains "$out" "git clone -- $work ~/src"
    assert_not_contains "$out" checkout-marker
    "$DEVVM" -n "$name" snapshot -l | grep -q '^clean ' || fail "no snapshot clean"

    step "status shows the definition"
    out=$("$DEVVM" -n "$name" status)
    assert_contains "$out" "State:      running"
    assert_contains "$out" "Definition: .devvm/ of $TMP/src.git at commit $(git -C "$TMP/src.git" rev-parse main)"
    assert_not_contains "$out" checkout-marker

    step "destroy removes the definition"
    assert_contains "$("$DEVVM" -n "$name" destroy -y)" "Destroyed $name"
    [ ! -e "$pool/$name.definition" ] || fail "definition still exists"
}

# An agent machine (uellue-bot/devvm#7): create --agent --from a local bare repository,
# from a checkout that would share its folder and a further one. The mark fails closed
# where libvirt cannot be reached (a virsh in front sends the metadata calls to a socket
# that does not exist): create removes what it made, other commands stop. The VM shares
# nothing, has no git identity, keeps its mark across a reset, and setup-dev runs a
# stand-in enrolment with a made-up token on standard input, never the shared one.
test_agent_machine() {
    local pool name out rc c work=https://devvm-e2e.invalid/o/src real_virsh
    pool=$(e2e_prerequisites)
    name=devvm-e2e-agent-$RANDOM
    real_virsh=$(command -v virsh)
    sed -i "s|^DEVVM_POOL_DIR=.*|DEVVM_POOL_DIR=$pool|" "$HOME/.config/devvm/site.env"
    git_q init -q -b main "$TMP/src"
    mkdir "$TMP/src/.devvm"
    # A definition cannot pick the enrolment's script
    printf '%s\n' DEVVM_PACKAGES=git DEVVM_VCPUS=2 DEVVM_RAM_MB=2048 DEVVM_DISK_GB=8 \
        DEVVM_ENROL_SCRIPT=egg.sh > "$TMP/src/.devvm/config.env"
    git_q -C "$TMP/src" add -A
    git_q -C "$TMP/src" commit -q -m definition
    git_q clone -q --bare "$TMP/src" "$TMP/src.git"
    # The current folder would share itself and ../egg-dir
    touch egg
    mkdir .devvm "$TMP/egg-dir"
    echo "DEVVM_MOUNTS='source=../egg-dir,target=/egg'" > .devvm/config.env

    # The stand-in enrolment records its arguments, user and folder, whether it can write
    # its tree, a checksum of its standard input and the names of the variables it sees
    git_q init -q -b main "$TMP/enrol"
    mkdir "$TMP/enrol/bin"
    cat > "$TMP/enrol/bin/enrol" <<'EOF'
#!/bin/bash
{
    printf 'arg=[%s]\n' "$@"
    echo "user=$(id -un)"
    echo "pwd=$PWD"
    echo "writable=$([ -w . ] && echo yes || echo no)"
    echo "tty=$([ -t 0 ] && echo yes || echo no)"
    echo "stdin=$(sha256sum | cut -d' ' -f1)"
    env | sed -n 's/^\(DEVVM_[A-Za-z_]*\|CLAUDE_CODE_OAUTH_TOKEN\)=.*/env=\1/p'
} > "$HOME/enrol-record"
echo "enrolment ran"
EOF
    # shellcheck disable=SC2016  # expanded in the VM
    printf '#!/bin/sh\ntouch "$HOME/egg-ran"\n' > "$TMP/enrol/egg.sh"
    chmod +x "$TMP/enrol/bin/enrol" "$TMP/enrol/egg.sh"
    git_q -C "$TMP/enrol" add -A
    git_q -C "$TMP/enrol" commit -q -m enrolment
    git_q clone -q --bare "$TMP/enrol" "$TMP/enrol.git"
    printf '%s\n' "DEVVM_ENROL_REMOTE=$TMP/enrol.git" "DEVVM_ENROL_COMMIT=$(git -C "$TMP/enrol" rev-parse HEAD)" \
        DEVVM_ENROL_SCRIPT=bin/enrol >> "$HOME/.config/devvm/site.env"
    # A made-up token of the right form, in this test's folder only
    printf 'sk-ant-oat01-%s\n' "$(head -c 90 /dev/urandom | base64 -w0 | tr -dc 'A-Za-z0-9' | head -c 68)" > "$TMP/token"
    chmod 600 "$TMP/token"

    # With "set" or "read" in virsh-fail, this virsh sends those metadata calls to a
    # socket that does not exist, and libvirt's own error comes back. A function, as
    # devvm sets its own PATH; exported, as devvm and its child create are scripts. devvm
    # reads the mark with -c URI in front of the subcommand.
    eval "virsh() {
        local mode want conn=()
        if [ \"\$1\" = -c ]; then conn=(-c \"\$2\"); shift 2; fi
        mode=\$(cat '$TMP/virsh-fail' 2> /dev/null || true)
        if [ \"\$1\" = metadata ] && [ -n \"\$mode\" ]; then
            case \" \$* \" in *' --set '*) want=set ;; *) want=read ;; esac
            if [ \"\$mode\" = \"\$want\" ]; then
                command virsh -c 'qemu:///system?socket=$TMP/no-such-socket' \"\$@\"
                return
            fi
        fi
        command virsh \"\${conn[@]}\" \"\$@\"
    }"
    export -f virsh

    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" -n '$name' destroy -y > /dev/null 2>&1 || true
        virsh -c qemu:///system destroy '$name' > /dev/null 2>&1 || true
        virsh -c qemu:///system undefine '$name' --managed-save --snapshots-metadata --remove-all-storage > /dev/null 2>&1 || true
        rm -rf '$pool/$name'.definition
        rm -f '$pool/$name'.hostkey* '$pool/$name'.known_hosts
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "the mark cannot be written: create removes the VM, its disk and its host key"
    echo set > "$TMP/virsh-fail"
    rc=0
    "$DEVVM" -n "$name" create --agent --trust-unread-definition --from "$TMP/src.git" \
        --work "$work" < /dev/null > "$TMP/nomark.log" 2>&1 || rc=$?
    tail -n 5 "$TMP/nomark.log"
    [ "$rc" -ne 0 ] || fail "create succeeded without the mark"
    assert_contains "$(cat "$TMP/nomark.log")" "Cannot write the mark of an agent machine"
    assert_contains "$(cat "$TMP/nomark.log")" "no-such-socket"
    assert_contains "$(cat "$TMP/nomark.log")" "Removed $name, its disk and its host key"
    ! "$real_virsh" -c qemu:///system dominfo "$name" > /dev/null 2>&1 || fail "$name is left without a mark"
    [ ! -e "$pool/$name.qcow2" ] || fail "disk left behind"
    [ ! -e "$pool/$name.hostkey" ] || fail "host key left behind"
    rm "$TMP/virsh-fail"

    step "create --agent --from says it shares nothing; the clone in the VM fails"
    "$DEVVM" -n "$name" create --agent --trust-unread-definition --from "$TMP/src.git" \
        --work "$work" < /dev/null 2>&1 | tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -ne 0 ] || fail "create succeeded although the work remote does not exist"
    out=$(cat "$TMP/create.log")
    assert_contains "$out" "shares no folder with the host, since it is an agent machine"
    assert_not_contains "$out" "Warning: root in the VM"
    assert_not_contains "$out" "egg"
    assert_contains "$("$real_virsh" -c qemu:///system metadata "$name" --uri https://devvm.invalid/1)" "<agent-machine/>"

    step "an agent machine shares nothing and has no git identity; ssh -A is refused"
    assert_eq "$("$DEVVM" -n "$name" ssh 'findmnt -n -t virtiofs || true')" "" "virtiofs mounts"
    "$DEVVM" -n "$name" ssh 'test ! -e /egg && test ! -e /workspaces' || fail "a host folder in the VM"
    assert_eq "$("$DEVVM" -n "$name" ssh 'git config --global --get user.name || true')" "" "git identity"
    cp "$HOME/.config/devvm/site.env" "$TMP/site.env.before"
    echo DEVVM_SSH_FORWARD_AGENT=1 >> "$HOME/.config/devvm/site.env"
    rc=0
    "$DEVVM" -n "$name" ssh -A true > "$TMP/forward.log" 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "ssh -A into an agent machine was not refused"
    cp "$TMP/site.env.before" "$HOME/.config/devvm/site.env"

    step "the mark cannot be read: commands stop"
    echo read > "$TMP/virsh-fail"
    for c in status "ssh true" "reset -y" "destroy -y" setup-dev; do
        rc=0
        # shellcheck disable=SC2086  # the words of the command
        "$DEVVM" -n "$name" $c < /dev/null > "$TMP/noread.log" 2>&1 || rc=$?
        [ "$rc" -ne 0 ] || fail "$c went on without the mark"
        assert_contains "$(cat "$TMP/noread.log")" "Cannot read whether $name is an agent machine"
    done
    cat "$TMP/noread.log"
    rm "$TMP/virsh-fail"
    "$real_virsh" -c qemu:///system dominfo "$name" > /dev/null || fail "$name is gone"

    step "add-work: a further repository is cloned in the VM; one that cannot be cloned is recorded"
    # A repository in the VM itself stands in for a remote the VM can clone; the second
    # remote does not exist (Werkstatt's change w2-several-repositories, D4)
    "$DEVVM" -n "$name" ssh 'git init -q -b main /tmp/lib && git -C /tmp/lib -c user.name=t -c user.email=t@e commit -q --allow-empty -m lib' ||
        fail "cannot make the repository in the VM"
    "$DEVVM" -n "$name" add-work /tmp/lib < /dev/null || fail "add-work failed"
    # shellcheck disable=SC2088  # the VM's shell expands the tilde
    "$DEVVM" -n "$name" ssh 'test -d ~/lib/.git' || fail "no checkout ~/lib"
    rc=0
    "$DEVVM" -n "$name" add-work https://devvm-e2e.invalid/o/crawler < /dev/null > "$TMP/addwork.log" 2>&1 || rc=$?
    cat "$TMP/addwork.log"
    [ "$rc" -ne 0 ] || fail "add-work of a remote that does not exist succeeded"
    out=$("$DEVVM" -n "$name" status)
    echo "$out"
    # shellcheck disable=SC2088  # text devvm prints
    assert_contains "$out" "Added:      ~/lib, cloned in the VM from /tmp/lib"
    # shellcheck disable=SC2088  # text devvm prints
    assert_contains "$out" "Added:      ~/crawler, not cloned: add-work could not clone https://devvm-e2e.invalid/o/crawler"

    step "setup-dev: a shared token line is not used; the enrolment runs with the machine's own token"
    echo "DEVVM_CLAUDE_TOKEN_FILE=$TMP/token" >> "$HOME/.config/devvm/site.env"
    "$DEVVM" -n "$name" setup-dev > "$TMP/shared.log" 2>&1 ||
        { cat "$TMP/shared.log"; fail "setup-dev stopped at a shared token line"; }
    cat "$TMP/shared.log"
    assert_contains "$(cat "$TMP/shared.log")" "not used in an agent machine"
    cp "$TMP/site.env.before" "$HOME/.config/devvm/site.env"
    # An ssh configuration that asks for a terminal on every connection: ssh reads the
    # home of the user database, so -F stands for ~/.ssh/config, in a function that devvm
    # inherits
    printf 'Host *\n    RequestTTY force\n' > "$TMP/tty_config"
    eval "ssh() { command ssh -F '$TMP/tty_config' \"\$@\"; }"
    export -f ssh
    DEVVM_ENROL_SCRIPT=egg.sh "$DEVVM" -n "$name" setup-dev --claude-token-file "$TMP/token" 2>&1 | tee "$TMP/enrol.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "setup-dev failed"
    unset -f ssh
    assert_contains "$(cat "$TMP/enrol.log")" "devvm ignored DEVVM_ENROL_SCRIPT=egg.sh from the environment"
    assert_contains "$(cat "$TMP/enrol.log")" "enrolment ran"
    # shellcheck disable=SC2088  # the VM's shell expands the tilde
    out=$("$DEVVM" -n "$name" ssh 'cat ~/enrol-record')
    echo "$out"
    assert_contains "$out" "arg=[--vm]"$'\n'"arg=[$name]"
    assert_contains "$out" "arg=[--upstream]"$'\n'"arg=[$TMP/src.git]"
    # A pair per repository of add-work, after the definition's (D5)
    assert_contains "$out" "arg=[$TMP/src.git]"$'\n'"arg=[--checkout]"
    assert_contains "$out" "/lib]"$'\n'"arg=[--upstream]"$'\n'"arg=[/tmp/lib]"$'\n'"arg=[--checkout]"
    assert_contains "$out" "/crawler]"$'\n'"arg=[--upstream]"$'\n'"arg=[https://devvm-e2e.invalid/o/crawler]"
    assert_contains "$out" "arg=[--claude-token-stdin]"
    assert_contains "$out" "writable=no"
    assert_contains "$out" "tty=no"
    assert_contains "$out" "stdin=$(sha256sum < "$TMP/token" | cut -d' ' -f1)"
    assert_not_contains "$out" "env="
    assert_not_contains "$out" "user=root"
    "$DEVVM" -n "$name" ssh 'test ! -e ~/egg-ran' || fail "egg.sh ran"

    step "the mark holds after a reset; destroy removes the host key"
    "$DEVVM" -n "$name" reset -y
    assert_contains "$("$real_virsh" -c qemu:///system metadata "$name" --uri https://devvm.invalid/1)" "<agent-machine/>"
    rc=0
    "$DEVVM" -n "$name" ssh -A true > /dev/null 2>&1 || rc=$?
    [ "$rc" -ne 0 ] || fail "ssh -A into an agent machine was not refused after the reset"
    assert_contains "$("$DEVVM" -n "$name" destroy -y)" "and the host key of this agent machine"
    [ ! -e "$pool/$name.hostkey" ] || fail "host key left behind"
}

run_tests
