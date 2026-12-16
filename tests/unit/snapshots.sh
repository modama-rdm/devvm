#!/bin/bash
# Snapshot listing in status and snapshot -l. libvirt is replaced by a stub.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# virsh snapshot-list prints SNAPSHOTS as its table; the State column is the state of
# the VM when the snapshot was taken, "running" for devvm's live snapshots
stub_virsh() {
    SNAPSHOTS=$1
    require_vm() { :; }
    virsh() {
        case $1 in
            snapshot-list)
                echo " Name    Creation Time               State"
                echo "----------------------------------------------"
                [ -z "$SNAPSHOTS" ] || echo "$SNAPSHOTS"
                echo ;;
        esac
    }
}

test_list_without_the_misleading_state_column() {
    . "$DEVVM"
    stub_virsh " clean   2026-11-03 16:39:10 +0100   running
 dev     2026-11-03 16:40:25 +0100   running"
    out=$(cmd_snapshot -l)
    assert_not_contains "$out" running
    assert_not_contains "$out" State
    assert_contains "$out" "clean     2026-11-03 16:39:10 +0100"
    assert_contains "$out" "dev       2026-11-03 16:40:25 +0100"
}

test_list_a_name_with_spaces() {
    . "$DEVVM"
    stub_virsh " before upgrade   2026-11-03 16:39:10 +0100   running"
    assert_contains "$(cmd_snapshot -l)" "before upgrade  2026-11-03 16:39:10 +0100"
}

test_list_without_snapshots() {
    . "$DEVVM"
    stub_virsh ""
    assert_eq "$(cmd_snapshot -l)" "No snapshots"
}

# A VM whose live snapshot libvirt refuses: QEMU and virtiofsd of Ubuntu 24.04 cannot
# snapshot a running VM with a shared folder (hallway test of 2026-12-12, bug 1). $TMP/state
# is the VM's state; virsh logs its calls to $TMP/calls and refuses a live snapshot with
# ERROR; stop and start log themselves and change the state.
stub_live_refused() {
    ERROR=$1
    echo running > "$TMP/state"
    : > "$TMP/calls"
    require_vm() { :; }
    snapshot_exists() { return 1; }
    eject_cdroms() { :; }
    vm_state() { cat "$TMP/state"; }
    cmd_stop() { echo stop >> "$TMP/calls"; echo "shut off" > "$TMP/state"; }
    cmd_start() { echo start >> "$TMP/calls"; echo running > "$TMP/state"; }
    virsh() {
        echo "$1 $(cat "$TMP/state")" >> "$TMP/calls"
        if [ "$1" = snapshot-create-as ] && [ "$(cat "$TMP/state")" = running ]; then
            echo "$ERROR" >&2
            return 1
        fi
    }
}

LOG_SHMFD_ERROR="error: Operation not supported: vhost-user backend lacks VHOST_USER_PROTOCOL_F_LOG_SHMFD feature."

# The principal, 2026-12-13 (item 100): "I don't like the workaround, that is unexpected. I'd
# refuse a snapshot and tell the user to shut it down themselves, citing the command for that."
test_a_refused_live_snapshot_is_refused_with_the_commands() {
    . "$DEVVM"
    stub_live_refused "$LOG_SHMFD_ERROR"
    prog_for_vm() { echo "devvm -n $DEVVM_VM_NAME"; }
    local out rc=0
    out=$( (cmd_snapshot clean) 2>&1) || rc=$?
    assert_eq "$rc" 3 "the status that create tells apart"
    assert_eq "$(paste -sd ' ' "$TMP/calls")" "snapshot-create-as running" "nothing stopped or started"
    assert_contains "$out" "cannot take a snapshot of $DEVVM_VM_NAME while it runs with a shared folder"
    assert_contains "$out" "    devvm -n $DEVVM_VM_NAME stop"
    assert_contains "$out" "    devvm -n $DEVVM_VM_NAME snapshot clean"
    assert_contains "$out" "    devvm -n $DEVVM_VM_NAME start"
    assert_not_contains "$out" "Snapshot clean of"
    assert_not_contains "$out" "LOG_SHMFD"
}

# create makes the VM and says how to take "clean", rather than stopping the VM itself
test_create_without_a_live_snapshot_says_how_to_take_clean() {
    . "$DEVVM"
    stub_live_refused "$LOG_SHMFD_ERROR"
    prog_for_vm() { echo "devvm -n $DEVVM_VM_NAME"; }
    local out
    out=$(create_snapshot_clean 2>&1) || fail "create_snapshot_clean failed"
    assert_contains "$out" "$DEVVM_VM_NAME is ready, but without the snapshot \"clean\""
    assert_contains "$out" "    devvm -n $DEVVM_VM_NAME snapshot clean"
    assert_eq "$(paste -sd ' ' "$TMP/calls")" "snapshot-create-as running" "nothing stopped or started"
    create_snapshot_clean > /dev/null 2>&1
    assert_eq "$(clean_said)" "without the snapshot \"clean\" (see above)" "create's last lines"
}

test_create_stops_on_another_refusal_of_clean() {
    . "$DEVVM"
    stub_live_refused "error: internal error: something else"
    assert_fails create_snapshot_clean
    assert_contains "$(cat "$TMP/out")" "something else"
}

test_another_refusal_of_a_snapshot_is_said_and_stops() {
    . "$DEVVM"
    stub_live_refused "error: internal error: something else"
    assert_fails cmd_snapshot clean
    assert_contains "$(cat "$TMP/out")" "something else"
    assert_eq "$(paste -sd ' ' "$TMP/calls")" "snapshot-create-as running"
}

# reset to a snapshot taken while the VM was off boots the VM: it waits for SSH as start
# does, and sets no clock, which the boot took from the host (hallway test, bug 3)
stub_reset() {   # STATE of the snapshot (running or shutoff)
    : > "$TMP/calls"
    SNAP_STATE=$1
    require_vm() { :; }
    snapshot_exists() { :; }
    check_shares() { :; }
    warn_shares() { :; }   # tested in mounts.sh
    libvirt_shares() { :; }   # a VM without shares; with them: shares.sh
    unpushed_report() { :; }
    has_managed_save() { return 1; }
    ensure_network() { :; }   # tested in save.sh
    virsh() {
        case $1 in
            snapshot-info) printf 'Name:           clean\nDomain:         vm\nCurrent:        yes\nState:          %s\nLocation:       internal\n' "$SNAP_STATE" ;;
            *) echo "$1" >> "$TMP/calls" ;;
        esac
    }
    await_ssh() { echo "await_ssh $1" >> "$TMP/calls"; }
    sync_clock() { echo sync_clock >> "$TMP/calls"; }
}

test_reset_to_a_snapshot_of_a_vm_that_was_off_waits_for_ssh() {
    . "$DEVVM"
    stub_reset shutoff
    out=$(cmd_reset -y 2>&1)
    assert_eq "$(paste -sd ' ' "$TMP/calls")" "snapshot-revert await_ssh started"
    assert_contains "$out" "Reverted $DEVVM_VM_NAME to snapshot clean"
}

test_reset_to_a_live_snapshot_sets_the_clock() {
    . "$DEVVM"
    stub_reset running
    cmd_reset -y > /dev/null
    assert_eq "$(paste -sd ' ' "$TMP/calls")" "snapshot-revert sync_clock"
}

run_tests
