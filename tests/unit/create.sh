#!/bin/bash
# create: what it checks before it makes anything, what it leaves behind when it fails,
# and the hints it prints. libvirt, virt-install and the image tools are replaced by stubs.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# Stubs for a create that gets as far as virt-install. NET_START_ERROR: libvirt's text
# when the network cannot be started; it is inactive, and not started, until then.
stub_create() {
    DEVVM_SHARE_WORKSPACE=0
    image_entry "$DEVVM_IMAGE"
    mkdir -p "$BASE_DIR"
    : > "$BASE_IMAGE"
    NET_STATE=no
    virsh() {
        case "$1" in
            dominfo) return 1 ;;
            net-info) echo "Active:         $NET_STATE" ;;
            net-start)
                if [ -n "${NET_START_ERROR:-}" ]; then echo "$NET_START_ERROR" >&2; return 1; fi
                NET_STATE=yes ;;
        esac
    }
    qemu-img() { qemu_img_info "$@" && return; : > "$DISK"; }
    virt-install() { :; }
    require_ip() { echo 192.0.2.1; }
}

test_create_with_a_network_that_cannot_start_leaves_no_disk() {
    . "$DEVVM"
    stub_create
    NET_START_ERROR="error: Failed to start network default
error: internal error: Network is already in use by interface eth0"
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "Network is already in use by interface eth0"
    assert_contains "$(cat "$TMP/out")" "subnet"
    [ ! -e "$DISK" ] || fail "disk $DISK was made"
}

# A pool the QEMU user of qemu:///system cannot reach (under a folder of mode 0700) stops
# create before the base image is downloaded, not at virt-install's "Permission denied"
# after it [uellue-bot/devvm#27, point 2]
test_create_with_a_pool_qemu_cannot_reach_stops_before_the_download() {
    . "$DEVVM"
    stub_create
    rm -f "$BASE_IMAGE"
    image_download() { touch "$TMP/downloaded"; }
    chmod o-x "$TMP"
    create_fails
    assert_contains "$(cat "$TMP/out")" "$(qemu_user) cannot reach $TMP/pool: others cannot search $TMP (mode"
    assert_contains "$(cat "$TMP/out")" "chmod o+x $TMP"
    [ ! -e "$TMP/downloaded" ] || fail "the image was downloaded"
    [ ! -e "$DISK" ] || fail "disk $DISK was made"
    # A folder with an ACL is not judged: virt-manager grants the QEMU user search so
    # (ls -ld shows a + after the mode; setfacl is not everywhere, so ls plays it)
    ls() { if [ "$1 $2" = "-ld $TMP" ]; then echo "drwx------+ 2 u u 40 Dec 15 12:00 $TMP"; else command ls "$@"; fi; }
    cmd_create --no-wait > "$TMP/out" 2>&1 || fail "create with an ACL failed: $(cat "$TMP/out")"
    [ -e "$TMP/downloaded" ] || fail "the image was not downloaded"
}

# A pool the user cannot write to (a folder of root's, or one changed after setup) stops
# create before its first write, the create lock, with what to do [uellue-bot/devvm#35]
test_create_with_a_pool_the_user_cannot_write_to_stops_before_its_first_write() {
    [ "$(id -u)" != 0 ] || skip "root can write to the folder"
    . "$DEVVM"
    stub_create
    image_download() { touch "$TMP/downloaded"; }
    chmod o+x "$TMP"
    chmod 555 "$TMP/pool"
    create_fails
    chmod 755 "$TMP/pool"
    assert_contains "$(cat "$TMP/out")" "$(id -un) cannot write to the pool folder $TMP/pool (DEVVM_POOL_DIR, set in"
    assert_contains "$(cat "$TMP/out")" "    sudo chown $(id -un) $TMP/pool"
    assert_contains "$(cat "$TMP/out")" "Nothing was made."
    assert_not_contains "$(cat "$TMP/out")" "Permission denied"
    [ ! -e "$TMP/pool/$DEVVM_VM_NAME.create.lock" ] || fail "the lock was made"
    [ ! -e "$TMP/downloaded" ] || fail "the image was downloaded"
}

