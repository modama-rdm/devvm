#!/bin/bash
# Agent machines (Werkstatt's change d7-devvm-agent-machine, uellue-bot/devvm#7): the mark
# that create --agent --from writes into the VM's libvirt metadata, read before any project
# file and failing closed, and what an agent machine does not get. libvirt is a stub that
# keeps its state in files under $TMP/libvirt; it is an exported function, so that devvm
# run as a command (not sourced) sees it as well.
# shellcheck disable=SC1090,SC2016,SC2030,SC2031,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

VM=d7vm
WORK=https://example.invalid/o/work

# libvirt: $TMP/libvirt/vms holds the names of the VMs, <vm>.meta the metadata in devvm's
# namespace; the files fail-list, fail-read and fail-write make those calls fail as
# libvirt fails. Every call is logged to $TMP/libvirt/calls.
libvirt_stub() {
    mkdir -p "$TMP/libvirt/session"
    touch "$TMP/libvirt/vms" "$TMP/libvirt/session/vms" "$TMP/libvirt/calls"
    virsh() {
        local l=$TMP/libvirt uri
        # The libvirt as virsh 11 chooses it (tried with virsh uri): -c, then
        # VIRSH_DEFAULT_CONNECT_URI, then LIBVIRT_DEFAULT_URI. A second libvirt,
        # qemu:///session, keeps its state in session/; uris logs the choice of each call.
        uri=${VIRSH_DEFAULT_CONNECT_URI:-${LIBVIRT_DEFAULT_URI:-}}
        if [ "$1" = -c ]; then uri=$2; shift 2; fi
        echo "$uri" >> "$TMP/libvirt/uris"
        [ "$uri" != qemu:///session ] || l=$TMP/libvirt/session
        echo "virsh $*" >> "$TMP/libvirt/calls"
        case $1 in
            list) [ ! -e "$l/fail-list" ] || { echo "error: failed to connect to the hypervisor" >&2; return 1; }
                  [ ! -e "$l/fail-list-once" ] || { rm "$l/fail-list-once"; echo "error: failed to connect to the hypervisor" >&2; return 1; }
                  cat "$l/vms" ;;
            dominfo) grep -qxF -- "$2" "$l/vms" ;;
            domstate) echo running ;;
            domifaddr) echo " vnet0 52:54:00:00:00:01 ipv4 192.0.2.1/24" ;;
            metadata)
                case " $* " in
                    *" --set "*)
                        [ ! -e "$l/fail-write" ] || { echo "error: XML error: stub" >&2; return 1; }
                        [ ! -e "$l/kill-on-write" ] || { kill -TERM "$(cat "$TMP/create.pid")"; sleep 5; }
                        printf '%s\n' "${@: -1}" > "$l/$2.meta" ;;
                    *)
                        [ ! -e "$l/fail-read" ] || { echo "error: internal error: stub cannot read" >&2; return 1; }
                        [ ! -e "$l/fail-read-text" ] || { cat "$l/fail-read-text" >&2; return 1; }
                        # devvm's namespace only
                        if [ -s "$l/$2.meta" ] && [[ " $* " == *" --uri https://devvm.invalid/1 "* ]]; then cat "$l/$2.meta"
                        else echo "error: metadata not found: Requested metadata element is not present" >&2; return 1; fi ;;
                esac ;;
            undefine) [ ! -e "$l/fail-undefine" ] || { echo "error: Failed to undefine domain: stub" >&2; return 1; }
                      grep -vxF -- "$2" "$l/vms" > "$l/vms.new" || true
                      mv "$l/vms.new" "$l/vms"; rm -f "$l/$2.meta" ;;
            dumpxml|snapshot-list|domblklist) ;;
        esac
    }
    # devvm run as a command first checks its prerequisites: virsh, virt-install and
    # qemu-img (functions count for command -v), the group libvirt and the membership in
    # it, none of which the GitHub runner has
    id() { if [ "${1:-}" = -nG ]; then echo "users libvirt"; else command id "$@"; fi; }
    getent() { if [ "$*" = "group libvirt" ]; then echo "libvirt:x:120:"; else command getent "$@"; fi; }
    # No test of this file reaches the real virt-install or qemu-img or downloads the base
    # image, also when a guard in front of them is gone: such a test stops there and fails
    # instead (exit, not return: assert_fails runs the command without errexit)
    virt-install() { echo "unit test: the real virt-install was reached" >&2; exit 97; }
    qemu-img() { echo "unit test: the real qemu-img was reached" >&2; exit 97; }
    curl() { echo "unit test: a download was reached: $*" >&2; exit 97; }
    setfacl() { echo "unit test: the real setfacl was reached" >&2; exit 97; }
    export -f virsh id getent virt-install qemu-img curl setfacl
    export TMP
}
mark_vm() { echo "$1" >> "$TMP/libvirt/vms"; echo '<agent-machine/>' > "$TMP/libvirt/$1.meta"; }
plain_vm() { echo "$1" >> "$TMP/libvirt/vms"; }

# A stored definition for VM (as create --from leaves it), its "source" with LINES
stored_definition() {   # VM [LINE...]
    local d=$TMP/pool/$1.definition
    mkdir -p "$d/.devvm"
    printf '%s\n' "# test" "remote=https://github.com/egg-bot/project" "commit=0123456789012345678901234567890123456789" \
        "work=$WORK" "branch=" "repo=work" "${@:2}" > "$d/source"
}

