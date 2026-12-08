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
    mkdir -p "$BASE_DIR"
    : > "$BASE_DIR/$IMAGE_FILE"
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
    qemu-img() { : > "$DISK"; }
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

# A base image that does not match SHA512SUMS stops create by its own check, also
# without errexit: it is not installed, and no disk is made from it
test_a_base_image_with_a_wrong_checksum_is_not_installed() {
    . "$DEVVM"
    stub_create
    rm "$BASE_DIR/$IMAGE_FILE"
    curl() {
        local o=''
        while [ $# -gt 0 ]; do [ "$1" != -o ] || o=$2; shift; done
        case $o in
            */SHA512SUMS) printf '%0128d  %s\n' 0 "$IMAGE_FILE" > "$o" ;;
            *) echo not-the-image > "$o" ;;
        esac
    }
    assert_fails cmd_create --no-wait
    [ ! -e "$BASE_DIR/$IMAGE_FILE" ] || fail "the image was installed"
    [ ! -e "$DISK" ] || fail "a disk was made"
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
    qemu-img() { echo "STUB: disk made"; : > "$DISK"; }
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

run_tests