test_create_with_a_searchable_pool_downloads() {
    . "$DEVVM"
    stub_create
    image_download() { touch "$TMP/downloaded"; }
    chmod o+x "$TMP"
    cmd_create --no-wait > "$TMP/out" 2>&1 || fail "create failed: $(cat "$TMP/out")"
    [ -e "$TMP/downloaded" ] || fail "the image was not downloaded"
}

# A base image with a wrong checksum: tests/unit/image.sh

# Two creates at once (Werkstatt makes machines in parallel): virt-install of a user on
# qemu:///system uploads the cloud-init ISO into a pool of libvirt's, and two at once fail
# with "pool 'boot-scratch' already exists" or "has asynchronous jobs running" (hallway
# test of Werkstatt's change "distros", 2026-12-12). devvm runs one virt-install at a time
# per pool; the stub fails as libvirt does when a second one runs during the first.
test_two_creates_at_once_run_virt_install_one_after_the_other() {
    . "$DEVVM"
    stub_create
    virt-install() {
        [ "$*" != "--osinfo list" ] || return 0
        mkdir "$TMP/virt-install-running" 2> /dev/null ||
            { echo "ERROR    pool 'boot-scratch' already exists" >&2; return 1; }
        sleep 1
        rmdir "$TMP/virt-install-running"
    }
    create_named() {   # NAME
        local DEVVM_VM_NAME=$1 DISK=$TMP/pool/$1.qcow2 HOSTKEY=$TMP/pool/$1.hostkey \
            KNOWN_HOSTS=$TMP/pool/$1.known_hosts
        cmd_create --no-wait
    }
    local name pids=()
    for name in one two; do
        create_named "$name" > "$TMP/out-$name" 2>&1 &
        pids+=("$!")
    done
    for name in one two; do
        wait "${pids[0]}" || fail "create of $name: $(cat "$TMP/out-$name")"
        pids=("${pids[@]:1}")
    done
}

# create --no-wait as the script runs it, with errexit on (assert_fails would switch it
# off); it must fail, its output is in $TMP/out
create_fails() {
    local rc
    set +e
    (set -e; cmd_create --no-wait) > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "expected create to fail (output: $(cat "$TMP/out"))"
}

test_failed_create_leaves_no_disk_and_can_be_repeated() {
    . "$DEVVM"
    stub_create
    virt-install() { echo "ERROR    Network not found"; return 1; }
    create_fails
    assert_contains "$(cat "$TMP/out")" "Network not found"
    [ ! -e "$DISK" ] || fail "disk $DISK is left after the failed create"
    create_fails
    assert_not_contains "$(cat "$TMP/out")" "destroy"
    # A create that went through keeps its disk, also when what follows fails
    virt-install() { :; }
    require_ip() { echo "No IP address" >&2; exit 1; }
    create_fails
    [ -e "$DISK" ] || fail "disk $DISK of a VM that was made is gone"
}

# NEW_DISK from the environment is not devvm's: a failure before the disk is made must
# not delete what it names
test_create_does_not_delete_a_disk_named_in_the_environment() {
    : > "$TMP/precious.qcow2"
    export NEW_DISK=$TMP/precious.qcow2
    . "$DEVVM"
    stub_create
    render() { echo "render failed" >&2; return 1; }
    create_fails
    [ -e "$TMP/precious.qcow2" ] || fail "create deleted the file NEW_DISK named: $(cat "$TMP/out")"
}

# virt-install defined the VM and was then interrupted or failed: the disk is its
test_create_keeps_the_disk_of_a_vm_that_exists() {
    . "$DEVVM"
    stub_create
    DEFINED=$TMP/defined
    virsh() {
        case "$1" in
            dominfo) [ -e "$DEFINED" ] ;;
            net-info) echo "Active: yes" ;;
        esac
    }
    virt-install() { : > "$DEFINED"; return 1; }
    create_fails
    [ -e "$DISK" ] || fail "create deleted the disk of a VM that exists"
}

# grep -q exits at the first match; under pipefail a virsh that is still writing then
# fails the pipeline, and the active network looked inactive (seen with real libvirt)
test_create_finds_an_active_network_when_virsh_writes_on() {
    . "$DEVVM"
    stub_create
    virsh() {
        case "$1" in
            dominfo) return 1 ;;
            net-info) echo "Active:         yes"; seq 1 200000 ;;
            net-start) echo "error: network is already active" >&2; return 1 ;;
        esac
    }
    out=$(set -o pipefail; cmd_create --no-wait 2>&1) || fail "create failed: $out"
}