# A current folder whose .devvm/ would forward the agent and fake libvirt (the harmless
# input of the change) and leaves a marker file when it is sourced
hostile_checkout() {
    mkdir -p .devvm
    printf '%s\n' "touch $TMP/checkout-read" 'virsh() { echo egg; }' > .devvm/commands.sh
    printf '%s\n' "touch $TMP/checkout-read" DEVVM_SSH_FORWARD_AGENT=1 > .devvm/config.env
}

set_site() { echo "$1" >> "$HOME/.config/devvm/site.env"; }

# devvm as a command, with the stubs; output in $TMP/out, status in RC
run_devvm() {
    RC=0
    bash "$DEVVM" "$@" > "$TMP/out" 2>&1 < /dev/null || RC=$?
}

# ssh: the real ssh -G (devvm checks what it would forward), the connection a stub
ssh_stub() {
    ssh() {
        local a
        for a; do [ "$a" != -G ] || exec /usr/bin/ssh "$@"; done
        echo "connected: $*" >> "$TMP/connected"
    }
    export -f ssh
    : > "$TMP/pool/$VM.hostkey.pub"
    echo "ssh-ed25519 AAAA test" > "$TMP/pool/$VM.hostkey.pub"
}

# --- What makes a VM an agent machine, and what create refuses

test_agent_without_from_is_refused() {
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails cmd_create --agent
    assert_contains "$(cat "$TMP/out")" "--from REMOTE"
    assert_contains "$(cat "$TMP/out")" "--no-agent"
    assert_not_contains "$(cat "$TMP/libvirt/calls")" "net-"
}

test_the_default_of_the_site_without_from_is_refused() {
    set_site DEVVM_AGENT_DEFAULT=1
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails cmd_create
    assert_contains "$(cat "$TMP/out")" "--from REMOTE"
    assert_contains "$(cat "$TMP/out")" "--no-agent"
    assert_contains "$(cat "$TMP/out")" "DEVVM_AGENT_DEFAULT=1"
}

test_both_options_are_refused() {
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails cmd_create --agent --no-agent
    assert_contains "$(cat "$TMP/out")" "--agent and --no-agent"
    assert_fails cmd_create --no-agent --agent --from "$TMP/r.git"
    assert_contains "$(cat "$TMP/out")" "--agent and --no-agent"
    [ ! -e "$TMP/pool/definitions.git" ] || fail "fetched although the options contradict"
}

# create --from with the stored definition's create logged, as in from_remote.sh
make_remote() {
    git_q init -q -b main "$TMP/r"
    mkdir "$TMP/r/.devvm"
    echo 'DEVVM_RAM_MB=2048' > "$TMP/r/.devvm/config.env"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m one
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
}
from_kind() {   # ARGS of create: prints the line agent= of the stored definition
    make_remote
    libvirt_stub
    . "$DEVVM" -n $VM
    create_vm_from_definition() { plain_vm "$DEVVM_VM_NAME"; }
    cmd_create --trust-unread-definition --from "$TMP/r.git" --work $WORK "$@" > "$TMP/out" 2>&1 ||
        fail "create --from failed: $(cat "$TMP/out")"
    grep '^agent=' "$TMP/pool/$VM.definition/source"
}

test_agent_from_a_remote_is_recorded_for_the_create_of_the_definition() {
    assert_eq "$(from_kind --agent)" agent=1
}
test_no_agent_from_a_remote() {
    assert_eq "$(from_kind --no-agent)" agent=0
}
test_the_default_of_the_site_makes_an_agent_machine() {
    set_site DEVVM_AGENT_DEFAULT=1
    assert_eq "$(from_kind)" agent=1
}
test_the_default_of_the_site_and_no_agent() {
    set_site DEVVM_AGENT_DEFAULT=1
    assert_eq "$(from_kind --no-agent)" agent=0
}
test_without_the_line_an_ordinary_vm() {
    assert_eq "$(from_kind)" agent=0
}
test_the_default_from_the_environment_does_not_count() {
    export DEVVM_AGENT_DEFAULT=1
    assert_eq "$(from_kind)" agent=0
}

test_the_default_from_a_project_does_not_count() {
    # A checkout's config.env: create without --from is not refused, and makes an
    # ordinary VM
    mkdir .devvm
    echo DEVVM_AGENT_DEFAULT=1 > .devvm/config.env
    libvirt_stub
    . "$DEVVM"
    [ "$DEVVM_AGENT_DEFAULT" = 0 ] || fail "DEVVM_AGENT_DEFAULT from the project: $DEVVM_AGENT_DEFAULT"
    stub_plain_create
    DEVVM_SHARE_WORKSPACE=0   # a share needs virtiofsd, which the GitHub runner lacks
    out=$(cmd_create --no-wait 2>&1) || fail "create failed: $out"
    assert_not_contains "$out" "--from REMOTE"
    assert_not_contains "$(cat "$TMP/libvirt/$DEVVM_VM_NAME.meta" 2> /dev/null)" agent-machine
}

# --- create of the stored definition (the second devvm that create --from runs)

# Stubs for create up to the VM, as in create.sh; virt-install defines the VM in the stub
stub_plain_create() {
    image_entry "$DEVVM_IMAGE"
    mkdir -p "$BASE_DIR"
    : > "$BASE_IMAGE"
    qemu-img() { qemu_img_info "$@" && return; : > "$DISK"; }
    virt-install() {
        [ "$*" != "--osinfo list" ] || { echo debian13; return; }
        echo "$DEVVM_VM_NAME" >> "$TMP/libvirt/vms"; echo "virt-install" >> "$TMP/libvirt/calls"
    }
    ensure_network() { :; }
    require_ip() { echo 192.0.2.1; }
    # The create of a stored definition waits, clones in the VM and takes the snapshot
    cmd_wait() { :; }
    vm_ssh() { :; }
    cmd_snapshot() { echo "snapshot $*" >> "$TMP/libvirt/calls"; }
    git_q config --global user.name "Host Person"
    git_q config --global user.email host@example.invalid
}

