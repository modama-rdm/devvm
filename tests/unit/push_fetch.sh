#!/bin/bash
# push and fetch without a shared checkout: what they say when git or the VM refuses.
# libvirt, SSH and git over SSH are replaced by stubs.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

stub_vm() {
    require_unshared() { :; }
    require_ip() { echo 192.0.2.1; }
}

test_rejected_push_names_fetch() {
    . "$DEVVM"
    stub_vm
    vm_ssh() { :; }
    vm_git() {
        echo " ! [rejected]        main -> main (fetch first)" >&2
        return 1
    }
    set +e
    (set -e; cmd_push) > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "expected push to fail"
    assert_contains "$(cat "$TMP/out")" "rejected"
    assert_contains "$(cat "$TMP/out")" "$PROG fetch"
    assert_contains "$(cat "$TMP/out")" "$PROG push --force"
}

# --force overwrites the VM's branch after an amend or rebase on the host, as git push
# --force does; without it git refuses [modama-rdm/devvm#21]
test_push_force_passes_the_force_to_git() {
    . "$DEVVM"
    stub_vm
    vm_ssh() { :; }
    vm_git() { echo "git $*"; }
    assert_eq "$(cmd_push --force)" "git push --force dev@192.0.2.1:repo main:refs/heads/main"
    assert_eq "$(cmd_push main --force)" "git push --force dev@192.0.2.1:repo main:refs/heads/main"
    assert_eq "$(cmd_push main)" "git push dev@192.0.2.1:repo main:refs/heads/main"
}

test_push_refuses_other_options_and_a_second_ref() {
    . "$DEVVM"
    stub_vm
    vm_ssh() { :; }
    vm_git() { echo "git $*"; }
    assert_fails cmd_push --forse
    assert_contains "$(cat "$TMP/out")" "Unknown option --forse"
    assert_fails cmd_push main other
    assert_contains "$(cat "$TMP/out")" "push takes at most one ref, got: main other"
}

test_fetch_without_a_checkout_in_the_vm_says_so() {
    . "$DEVVM"
    stub_vm
    vm_ssh() { return 1; }   # no $DEVVM_VM_REPO/.git there
    vm_git() { echo "fatal: '$2' does not appear to be a git repository" >&2; return 128; }
    set +e
    (set -e; cmd_fetch) > "$TMP/out" 2>&1
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "expected fetch to fail"
    assert_contains "$(cat "$TMP/out")" "No checkout"
    assert_contains "$(cat "$TMP/out")" "$PROG push"
    assert_not_contains "$(cat "$TMP/out")" "does not appear to be a git repository"
}

test_fetch_with_a_checkout_in_the_vm_fetches() {
    . "$DEVVM"
    stub_vm
    vm_ssh() { :; }
    vm_git() { echo "git $*"; }
    assert_contains "$(cmd_fetch)" "git fetch dev@192.0.2.1:repo +refs/heads/*:refs/remotes/$DEVVM_VM_NAME/*"
}

# libvirt 10.0 (Ubuntu 24.04) fails to read metadata a VM does not have, where 11.3 prints
# an empty line: a VM without a shared checkout is unshared, and status, push and fetch go
# on (hallway test of 2026-12-12, bug 2: they stopped with exit 1 and said nothing)
test_a_vm_without_devvm_metadata_is_unshared() {
    . "$DEVVM"
    virsh() {
        [ "$1" = metadata ] || return 0
        echo "error: metadata not found: Requested metadata element is not present" >&2
        return 1
    }
    assert_eq "$(vm_workspace)" ""
    assert_eq "$(vm_workspace_host)" ""
    require_unshared push
}

test_metadata_libvirt_cannot_read_is_said() {
    . "$DEVVM"
    virsh() { echo "error: failed to connect to the hypervisor" >&2; return 1; }
    assert_fails require_unshared push
    assert_contains "$(cat "$TMP/out")" "failed to connect to the hypervisor"
}

run_tests