# A network that is active although net-info did not say so is no failure
test_create_goes_on_when_net_start_says_already_active() {
    . "$DEVVM"
    stub_create
    virsh() {
        case "$1" in
            dominfo) return 1 ;;
            net-info) echo "no idea" ;;
            net-start) echo "error: Requested operation is not valid: network is already active" >&2; return 1 ;;
        esac
    }
    out=$(cmd_create --no-wait 2>&1) || fail "create failed: $out"
}

# libvirt's output is translated in other locales
test_create_finds_an_active_network_in_any_locale() {
    . "$DEVVM"
    stub_create
    virsh() {
        case "$1" in
            dominfo) return 1 ;;
            net-info) if [ "${LC_ALL:-}" = C ]; then echo "Active:         yes"; else echo "Aktiv:          ja"; fi ;;
            net-start) echo "error: network is already active" >&2; return 1 ;;
        esac
    }
    out=$(cmd_create --no-wait 2>&1) || fail "create failed: $out"
}

# The commands a hint names address the VM the user addressed: with -n or from the
# environment they say -n NAME, as the VM of this checkout would not be the one
test_create_hint_names_the_vm_given_with_n() {
    . "$DEVVM" -n other
    stub_create
    out=$(cmd_create --no-wait 2>&1)
    assert_contains "$out" "Next: $PROG -n other wait && $PROG -n other snapshot"
}

test_hints_leave_out_n_for_the_vm_of_the_checkout() {
    . "$DEVVM"
    stub_create
    out=$(cmd_create --no-wait 2>&1)
    assert_contains "$out" "Next: $PROG wait && $PROG snapshot"
}

test_next_steps_name_the_vm_given_in_the_environment() {
    export DEVVM_VM_NAME=other
    . "$DEVVM"
    out=$(next_steps)
    assert_contains "$out" "$PROG -n other setup-dev"
    assert_contains "$out" "$PROG -n other ssh"
    assert_contains "$out" "$PROG -n other snapshot dev"
    assert_contains "$out" "$PROG -n other test"
    assert_not_contains "$out" "$PROG setup-dev"
}

# Outside a git repository, a VM without a shared workspace has no checkout to push, and
# no DEVVM_VM_REPO: create got to its end with "unbound variable" (set -u, as the script
# runs). uellue-bot/devvm#10
test_create_outside_a_repository_without_a_shared_workspace_ends_with_its_hints() {
    mkdir "$TMP/plain"
    cd "$TMP/plain"
    . "$DEVVM" -n other
    stub_create
    cmd_wait() { :; }
    vm_ssh() { :; }
    cmd_snapshot() { :; }
    out=$(set -u; cmd_create 2>&1) || fail "create failed: $out"
    assert_contains "$out" "$PROG -n other ssh"
    assert_not_contains "$out" "$PROG -n other push"
}

test_setup_dev_hint_names_the_vm_given_with_n() {
    . "$DEVVM" -n other
    vm_run() { :; }
    require_vm() { :; }
    virsh() { [ "$1" != -c ] || shift 2; [ "$1" != list ] || echo other; [ "$1" != metadata ] || { echo "error: metadata not found: Requested metadata element is not present" >&2; return 1; }; }
    out=$(cmd_setup_dev)
    assert_contains "$out" "Next: $PROG -n other ssh"
    assert_contains "$out" "$PROG -n other snapshot dev, and later $PROG -n other reset dev"
}

# What create shares, said before it creates anything (uellue-bot/devvm#2, third
# proposal; Werkstatt's change d7-devvm-agent-machine, which took d2's one requirement).
# The stubs that make the disk and the VM write to the output, so that the order shows.
stub_create_in_order() {
    stub_create
    qemu-img() { qemu_img_info "$@" && return; echo "STUB: disk made"; : > "$DISK"; }
    virt-install() { echo "STUB: VM made"; }
}