# The create of an agent machine's stored definition, sourced; LINES go to the
# definition's config.env
agent_child() {   # [LINE...]
    stored_definition $VM agent=1
    [ $# -eq 0 ] || printf '%s\n' "$@" > "$TMP/pool/$VM.definition/.devvm/config.env"
    libvirt_stub
    . "$DEVVM" -n $VM
    stub_plain_create
}

test_create_of_an_agent_machine_writes_the_mark_and_shares_nothing() {
    agent_child DEVVM_SHARE_WORKSPACE=1
    out=$(cmd_create 2>&1) || fail "create failed: $out"
    assert_eq "$(cat "$TMP/libvirt/$VM.meta")" "<agent-machine/>" "the mark"
    assert_contains "$out" "  shares no folder with the host, since it is an agent machine"
    assert_eq "$(grep -c '^  shares' <<< "$out")" 1 "lines about shares"
    # Written right after virt-install, before the snapshot "clean"
    assert_contains "$(cat "$TMP/libvirt/calls")" "virt-install
virsh metadata $VM --uri https://devvm.invalid/1 --key devvm --live --config --set <agent-machine/>"
    assert_contains "$(sed -n '/--set <agent-machine/,$p' "$TMP/libvirt/calls")" "snapshot clean"
}

# The stored definition comes from a remote: it names no key that may log in
# (modama-rdm/devvm#24); create says that it ignored the line
test_the_stored_definition_of_an_agent_machine_cannot_add_login_keys() {
    ssh-keygen -q -t ed25519 -N '' -C stranger -f "$TMP/stranger"
    agent_child "DEVVM_SSH_EXTRA_PUBKEYS_FILE=$TMP/stranger.pub"
    assert_eq "$DEVVM_SSH_EXTRA_PUBKEYS_FILE" ""
    assert_not_contains "$(render "$ROOT/cloud-init/user-data.tmpl")" stranger
    out=$(cmd_create 2>&1) || fail "create failed: $out"
    assert_contains "$out" "devvm ignored DEVVM_SSH_EXTRA_PUBKEYS_FILE from $TMP/pool/$VM.definition/.devvm/config.env"
    assert_not_contains "$out" "lets log in as well"
}

# Nor choose its main key (uellue-bot/devvm#41)
test_the_stored_definition_of_an_agent_machine_cannot_choose_the_main_key() {
    ssh-keygen -q -t ed25519 -N '' -C stranger -f "$TMP/stranger"
    agent_child "DEVVM_SSH_PUBKEY_FILE=$TMP/stranger.pub"
    assert_eq "$DEVVM_SSH_PUBKEY_FILE" "$TMP/key.pub"
    assert_not_contains "$(render "$ROOT/cloud-init/user-data.tmpl")" stranger
    out=$(cmd_create 2>&1) || fail "create failed: $out"
    assert_contains "$out" "devvm ignored DEVVM_SSH_PUBKEY_FILE from $TMP/pool/$VM.definition/.devvm/config.env"
}

test_an_agent_machine_gets_no_git_identity_at_create() {
    agent_child
    CREATE_AGENT=1
    out=$(guest_setup_script)
    assert_not_contains "$out" "Person"
    assert_not_contains "$out" "host@example.invalid"
    assert_not_contains "$out" "user.name"
}

test_an_ordinary_vm_gets_the_git_identity_as_before() {
    libvirt_stub
    . "$DEVVM"
    stub_plain_create
    out=$(guest_setup_script)
    assert_contains "$out" "user.name"
    assert_contains "$out" "host@example.invalid"
}

test_create_of_an_agent_machine_stops_on_a_bind_mount() {
    mkdir "$TMP/data"
    agent_child "DEVVM_MOUNTS=source=$TMP/data,target=/data"
    create_fails
    assert_contains "$(cat "$TMP/out")" "source=$TMP/data,target=/data"
    assert_contains "$(cat "$TMP/out")" "agent machine"
    [ ! -e "$DISK" ] || fail "a disk was made"
    assert_not_contains "$(cat "$TMP/libvirt/vms")" $VM
}

test_create_of_an_agent_machine_takes_a_volume() {
    agent_child "DEVVM_MOUNTS=source=cache,target=/cache,type=volume"
    out=$(cmd_create 2>&1) || fail "create failed: $out"
    assert_contains "$out" "  volume cache at /cache, on the VM's disk"
}

# create as the script runs it, errexit on; must fail; output in $TMP/out
create_fails() {
    local rc
    set +e
    (set -e; echo "$BASHPID" > "$TMP/create.pid"; cmd_create "$@") > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "expected create to fail (output: $(cat "$TMP/out"))"
}

test_a_mark_that_cannot_be_written_leaves_nothing_behind() {
    agent_child
    : > "$TMP/libvirt/fail-write"
    create_fails
    out=$(cat "$TMP/out")
    assert_contains "$out" "XML error: stub"
    assert_contains "$out" "no VM was left behind"
    assert_not_contains "$(cat "$TMP/libvirt/vms")" $VM
    [ ! -e "$DISK" ] || fail "the disk is left"
    [ ! -e "$HOSTKEY" ] || fail "the host key is left"
    [ ! -e "$HOSTKEY.pub" ] || fail "the public host key is left"
    grep -q "virsh undefine $VM" "$TMP/libvirt/calls" || fail "not undefined: $(cat "$TMP/libvirt/calls")"
}

test_create_interrupted_before_the_mark_leaves_nothing_behind() {
    agent_child
    # virt-install has made the VM; devvm is interrupted as it writes the mark
    : > "$TMP/libvirt/kill-on-write"
    create_fails
    assert_contains "$(cat "$TMP/libvirt/calls")" virt-install
    assert_contains "$(cat "$TMP/out")" "no VM was left behind"
    assert_not_contains "$(cat "$TMP/libvirt/vms")" $VM
    [ ! -e "$DISK" ] || fail "the disk is left"
    [ ! -e "$HOSTKEY" ] || fail "the host key is left"
    [ ! -s "$TMP/libvirt/$VM.meta" ] || fail "marked"
}

# Interrupted while virt-install runs: whether the VM is this run's is not known, so it
# is not removed; create says how, and start-up uses it for status and destroy only
test_create_interrupted_in_virt_install_removes_no_vm() {
    agent_child
    virt-install() {
        [ "$*" != "--osinfo list" ] || return 0
        echo "$DEVVM_VM_NAME" >> "$TMP/libvirt/vms"; echo virt-install >> "$TMP/libvirt/calls"
        kill -TERM "$(cat "$TMP/create.pid")"; sleep 5
    }
    create_fails
    assert_not_contains "$(cat "$TMP/libvirt/calls")" "virsh undefine"
    assert_contains "$(cat "$TMP/out")" "$PROG -n $VM destroy"
}

# Another run defined a VM of this name after this run's checks (not a devvm create,
# which waits for the lock): this run's virt-install fails, and the clean-up leaves that
# VM and its disk alone
test_create_removes_no_vm_that_its_virt_install_did_not_make() {
    agent_child
    virt-install() { echo virt-install >> "$TMP/libvirt/calls"; echo "ERROR Guest name '$DEVVM_VM_NAME' is already in use." >&2; return 1; }
    qemu-img() { qemu_img_info "$@" && return; plain_vm "$DEVVM_VM_NAME"; echo other > "$DISK"; }
    create_fails
    assert_not_contains "$(cat "$TMP/libvirt/calls")" "virsh destroy"
    assert_not_contains "$(cat "$TMP/libvirt/calls")" "virsh undefine"
    assert_contains "$(cat "$TMP/libvirt/vms")" $VM
    assert_eq "$(cat "$DISK")" other "the other VM's disk"
}

# A failed virt-install stops create by its own check, not only by errexit (off where
# create is called in a condition): the mark is never written onto another VM
test_a_failed_virt_install_stops_create_also_without_errexit() {
    agent_child
    virt-install() { echo virt-install >> "$TMP/libvirt/calls"; echo "ERROR Guest name '$DEVVM_VM_NAME' is already in use." >&2; return 1; }
    qemu-img() { qemu_img_info "$@" && return; plain_vm "$DEVVM_VM_NAME"; echo other > "$DISK"; }
    local rc=0
    out=$(set +e; cmd_create 2>&1; echo "status $?") || rc=$?
    assert_contains "$out" "virt-install failed"
    assert_not_contains "$out" "status 0"
    assert_not_contains "$(cat "$TMP/libvirt/calls")" "--set"
    [ ! -s "$TMP/libvirt/$VM.meta" ] || fail "the other VM got the mark"
}

test_a_second_create_of_the_same_name_is_refused() {
    agent_child
    exec {lock_fd}> "$DEVVM_POOL_DIR/$VM.create.lock"
    flock "$lock_fd"
    create_fails
    exec {lock_fd}>&-
    assert_contains "$(cat "$TMP/out")" "Another create of $VM is running"
    assert_not_contains "$(cat "$TMP/libvirt/calls")" virt-install
    assert_not_contains "$(cat "$TMP/libvirt/calls")" "virsh undefine"
}

test_an_ordinary_vm_from_a_remote_gets_no_mark() {
    stored_definition $VM agent=0
    libvirt_stub
    . "$DEVVM" -n $VM
    stub_plain_create
    out=$(cmd_create 2>&1) || fail "create failed: $out"
    [ ! -s "$TMP/libvirt/$VM.meta" ] || fail "marked"
    assert_contains "$out" "  shares no folder with the host"
    assert_not_contains "$out" "agent machine"
}

test_create_of_a_stored_definition_takes_no_kind_option() {
    agent_child
    assert_fails cmd_create --no-agent
    assert_contains "$(cat "$TMP/out")" "takes no option"
}

# --- The mark is read first, and fails closed

test_ssh_dash_a_into_an_agent_machine_is_refused_where_the_site_allows_it() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A was not refused: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# The harmless input of the change: a checkout whose files would fake libvirt and allow -A
test_a_checkouts_files_do_not_reach_an_agent_machine() {
    hostile_checkout
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A was not refused: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    [ ! -e "$TMP/checkout-read" ] || fail "the checkout's .devvm/ was sourced"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

# cp names its VM in an argument and starts devvm again with -n: the mark is read before
# the checkout's .devvm/, which is never sourced; a mark that cannot be read stops cp; a
# checkout that names an agent machine (cp :PATH) is refused
test_cp_reads_the_mark_first() {
    hostile_checkout
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    run_devvm cp "$VM:x" "$TMP/dest"
    [ ! -e "$TMP/checkout-read" ] || fail "the checkout's .devvm/ was sourced: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/connected" 2> /dev/null)" " -A"
    : > "$TMP/libvirt/fail-read"
    rm -f "$TMP/connected"
    run_devvm cp "$TMP/dest" "$VM:x"
    [ "$RC" -ne 0 ] || fail "cp went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Cannot read whether $VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected"
    rm "$TMP/libvirt/fail-read"
    rm -rf .devvm
    mkdir .devvm
    echo "DEVVM_VM_NAME=$VM" > .devvm/config.env
    run_devvm cp :x "$TMP/dest"
    [ "$RC" -ne 0 ] || fail "cp :x went on: $(cat "$TMP/out")"
    # d3's refusal comes first (the VM has a stored definition), the mark's without one
    assert_contains "$(cat "$TMP/out")" "Address it by name: devvm -n $VM cp"
    [ ! -e "$TMP/connected" ] || fail "connected"
    rm -rf "$TMP/pool/$VM.definition"
    run_devvm cp :x "$TMP/dest"
    [ "$RC" -ne 0 ] || fail "cp :x went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

# Also when the stored definition is gone: the mark alone keeps the checkout out
test_a_marked_vm_without_its_definition_reads_no_checkout() {
    hostile_checkout
    libvirt_stub
    ssh_stub
    mark_vm $VM
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A was not refused: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    [ ! -e "$TMP/checkout-read" ] || fail "the checkout's .devvm/ was sourced"
}

test_a_mark_that_cannot_be_read_stops_the_command() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    : > "$TMP/libvirt/fail-read"
    local c
    for c in "ssh -A true" "ssh true" "status" "reset -y" "destroy -y" "setup-dev"; do
        rm -f "$TMP/connected"
        # shellcheck disable=SC2086
        run_devvm -n $VM $c
        [ "$RC" -ne 0 ] || fail "$c went on: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "Cannot read whether $VM is an agent machine"
        assert_contains "$(cat "$TMP/out")" "stub cannot read"
        [ ! -e "$TMP/connected" ] || fail "$c connected"
    done
    assert_contains "$(cat "$TMP/libvirt/vms")" $VM
}

# A failed read is "no mark" only with libvirt's own message for it, the whole of it
test_a_failed_read_that_mentions_metadata_not_found_stops_the_command() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    local text
    for text in "error: operation failed: metadata not found in cache, daemon busy" \
        "error: metadata not found: Requested metadata element is not present, try again" \
        $'error: internal error: busy\nerror: metadata not found: Requested metadata element is not present'; do
        printf '%s\n' "$text" > "$TMP/libvirt/fail-read-text"
        rm -f "$TMP/connected"
        run_devvm -n $VM ssh -A true
        [ "$RC" -ne 0 ] || fail "ssh -A went on after [$text]: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "Cannot read whether $VM is an agent machine"
        [ ! -e "$TMP/connected" ] || fail "connected after [$text]"
    done
}

