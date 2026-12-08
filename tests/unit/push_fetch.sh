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

run_tests