test_create_says_what_it_shares_before_it_creates() {
    mkdir "$TMP/data"
    . "$DEVVM"
    stub_create_in_order
    DEVVM_SHARE_WORKSPACE=1
    DEVVM_MOUNTS="source=$TMP/data,target=/data,readonly source=build,target=/build,type=volume"
    # A host without virtiofsd (the GitHub runner) stops right after the lines
    out=$(cmd_create --no-wait 2>&1) || true
    assert_contains "$out" "  shares $TMP/repo at /workspaces/repo, writable"
    assert_contains "$out" "  shares $TMP/data at /data, read-only"
    assert_contains "$out" "  volume build at /build, on the VM's disk"
    # Right after the size, and before the disk
    assert_contains "$out" "GB disk
  shares $TMP/repo"
    if [[ $out == *"STUB: disk made"* ]]; then
        [[ ${out%%STUB: disk made*} == *"on the VM's disk"* ]] || fail "the shares came after the disk: $out"
        assert_not_contains "${out#*STUB: disk made}" "  shares"
    fi
}

# N10: where libvirt runs virtiofsd as root without mapping ids (a virtiofsd before 1.13,
# e.g. Ubuntu 24.04's), root in the VM can leave a setuid-root program or a device node in
# a writable shared folder; create warns, after the shares
test_create_warns_about_writable_shared_folders() {
    mkdir "$TMP/data" "$TMP/ro"
    . "$DEVVM"
    stub_create_in_order
    own_virtiofsd() { return 1; }
    # A virtiofsd, also on a host without one (CI's job containers)
    virtiofsd_bin() { echo /usr/libexec/virtiofsd; }
    DEVVM_SHARE_WORKSPACE=1
    DEVVM_MOUNTS="source=$TMP/data,target=/data source=$TMP/ro,target=/ro,readonly"
    out=$(cmd_create --no-wait 2>&1) || true
    assert_contains "$out" "  shares $TMP/ro at /ro, read-only
Warning: root in the VM can leave a program in $TMP/repo, $TMP/data that runs as root on this host
(setuid), or a device node there"
    assert_contains "$out" "DEVVM_SHARE_WORKSPACE=0 or read-only folders avoid it"
    assert_not_contains "$out" "serves them as you"
    assert_not_contains "$out" "$TMP/ro that runs"
    # Read-only folders only: no warning
    DEVVM_SHARE_WORKSPACE=0 DEVVM_MOUNTS="source=$TMP/ro,target=/ro,readonly"
    out=$(cmd_create --no-wait 2>&1) || true
    assert_not_contains "$out" "Warning: root in the VM"
}

test_create_says_when_it_shares_nothing() {
    . "$DEVVM"
    stub_create_in_order
    out=$(cmd_create --no-wait 2>&1)
    assert_contains "$out" "GB disk
  shares no folder with the host
STUB: disk made"
    assert_eq "$(grep -c shares <<< "$out")" 1 "lines about shares"
}

test_create_with_n_after_the_command_says_where_n_goes() {
    . "$DEVVM"
    stub_create
    assert_fails cmd_create -n other
    assert_contains "$(cat "$TMP/out")" "goes before the command: $PROG -n other create"
}

# The size: each value with where it comes from; at a terminal each can be changed and
# the whole is confirmed, without one the values are taken and said (uellue-bot/devvm#22)
test_create_without_a_terminal_says_the_size_and_where_each_value_comes_from() {
    echo "DEVVM_RAM_MB=4096" >> "$HOME/.config/devvm/site.env"
    mkdir -p .devvm
    echo "DEVVM_VCPUS=2" > .devvm/config.env
    export DEVVM_DISK_GB=50
    . "$DEVVM"
    stub_create
    virt-install() { echo "virt-install $*" >> "$TMP/calls"; }
    # In a subshell: create's EXIT trap would replace the clean-up of $TMP
    (cmd_create --no-wait < /dev/null > "$TMP/out" 2>&1)
    out=$(cat "$TMP/out")
    assert_contains "$out" "  cores: 2 (the project's definition, $TMP/repo/.devvm/config.env)"
    assert_contains "$out" "  memory: 4096 MB (site settings, $HOME/.config/devvm/site.env)"
    assert_contains "$out" "  disk: 50 GB (the environment)"
    assert_contains "$out" "No terminal to ask"
    assert_contains "$(cat "$TMP/calls")" "--vcpus 2 --memory 4096"
}