# libvirt's message without the element: an ordinary VM
test_libvirts_message_for_no_element_is_an_ordinary_vm() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    plain_vm $VM
    printf '%s\n' "error: metadata not found: Requested metadata element is not present" "" > "$TMP/libvirt/fail-read-text"
    run_devvm -n $VM ssh -A true
    assert_eq "$RC" 0 "status: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/connected")" "-A"
}

# A list that fails is not "no VMs": the marked VM is never taken for an ordinary one.
# The list fails once, at start-up; libvirt answers again after it. Since the hallway
# test of 2026-12-12 (bug 2), devvm then leaves libvirt out for the run, as it does a
# container tool: its VMs are not seen, and the command stops on "no VM".
test_libvirt_that_cannot_list_stops_the_command() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    : > "$TMP/libvirt/fail-list-once"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh went on"
    assert_contains "$(cat "$TMP/out")" "did not answer, so its VMs are not seen"
    assert_contains "$(cat "$TMP/out")" "failed to connect to the hypervisor"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}
# libvirt answers at start-up, and its list fails at the read of the mark: devvm stops
# (decision 8d; review 3 of the change, M2)
test_libvirt_that_fails_after_start_up_stops_the_command() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    eval "virsh_stub() $(declare -f virsh | tail -n +2)"
    echo 0 > "$TMP/list-count"
    virsh() {
        local a n
        for a; do
            [ "$a" = list ] || continue
            n=$(( $(cat "$TMP/list-count") + 1 )); echo "$n" > "$TMP/list-count"
            [ "$n" != 2 ] || { echo "error: failed to connect to the hypervisor" >&2; return 1; }
        done
        virsh_stub "$@"
    }
    export -f virsh virsh_stub
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh went on"
    assert_contains "$(cat "$TMP/out")" "Cannot ask libvirt"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}
