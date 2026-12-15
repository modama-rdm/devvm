#!/bin/bash
# Shared folders and volumes: plan_mounts, check_path, expand_vars
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

test_workspace_and_mounts() {
    mkdir data
    . "$DEVVM"
    DEVVM_MOUNTS='
        source=data,target=/data,readonly
        source=build,target=build,type=volume
    '
    plan_mounts
    assert_eq "${FS_TAG[*]}" "devvm-ws devvm-m1"
    assert_eq "${FS_SRC[0]}" "$PWD"
    assert_eq "${FS_TGT[0]}" /workspaces/repo
    assert_eq "${FS_SRC[1]}" "$(realpath data)"
    assert_eq "${FS_TGT[1]}" /data
    assert_eq "${FS_RO[0]}/${FS_RO[1]}" "/1" "read-only flags"
    assert_eq "${VOL_NAME[*]}" build
    assert_eq "${VOL_TGT[*]}" /workspaces/repo/build
}

test_no_share() {
    . "$DEVVM"
    DEVVM_SHARE_WORKSPACE=0
    plan_mounts
    assert_eq "${#FS_TAG[@]}" 0
    assert_eq "$GUEST_WS" /home/dev/repo
}

# A linked worktree is shared at its host path, next to the main repository's git
# directory, which its .git file names by absolute path [uellue-bot/devvm#42]
test_linked_worktree_shares_git_dir() {
    git_q worktree add -q -b other ../wt
    cd ../wt
    . "$DEVVM"
    plan_mounts
    assert_eq "${FS_TAG[*]}" "devvm-ws devvm-git"
    assert_eq "${FS_SRC[0]}" "$TMP/wt"
    assert_eq "${FS_TGT[0]}" "$TMP/wt"
    assert_eq "$GUEST_WS" "$TMP/wt"
    assert_eq "${FS_SRC[1]}" "$TMP/repo/.git"
    assert_eq "${FS_TGT[1]}" "$TMP/repo/.git"
}

# Issues #8 and uellue-bot/devvm#42. The VM's view of a linked worktree with a submodule,
# without a VM: the checkout and the git directory at their host paths, and the link
# from DEVVM_WORKSPACE_ROOT/<folder> that guest_git_links makes, as setup.sh would. git
# run there leaves the submodule's core.worktree as the host has it: before #42, the
# checkout was at /workspaces/<folder>, and git submodule update in the VM wrote a path
# that broke git on the host.
test_linked_worktree_with_submodules_in_vm() {
    git_q init -q -b main ../sub
    git_q -C ../sub commit -q --allow-empty -m sub
    git_q -c protocol.file.allow=always submodule add -q ../sub deploy/sub
    git_q commit -q -m submodule
    git_q worktree add -q -b other ../wt
    cd ../wt
    git_q -c protocol.file.allow=always submodule update -q --init
    local config=$TMP/repo/.git/worktrees/wt/modules/deploy/sub/config before
    before=$(git config -f "$config" core.worktree)
    . "$DEVVM"
    DEVVM_WORKSPACE_ROOT=$TMP/workspaces
    plan_mounts
    assert_eq "$GUEST_WS" "$TMP/wt"
    mkpoint() { mkdir -p "$1"; }
    eval "$(guest_git_links)"
    assert_eq "$(readlink "$TMP/workspaces/wt")" "$TMP/wt" "the link at the documented place"
    # As a user who changes to /workspaces/wt in the VM
    cd "$TMP/workspaces/wt"
    git status --short > "$TMP/out" 2>&1 || fail "git status: $(cat "$TMP/out")"
    assert_eq "$(cat "$TMP/out")" ""
    git -c protocol.file.allow=always submodule update -q --init > "$TMP/out" 2>&1 ||
        fail "git submodule update: $(cat "$TMP/out")"
    git -c protocol.file.allow=always checkout -q --recurse-submodules other
    assert_eq "$(git config -f "$config" core.worktree)" "$before" "the submodule's core.worktree"
    assert_contains "$(git submodule status)" " deploy/sub "
    echo change > deploy/sub/file
    # On the host
    assert_contains "$(git -C "$TMP/wt" status --short)" "? deploy/sub"
    git -C "$TMP/wt/deploy/sub" status > "$TMP/out" 2>&1 || fail "git status in the submodule on the host: $(cat "$TMP/out")"
    # A second run of setup.sh leaves the link alone
    eval "$(guest_git_links)"
    assert_eq "$(readlink "$TMP/workspaces/wt")" "$TMP/wt"
}

# A main checkout stays at DEVVM_WORKSPACE_ROOT/<folder>, with a link from its host path
test_main_checkout_links_its_host_path() {
    . "$DEVVM"
    plan_mounts
    assert_eq "$GUEST_WS" /workspaces/repo
    assert_contains "$(guest_git_links)" "ln -s /workspaces/repo $TMP/repo"
}

test_missing_mount_source_says_where_it_is_set() {
    mkdir .devvm
    echo "DEVVM_MOUNTS='source=../pyxdg,target=/workspaces/pyxdg'" > .devvm/config.env
    . "$DEVVM"
    assert_fails plan_mounts
    assert_contains "$(cat "$TMP/out")" "No folder $TMP/pyxdg for the mount source=../pyxdg,"
    assert_contains "$(cat "$TMP/out")" "set in $PWD/.devvm/config.env."
    assert_contains "$(cat "$TMP/out")" "Create the folder, or fix or remove the mount there."
    # From the environment, which overrides the project's setting
    export DEVVM_MOUNTS=source=/no/such/dir,target=/x
    . "$DEVVM"
    assert_fails plan_mounts
    assert_contains "$(cat "$TMP/out")" "No folder /no/such/dir for the mount"
    assert_contains "$(cat "$TMP/out")" "set in the environment."
}

