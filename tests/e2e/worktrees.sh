#!/bin/bash
# A real VM shared with a linked worktree whose project has a submodule
# [uellue-bot/devvm#42]: the worktree is at its host path in the VM, /workspaces/<folder>
# leads there, and git submodule update and commits in the VM leave the submodule
# working on the host, also after the VM was stopped and started.
#
# Needs KVM, libvirt (member of the libvirt group), virt-install and virtiofsd, as
# tests/e2e/lifecycle.sh, whose settings (DEVVM_E2E_POOL_DIR, DEVVM_E2E_IMAGE) it reads.
# shellcheck disable=SC1090,SC2031  # SC2031: the runner sets HOME, TMP in a subshell
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"
TESTS_VERBOSE=1

step() { echo "--- $*"; }

# A missing prerequisite skips the test, unless DEVVM_E2E_REQUIRED is set: then it fails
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

test_linked_worktree_with_a_submodule() {
    local pool name config before vmgit
    pool=$(e2e_prerequisites)
    name=devvm-e2e-wt-$RANDOM
    sed -i "s|^DEVVM_POOL_DIR=.*|DEVVM_POOL_DIR=$pool|" "$HOME/.config/devvm/site.env"
    git_q init -q -b main "$TMP/sub"
    git_q -C "$TMP/sub" commit -q --allow-empty -m sub
    git_q -c protocol.file.allow=always submodule add -q "$TMP/sub" sub
    mkdir .devvm
    printf '%s\n' "DEVVM_IMAGE=${E2E_IMAGE:-debian:13}" DEVVM_PACKAGES=git DEVVM_VCPUS=2 \
        DEVVM_RAM_MB=2048 DEVVM_DISK_GB=10 > .devvm/config.env
    git_q add -A
    git_q commit -q -m "submodule and definition"
    git_q worktree add -q -b task ../wt
    cd ../wt
    git_q -c protocol.file.allow=always submodule update -q --init
    config=$TMP/repo/.git/worktrees/wt/modules/sub/config
    before=$(git config -f "$config" core.worktree)
    vmgit="git -c user.name=T -c user.email=t@example.invalid -c protocol.file.allow=always"

    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" -n '$name' destroy -y > /dev/null 2>&1 || true
        rm -f '$pool/$name'.hostkey* '$pool/$name'.known_hosts
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "create $name in the linked worktree"
    "$DEVVM" -n "$name" create 2>&1 | tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "devvm create failed"
    assert_contains "$(cat "$TMP/create.log")" "shares $TMP/wt at $TMP/wt, writable"

    step "the worktree at its host path, and /workspaces/wt leads there"
    assert_eq "$("$DEVVM" -n "$name" ssh pwd)" "$TMP/wt" "ssh CMD runs in the workspace"
    assert_eq "$("$DEVVM" -n "$name" ssh readlink /workspaces/wt)" "$TMP/wt" "the link"

    step "git submodule update and commits in the VM; git on the host still works"
    "$DEVVM" -n "$name" ssh "cd /workspaces/wt && $vmgit submodule update --init &&
        $vmgit checkout -q --recurse-submodules task &&
        $vmgit -C sub commit -q --allow-empty -m from-vm && $vmgit commit -q -am pointer" ||
        fail "git in the VM failed"
    assert_eq "$(git config -f "$config" core.worktree)" "$before" "the submodule's core.worktree"
    git status --short > "$TMP/out" 2>&1 || fail "git status on the host: $(cat "$TMP/out")"
    assert_eq "$(cat "$TMP/out")" ""
    assert_eq "$(git -C sub log -1 --format=%s)" from-vm "the submodule's commit on the host"
    assert_eq "$(git log -1 --format=%s)" pointer "the pointer commit on the host"
    git submodule status > "$TMP/out" 2>&1 || fail "git submodule status: $(cat "$TMP/out")"
    assert_not_contains "$(cat "$TMP/out")" "+"

    step "after stop and start, the shares are back at the host path"
    "$DEVVM" -n "$name" stop
    "$DEVVM" -n "$name" start
    assert_eq "$("$DEVVM" -n "$name" ssh "git -C sub log -1 --format=%s")" from-vm "the submodule in the VM"

    step "destroy"
    assert_contains "$("$DEVVM" -n "$name" destroy -y)" "Destroyed $name"
}

run_tests