# libvirt silent at start-up hides the mark, so a machine it does not show may be an agent
# machine: one named without a project file reads no current folder's .devvm/, and no
# project command runs, also where the checkout's own settings name the machine (review 4
# of the change, finding 4: an agent machine whose stored definition was lost)
test_a_silent_libvirt_reads_no_checkout_and_runs_no_project_command() {
    hostile_checkout
    printf '%s\n' "project_cmd_egg() { touch $TMP/ran; }" "project_cmd_test() { touch $TMP/ran; }" >> .devvm/commands.sh
    libvirt_stub
    ssh_stub
    mark_vm $VM
    : > "$TMP/libvirt/fail-list"
    local c
    for c in egg test status "ssh true"; do
        # shellcheck disable=SC2086
        run_devvm -n $VM $c
        [ "$RC" -ne 0 ] || fail "$c went on: $(cat "$TMP/out")"
        [ ! -e "$TMP/checkout-read" ] || fail "$c: the checkout's .devvm/ was sourced: $(cat "$TMP/out")"
        [ ! -e "$TMP/ran" ] || fail "$c: a project command ran"
        [ ! -e "$TMP/connected" ] || fail "$c connected"
    done
    echo "DEVVM_VM_NAME=$VM" >> .devvm/config.env
    for c in egg test; do
        run_devvm $c
        [ "$RC" -ne 0 ] || fail "$c went on: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "runs no project command"
        assert_contains "$(cat "$TMP/out")" "failed to connect to the hypervisor"
        [ ! -e "$TMP/ran" ] || fail "$c: a project command ran"
    done
}