# A VM whose definition shares the checkout and $TMP/data, served by libvirt (a virtiofsd
# before 1.13; the shares devvm serves: shares.sh); virsh logs what it is asked
stub_vm_with_shares() {
    own_virtiofsd() { return 1; }
    require_vm() { :; }
    vm_ssh() { :; }
    vm_ip() { echo 192.0.2.1; }
    virsh() {
        echo "$*" >> "$TMP/calls"
        case $1 in
            dumpxml) cat <<EOF ;;
<domain type='kvm'>
  <devices>
    <disk type='file' device='disk'>
      <source file='$TMP/pool/repo-main.qcow2'/>
    </disk>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <source dir='$TMP/repo'/>
      <target dir='devvm-ws'/>
    </filesystem>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <source dir='$TMP/data'/>
      <target dir='devvm-m1'/>
      <readonly/>
    </filesystem>
  </devices>
</domain>
EOF
            domstate) echo "shut off" ;;
            snapshot-list) echo clean ;;
        esac
    }
    : > "$TMP/calls"
}

test_start_and_reset_refuse_when_a_shared_folder_is_gone() {
    . "$DEVVM"
    stub_vm_with_shares
    assert_eq "$(vm_shares)" "devvm-ws $TMP/repo
devvm-m1 $TMP/data"
    assert_eq "$(missing_shares)" "devvm-m1 $TMP/data"
    for c in cmd_start cmd_reset; do
        assert_fails "$c"
        assert_contains "$(cat "$TMP/out")" "the folder $TMP/data of its DEVVM_MOUNTS no longer exists"
        assert_contains "$(cat "$TMP/out")" "re-create the VM without it"
    done
    assert_not_contains "$(cat "$TMP/calls")" "start repo-main"
    assert_not_contains "$(cat "$TMP/calls")" "snapshot-revert"
    # The checkout itself, e.g. a removed worktree
    mkdir "$TMP/data"
    mv "$TMP/repo" "$TMP/moved"
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "its shared checkout $TMP/repo no longer exists"
    # All there: libvirt is asked
    mv "$TMP/moved" "$TMP/repo"
    assert_eq "$(missing_shares)" ""
    cmd_reset -y > /dev/null   # the VM is shut off in this stub: reset could not look, and would ask
    assert_contains "$(cat "$TMP/calls")" "snapshot-revert"
}

# N10: start warns about the writable shared folders of a VM, not the read-only ones
test_start_warns_about_writable_shared_folders() {
    mkdir "$TMP/data"
    . "$DEVVM"
    stub_vm_with_shares
    await_ssh() { :; }
    ensure_network() { :; }
    assert_eq "$(writable_vm_shares)" "$TMP/repo"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "Warning: root in the VM can leave a program in $TMP/repo that runs as root on this host"
    assert_not_contains "$out" "$TMP/data that runs"
    assert_contains "$(cat "$TMP/calls")" "start repo-main"
    # Review NIT 8: reset says it too, as libvirt restarts virtiofsd for the revert
    out=$(cmd_reset -y 2>&1) || fail "reset failed: $out"
    assert_contains "$out" "Warning: root in the VM can leave a program in $TMP/repo that runs as root on this host"
    # Once per run: create, which may restart the VM, warns once
    out=$(warn_writable_shares "$TMP/repo" 2>&1; cmd_start 2>&1)
    assert_eq "$(grep -c 'Warning: root in the VM' <<< "$out")" 1 "warnings in one run"
}

# Review NIT 7: a session libvirt runs virtiofsd as the user: no warning
test_a_session_libvirt_does_not_warn() {
    mkdir "$TMP/data"
    . "$DEVVM"
    stub_vm_with_shares
    await_ssh() { :; }
    ensure_network() { :; }
    DEVVM_LIBVIRT_URI=qemu:///session
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_not_contains "$out" "Warning: root in the VM"
}

test_variables_in_mounts() {
    . "$DEVVM"
    GUEST_WS=/workspaces/repo
    export FOO=/foo
    # shellcheck disable=SC2016
    assert_eq "$(expand_vars '${localEnv:FOO}/${localWorkspaceFolderBasename}:${containerWorkspaceFolder}')" \
        /foo/repo:/workspaces/repo
    # shellcheck disable=SC2016
    assert_eq "$(expand_vars '${localEnv:HOME}')" "$HOME"
}

test_invalid_mounts() {
    mkdir data
    . "$DEVVM"
    local spec
    for spec in source=missing,target=/x source=data,target=/x,bogus source=data \
        source=v,target=/x,type=volume,readonly 'source=bad/name,target=/x,type=volume' \
        source=data,target=/x,type=tmpfs source=data,target=/a,b; do
        DEVVM_MOUNTS=$spec
        assert_fails plan_mounts
    done
    DEVVM_SHARE_WORKSPACE=0 DEVVM_MOUNTS=source=data,target=rel
    assert_fails plan_mounts
    assert_contains "$(cat "$TMP/out")" "Relative target needs DEVVM_SHARE_WORKSPACE=1"
}

test_check_path() {
    . "$DEVVM"
    check_path /ok/path-1_2.x
    local p
    for p in relative '/with space' /a,b "/quo'te" '/a&b' '/a<b'; do
        assert_fails check_path "$p"
    done
}

run_tests