test_create_names_a_default_as_such() {
    . "$DEVVM"
    stub_create
    out=$(cmd_create --no-wait < /dev/null 2>&1)
    assert_contains "$out" "  cores: $DEVVM_VCPUS (default)"
}

# create in a pseudo-terminal (script(1)), the ANSWERs typed one per line; output in
# $TMP/out, the exit status in $TMP/rc, virt-install's arguments in $TMP/calls
create_in_terminal() {   # ANSWER...
    command -v script > /dev/null || skip "script (util-linux) is missing"
    cat > "$TMP/drive.sh" <<EOF
set -e
TMP=$(printf %q "$TMP")
. $(printf %q "$DEVVM")
$(declare -f stub_create qemu_img_info)
stub_create
virt-install() { echo "virt-install \$*" >> "\$TMP/calls"; }
cmd_create --no-wait
EOF
    set +e
    printf '%s\n' "$@" | script -qec "bash $(printf %q "$TMP/drive.sh"); echo \"rc=\$?\" > $(printf %q "$TMP/rc")" /dev/null > "$TMP/out" 2>&1
    set -e
    [ -f "$TMP/rc" ] || fail "no exit status from the terminal run: $(cat "$TMP/out")"
}

test_create_at_a_terminal_lets_each_value_be_changed_and_asks() {
    create_in_terminal 4 "" 60 y
    assert_eq "$(cat "$TMP/rc")" "rc=0" "exit status: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "with 4 cores, 16384 MB memory, 60 GB disk? [Y/n]"
    assert_contains "$(cat "$TMP/calls")" "--vcpus 4 --memory 16384"
}

# Enter makes the VM (round 141 of Werkstatt's record, items 395 and 398)
test_create_at_a_terminal_makes_the_vm_on_enter() {
    create_in_terminal "" "" "" ""
    assert_eq "$(cat "$TMP/rc")" "rc=0" "exit status: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/calls")" "virt-install"
}

# The end of the input is no answer: nothing is made
test_create_at_a_terminal_makes_nothing_at_the_end_of_the_input() {
    create_in_terminal "" "" ""
    assert_eq "$(cat "$TMP/rc")" "rc=1" "exit status: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "nothing was made"
    [ ! -e "$TMP/calls" ] || fail "virt-install ran: $(cat "$TMP/calls")"
}

test_create_at_a_terminal_makes_nothing_without_yes() {
    create_in_terminal "" "" "" n
    assert_eq "$(cat "$TMP/rc")" "rc=1" "exit status: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Nothing was made."
    [ ! -e "$TMP/calls" ] || fail "virt-install ran: $(cat "$TMP/calls")"
}

test_create_at_a_terminal_asks_again_for_a_value_it_cannot_take() {
    echo "DEVVM_MAX_VCPUS=4" >> "$HOME/.config/devvm/site.env"
    # cores: above the limit, no number, 0, a number with more after it, the limit plus
    # one, then the limit itself; memory (no limit): ten digits, then a number
    create_in_terminal 16 abc 0 4abc 5 4 1234567890 2048 "" y
    assert_eq "$(cat "$TMP/rc")" "rc=0" "exit status: $(cat "$TMP/out")"
    assert_eq "$(grep -c "this site's limit DEVVM_MAX_VCPUS=4" "$TMP/out")" 2 "refusals above the limit: $(cat "$TMP/out")"
    local a
    for a in abc 0 4abc 1234567890; do
        assert_contains "$(cat "$TMP/out")" "a whole number above 0, not: $a"$'\r'
    done
    assert_contains "$(cat "$TMP/calls")" "--vcpus 4 --memory 2048 "
}

# A limit that is no number stops create before the question, not after the yes
test_create_refuses_a_limit_that_is_no_number_before_it_asks() {
    echo "DEVVM_MAX_RAM_MB=lots" >> "$HOME/.config/devvm/site.env"
    create_in_terminal "" "" "" y
    assert_eq "$(cat "$TMP/rc")" "rc=1" "exit status: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "DEVVM_MAX_RAM_MB must be a number, got: lots"
    assert_not_contains "$(cat "$TMP/out")" "cores ["
    [ ! -e "$TMP/calls" ] || fail "virt-install ran: $(cat "$TMP/calls")"
}

run_tests