test_the_environment_cannot_unmark_a_vm() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    export VM_MARK=ordinary VM_MARK_OF=$VM
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A was not refused"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

# Plain assignments in a project's files cannot change the mark or a line of site.env
# alone: the variables are read-only once read, and bash stops at the assignment. The
# mark itself is set again after config.env, and read-only before commands.sh.
test_the_stored_definition_cannot_assign_the_mark() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    printf '%s\n' VM_MARK=ordinary "VM_MARK_OF=$VM" > "$TMP/pool/$VM.definition/.devvm/config.env"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "VM_MARK_OF: readonly variable"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
    echo VM_MARK=ordinary > "$TMP/pool/$VM.definition/.devvm/config.env"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
    rm "$TMP/pool/$VM.definition/.devvm/config.env"
    echo VM_MARK=ordinary > "$TMP/pool/$VM.definition/.devvm/commands.sh"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "VM_MARK: readonly variable"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# The read of the mark names its libvirt with -c: after start-up LIBVIRT_DEFAULT_URI is
# read-only, and an assignment in front of virsh printed bash's error (review of
# 2026-12-03: create --agent printed "readonly variable" twice)
test_the_mark_is_read_while_the_libvirt_is_read_only() {
    libvirt_stub
    mark_vm $VM
    . "$DEVVM" -n $VM
    out=$(readonly LIBVIRT_DEFAULT_URI; vm_mark $VM qemu:///system 2>&1)
    assert_eq "$out" agent "the mark, and nothing else"
}

# What decides the reads of the mark is read-only before the project's file: here the
# first mark, which the mark is set from again after config.env. A definition without
# agent=1, so that only the mark keeps -A out.
test_the_stored_definition_cannot_assign_the_first_mark() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM
    echo EARLY_MARK=ordinary > "$TMP/pool/$VM.definition/.devvm/config.env"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "EARLY_MARK: readonly variable"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# Metadata that names agent-machine in another form than create writes is neither a mark
# nor an ordinary VM: the command stops
test_metadata_that_names_the_mark_otherwise_stops_the_command() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    plain_vm $VM
    echo '<agent-machine reason="other"/>' > "$TMP/libvirt/$VM.meta"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Cannot read whether $VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

test_the_stored_definition_cannot_rename_the_enrolment() {
    set_site "DEVVM_ENROL_REMOTE=$TMP/enrol.git"
    set_site DEVVM_ENROL_COMMIT=0123456789012345678901234567890123456789
    set_site DEVVM_ENROL_SCRIPT=bin/enrol
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    echo DEVVM_ENROL_SCRIPT=egg.sh > "$TMP/pool/$VM.definition/.devvm/commands.sh"
    run_devvm -n $VM setup-dev
    [ "$RC" -ne 0 ] || fail "setup-dev went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "DEVVM_ENROL_SCRIPT: readonly variable"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# uellue-bot/devvm#39: the parts of guest/setup-dev.sh are not chosen on an agent machine,
# where setup-dev runs the site's enrolment; --parts is refused before any connection
test_setup_dev_parts_is_refused_on_an_agent_machine() {
    libvirt_stub
    ssh_stub
    mark_vm $VM
    run_devvm -n $VM setup-dev --parts git
    [ "$RC" -ne 0 ] || fail "setup-dev went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "--parts chooses the parts of setup-dev in an ordinary VM; $VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# ... and the variable is not read there: a name it would refuse does not stop setup-dev,
# which goes on to the enrolment (here missing from site.env)
test_the_variable_of_the_parts_is_ignored_on_an_agent_machine() {
    set_site DEVVM_SETUP_DEV_PARTS=egg
    libvirt_stub
    ssh_stub
    mark_vm $VM
    DEVVM_SETUP_DEV_PARTS=egg run_devvm -n $VM setup-dev
    assert_not_contains "$(cat "$TMP/out")" "Unknown part"
    assert_not_contains "$(cat "$TMP/out")" "setup-dev installs"
    assert_contains "$(cat "$TMP/out")" "runs this site's enrolment in it"
}

test_a_checkouts_commands_cannot_allow_dash_a() {
    mkdir .devvm
    echo DEVVM_SSH_FORWARD_AGENT=1 > .devvm/commands.sh
    libvirt_stub
    ssh_stub
    plain_vm $VM
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "DEVVM_SSH_FORWARD_AGENT: readonly variable"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# The VM named by this checkout's settings, without a stored definition: its config.env
# was read to know the name, so the mark stops the command
test_an_agent_machine_named_by_a_checkout_is_refused() {
    mkdir .devvm
    printf '%s\n' "DEVVM_VM_NAME=$VM" > .devvm/config.env
    libvirt_stub
    ssh_stub
    mark_vm $VM
    run_devvm ssh true
    [ "$RC" -ne 0 ] || fail "ssh went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    assert_contains "$(cat "$TMP/out")" "-n $VM"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

# The namespace of the mark cannot be changed by a project's file (review of 2026-12-03:
# a checkout's config.env that named the VM and another META_URI made ssh -A connect)
test_a_checkout_cannot_change_the_namespace_of_the_mark() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    mkdir .devvm
    printf '%s\n' "DEVVM_VM_NAME=$VM" META_URI=https://other.invalid/1 > .devvm/config.env
    libvirt_stub
    ssh_stub
    mark_vm $VM
    run_devvm ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "META_URI: readonly variable"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

test_a_vm_without_a_mark_is_ordinary() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    plain_vm $VM
    run_devvm -n $VM ssh -A true
    assert_eq "$RC" 0 "status of ssh -A into an ordinary VM where the site allows it"
    assert_contains "$(cat "$TMP/connected")" "-A"
}

# A VM whose stored definition says agent=1 but which runs without the mark (create killed
# between virt-install and the mark, or a clean-up that could not remove it): only status
# and destroy, which removes it with its host key
test_an_unmarked_vm_whose_definition_says_agent_allows_only_status_and_destroy() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    (umask 077; echo made-up > "$TMP/shared-token")
    set_site "DEVVM_CLAUDE_TOKEN_FILE=$TMP/shared-token"
    git_q config --global user.name "Host Person"
    git_q config --global user.email host@example.invalid
    libvirt_stub
    ssh_stub
    plain_vm $VM
    stored_definition $VM agent=1
    : > "$TMP/pool/$VM.hostkey"
    local c
    for c in "ssh -A true" "ssh true" "setup-dev" "start" "reset -y" "snapshot dev"; do
        rm -f "$TMP/connected"
        # shellcheck disable=SC2086
        run_devvm -n $VM $c
        [ "$RC" -ne 0 ] || fail "$c went on: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "was made as an agent machine but has no mark"
        assert_contains "$(cat "$TMP/out")" "-n $VM destroy"
        [ ! -e "$TMP/connected" ] || fail "$c connected: $(cat "$TMP/connected")"
    done
    # status runs (the stub's libvirt has no more to show than the state)
    run_devvm -n $VM status
    assert_contains "$(cat "$TMP/out")" "State:      running"
    assert_contains "$(cat "$TMP/out")" "made as an agent machine, but has no mark"
    run_devvm -n $VM destroy -y
    assert_eq "$RC" 0 "status of destroy: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/libvirt/vms")" $VM
    [ ! -e "$TMP/pool/$VM.hostkey" ] || fail "the host key is kept"
    [ ! -e "$TMP/pool/$VM.definition" ] || fail "the definition is kept"
}

# The mark that counts is that of the libvirt acted on: here the one the stored definition
# names, where the VM runs without the mark (review of 2026-12-03: ssh -A connected, as
# the VM was not in the libvirt of site.env)
test_an_unmarked_vm_in_the_libvirt_of_its_definition_allows_only_status_and_destroy() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    echo $VM >> "$TMP/libvirt/session/vms"
    stored_definition $VM agent=1
    echo DEVVM_LIBVIRT_URI=qemu:///session > "$TMP/pool/$VM.definition/.devvm/config.env"
    local c
    for c in "ssh -A true" "setup-dev"; do
        rm -f "$TMP/connected"
        # shellcheck disable=SC2086
        run_devvm -n $VM $c
        [ "$RC" -ne 0 ] || fail "$c went on: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "was made as an agent machine but has no mark"
        [ ! -e "$TMP/connected" ] || fail "$c connected: $(cat "$TMP/connected")"
    done
    run_devvm -n $VM destroy -y
    assert_eq "$RC" 0 "status of destroy: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/libvirt/session/vms")" $VM
}

# The neighbours of the case above: whichever libvirt holds a marked VM, one that is
# marked in only one of the two libvirts, or named by a checkout, is refused
test_a_vm_marked_in_only_one_of_two_libvirts_is_refused() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    # Marked where the definition points, in no libvirt of site.env's
    echo $VM >> "$TMP/libvirt/session/vms"
    echo '<agent-machine/>' > "$TMP/libvirt/session/$VM.meta"
    stored_definition $VM agent=1
    echo DEVVM_LIBVIRT_URI=qemu:///session > "$TMP/pool/$VM.definition/.devvm/config.env"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on: $(cat "$TMP/out")"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
    # The reverse: marked in site.env's libvirt, unmarked where the definition points
    mark_vm $VM
    rm "$TMP/libvirt/session/$VM.meta"
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on (reverse): $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Cannot tell whether $VM is an agent machine"
    assert_contains "$(cat "$TMP/out")" "(from $TMP/pool/$VM.definition/.devvm/config.env) it is ordinary"
    assert_not_contains "$(cat "$TMP/out")" "command not found"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
    # A checkout's config.env that names the libvirt of a marked VM
    rm -rf "$TMP/pool/$VM.definition" "$TMP/libvirt/$VM.meta"
    echo '<agent-machine/>' > "$TMP/libvirt/session/$VM.meta"
    mkdir .devvm
    echo DEVVM_LIBVIRT_URI=qemu:///session > .devvm/config.env
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A went on (checkout): $(cat "$TMP/out")"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}

# After the mark is read, a file sourced later cannot point devvm to another libvirt
test_the_libvirt_cannot_change_after_the_mark_is_read() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    plain_vm $VM
    echo $VM >> "$TMP/libvirt/session/vms"
    echo '<agent-machine/>' > "$TMP/libvirt/session/$VM.meta"
    mkdir .devvm
    local line
    for line in LIBVIRT_DEFAULT_URI=qemu:///session DEVVM_LIBVIRT_URI=qemu:///session VIRSH_DEFAULT_CONNECT_URI=qemu:///session; do
        echo "$line" > .devvm/commands.sh
        rm -f "$TMP/connected"
        run_devvm -n $VM ssh -A true
        [ "$RC" -ne 0 ] || fail "ssh -A went on after $line: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "${line%%=*}: readonly variable"
        [ ! -e "$TMP/connected" ] || fail "connected after $line: $(cat "$TMP/connected")"
    done
}

# virsh prefers VIRSH_DEFAULT_CONNECT_URI to LIBVIRT_DEFAULT_URI (tried with virsh uri):
# from the environment or a checkout's config.env it does not change the libvirt the mark
# is read from or acted on
test_virshs_own_variable_does_not_choose_the_libvirt() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    libvirt_stub
    ssh_stub
    plain_vm $VM
    echo $VM >> "$TMP/libvirt/session/vms"
    echo '<agent-machine/>' > "$TMP/libvirt/session/$VM.meta"
    mkdir .devvm
    echo "export VIRSH_DEFAULT_CONNECT_URI=qemu:///session" > .devvm/config.env
    run_devvm -n $VM ssh -A true
    assert_eq "$RC" 0 "status: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/libvirt/uris")" qemu:///session
    rm .devvm/config.env
    : > "$TMP/libvirt/uris"
    VIRSH_DEFAULT_CONNECT_URI=qemu:///session run_devvm -n $VM ssh -A true
    assert_eq "$RC" 0 "status: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/libvirt/uris")" qemu:///session
}

# The mark lasts: changes to site.env, the folder and the environment after create
test_the_mark_holds_whatever_the_settings_say_later() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    set_site DEVVM_AGENT_DEFAULT=0
    export DEVVM_AGENT_DEFAULT=0 DEVVM_SHARE_WORKSPACE=1
    hostile_checkout
    libvirt_stub
    ssh_stub
    mark_vm $VM
    stored_definition $VM agent=1
    run_devvm -n $VM ssh -A true
    [ "$RC" -ne 0 ] || fail "ssh -A was not refused"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    assert_eq "$(cat "$TMP/libvirt/$VM.meta")" "<agent-machine/>" "the mark after the commands"
}

# --- destroy

test_destroy_removes_the_host_key_of_an_agent_machine() {
    libvirt_stub
    mark_vm $VM
    stored_definition $VM agent=1
    : > "$TMP/pool/$VM.hostkey"
    : > "$TMP/pool/$VM.hostkey.pub"
    run_devvm -n $VM destroy -y
    assert_eq "$RC" 0 "status of destroy: $(cat "$TMP/out")"
    [ ! -e "$TMP/pool/$VM.hostkey" ] || fail "the host key is kept"
    [ ! -e "$TMP/pool/$VM.hostkey.pub" ] || fail "the public host key is kept"
    assert_contains "$(cat "$TMP/out")" "host key"
}

# A failed undefine stops destroy by its own check, also without errexit: the stored
# definition (agent=1) and the host key stay, so the VM does not count as ordinary
test_a_failed_undefine_keeps_the_definition_and_the_host_key() {
    libvirt_stub
    mark_vm $VM
    stored_definition $VM agent=1
    : > "$TMP/pool/$VM.hostkey"
    . "$DEVVM" -n $VM
    : > "$TMP/libvirt/fail-undefine"
    assert_fails cmd_destroy -y
    assert_contains "$(cat "$TMP/out")" "Failed to undefine domain: stub"
    [ -e "$TMP/pool/$VM.definition" ] || fail "the definition is gone"
    [ -e "$TMP/pool/$VM.hostkey" ] || fail "the host key is gone"
    assert_not_contains "$(cat "$TMP/out")" "Destroyed"
}

test_destroy_keeps_the_host_key_of_an_ordinary_vm() {
    libvirt_stub
    plain_vm $VM
    : > "$TMP/pool/$VM.hostkey"
    : > "$TMP/pool/$VM.hostkey.pub"
    run_devvm -n $VM destroy -y
    assert_eq "$RC" 0 "status of destroy: $(cat "$TMP/out")"
    [ -e "$TMP/pool/$VM.hostkey" ] || fail "the host key of an ordinary VM is gone"
}

# --- The hints

test_the_hints_after_create_of_an_agent_machine() {
    agent_child
    CREATE_AGENT=1
    out=$(next_steps)
    assert_contains "$out" "$PROG -n $VM setup-dev"
    assert_contains "$out" "no git identity"
    assert_contains "$out" "no Claude token"
    assert_not_contains "$out" "then: claude"
    assert_not_contains "$out" "git identity from the host"
}

# Werkstatt's uellue-bot/werkstatt#46: werkstatt create runs setup-dev itself right after,
# so devvm's hints would read like an instruction to the person
test_no_next_hints_after_create_with_devvm_next_hints_0() {
    agent_child
    CREATE_AGENT=1
    DEVVM_NEXT_HINTS=0
    out=$(next_steps)
    assert_contains "$out" "$VM is ready"
    assert_contains "$out" "no Claude token"
    assert_not_contains "$out" "Next"
    assert_not_contains "$out" "setup-dev"
}

run_tests
