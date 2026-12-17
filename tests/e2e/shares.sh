#!/bin/bash
# Shared folders of a libvirt VM served by devvm as the user (N10; uellue-bot/devvm#40),
# with a real VM: one made by the devvm before (OLD_DEVVM, libvirt's virtiofsd as root) is
# switched at its next start; then root in the VM leaves no file of root's, no setuid-root
# program and no device node, and cannot change a root-owned file; git works; status,
# stop and start, managed save, a reset to the snapshot from before the switch; a restore
# after the host deleted a file the guest had looked at (uellue-bot/devvm#51); a VM that
# libvirt starts without devvm does not come up; destroy leaves nothing.
#
# Needs what tests/e2e/lifecycle.sh needs, plus a virtiofsd with --translate-uid (1.13 and
# later), setfacl, and the history back to OLD_DEVVM (not a shallow clone). sudo, where
# it asks no password, puts a root-owned file into the shared folder and tries the socket
# as other users; without it those checks are left out and said so.
# shellcheck disable=SC1090,SC2031  # SC2031: the runner sets HOME, TMP in a subshell
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"
TESTS_VERBOSE=1
# The last devvm whose VMs libvirt's virtiofsd served as root (upstream main)
OLD_DEVVM=4d217cf

step() { echo "--- $*"; }
unmet() {
    if [ -n "$E2E_REQUIRED" ]; then fail "$*"; else skip "$*"; fi
}
e2e_prerequisites() {
    local pool=$E2E_POOL_DIR v
    command -v virt-install > /dev/null || unmet "no virt-install"
    v=/usr/libexec/virtiofsd
    [ -x "$v" ] || v=/usr/lib/qemu/virtiofsd
    [ -x "$v" ] || unmet "no virtiofsd"
    "$v" --help 2>&1 | grep -q -- --translate-uid || unmet "virtiofsd $("$v" --version) has no --translate-uid"
    command -v setfacl > /dev/null || unmet "no setfacl (package acl)"
    id -nG | tr ' ' '\n' | grep -qx libvirt || unmet "not in the libvirt group"
    git -C "$ROOT" cat-file -e "$OLD_DEVVM^{commit}" 2> /dev/null || unmet "no commit $OLD_DEVVM here (a shallow clone)"
    if [ -z "$pool" ] && [ -f "$REAL_HOME/.config/devvm/site.env" ]; then
        pool=$(. "$REAL_HOME/.config/devvm/site.env" && echo "${DEVVM_POOL_DIR:-}")
    fi
    [ -n "$pool" ] || unmet "no pool: set DEVVM_E2E_POOL_DIR or run devvm setup"
    echo "$pool"
}

# The virtiofsd processes of this VM's shares, "USER ARGS" per line
vfs_of() {   # NAME
    ps -eo user:20,args | awk -v n="$1" '$2 ~ /virtiofsd$/ && (index($0, "/" n ".sockets/") || index($0, "/" n "/")) { print $1, $0 }' | cut -d' ' -f1 | sort | uniq -c
}

test_shares_served_as_the_user() {
    local pool name out rc sockdir uid sudo_ok=''
    pool=$(e2e_prerequisites)
    name=shr-e2e-$RANDOM-main
    uid=$(id -u)
    sockdir=$pool/$name.sockets
    sed -i "s|^DEVVM_POOL_DIR=.*|DEVVM_POOL_DIR=$pool|" "$HOME/.config/devvm/site.env"
    mkdir .devvm "$TMP/data" "$TMP/old"
    cat > .devvm/config.env <<EOF
DEVVM_VM_PREFIX=${name%main}
DEVVM_IMAGE=${E2E_IMAGE:-debian:13}
DEVVM_PACKAGES=git
DEVVM_VCPUS=2
DEVVM_RAM_MB=2048
DEVVM_DISK_GB=10
DEVVM_MOUNTS='source=../data,target=/data source=../ro,target=/ro,readonly'
EOF
    mkdir "$TMP/ro"
    echo ro > "$TMP/ro/file"
    echo hello > hello.txt
    git_q add hello.txt
    git_q commit -q -m hello
    git -C "$ROOT" archive "$OLD_DEVVM" | tar -x -C "$TMP/old"
    ! sudo -n true 2> /dev/null || sudo_ok=1
    # QEMU's user (Debian, Ubuntu: libvirt-qemu; Rocky: qemu), and the pool as it was
    local qu=libvirt-qemu pool_before
    getent passwd libvirt-qemu > /dev/null || qu=qemu
    pool_before=$(getfacl -p "$pool" 2> /dev/null; stat -c %a "$pool")

    key_to_agent
    # shellcheck disable=SC2064  # expanded now
    trap "
        \"$DEVVM\" destroy -y > /dev/null 2>&1 || true
        [ -z '$sudo_ok' ] || sudo rm -f -- '$TMP/repo/roottrue'
        rm -f '$pool/$name'.hostkey* '$pool/$name'.known_hosts '$pool/$name'.create.lock
        ssh-agent -k > /dev/null
        rm -rf '$TMP'" EXIT

    step "a VM made by the devvm before ($OLD_DEVVM): libvirt's virtiofsd, as root"
    "$TMP/old/devvm" create 2>&1 | tee "$TMP/create.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "create with the devvm before failed"
    assert_contains "$(cat "$TMP/create.log")" "Warning: root in the VM can leave a program in $TMP/repo, $TMP/data"
    virsh -c qemu:///system dumpxml --inactive "$name" | grep -q "<source dir='$TMP/repo'/>" || fail "no <source dir> in the old VM"

    step "start while it is off switches it, with one line and no warning"
    "$DEVVM" stop
    "$DEVVM" start 2>&1 | tee "$TMP/start.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail "start failed"
    assert_contains "$(cat "$TMP/start.log")" "$name: devvm serves its shared folders as you from now on, no longer libvirt as root."
    assert_not_contains "$(cat "$TMP/start.log")" "Warning"
    out=$(virsh -c qemu:///system dumpxml --inactive "$name")
    assert_contains "$out" "<source socket='$sockdir/devvm-ws.sock'/>"
    assert_contains "$out" "<source socket='$sockdir/devvm-m1.sock'/>"
    assert_not_contains "$out" "<source dir="
    out=$(virsh -c qemu:///system snapshot-dumpxml "$name" --snapshotname clean)
    assert_contains "$out" "<source socket='$sockdir/devvm-ws.sock'/>"
    # The read-only share too: libvirt redefines its snapshot only with <readonly/> kept
    assert_contains "$out" "<source socket='$sockdir/devvm-m2.sock'/>"
    assert_not_contains "$(cat "$TMP/start.log")" "brings back libvirt's virtiofsd"
    out=$(vfs_of "$name")
    echo "virtiofsd: $out"
    assert_not_contains "$out" " root"
    assert_contains "$out" " $(id -un)"
    out=$(getfacl -p "$sockdir/devvm-ws.sock" 2> /dev/null)
    assert_contains "$out" "user::rwx"
    assert_contains "$out" "user:$qu:rw-"
    assert_contains "$out" "other::---"
    out=$(getfacl -p "$sockdir" 2> /dev/null)
    assert_contains "$out" "user:$qu:--x"
    assert_contains "$out" "other::---"
    # Who reaches the socket: QEMU's user can open it but not list the folder; another
    # user cannot reach it; the pool itself is as it was
    if [ -n "$sudo_ok" ]; then
        sudo -n -u "$qu" test -S "$sockdir/devvm-ws.sock" || fail "$qu cannot reach the socket"
        if sudo -n -u "$qu" ls "$sockdir" > /dev/null 2>&1; then fail "$qu can list $sockdir"; fi
        if sudo -n -u nobody test -e "$sockdir/devvm-ws.sock"; then fail "user nobody reaches the socket"; fi
    fi
    assert_eq "$(getfacl -p "$pool" 2> /dev/null; stat -c %a "$pool")" "$pool_before" "the pool's ACL and mode"
    [ ! -e "/run/user/$uid/devvm" ] || fail "something of devvm in /run/user/$uid"
    out=$("$DEVVM" status)
    assert_contains "$out" "Share:      $TMP/repo (writable), served as you, running (pid "
    assert_contains "$out" "Share:      $TMP/data (writable), served as you, running (pid "
    assert_contains "$out" "Share:      $TMP/ro (read-only), served as you, running (pid "
    rc=0
    "$DEVVM" ssh 'sudo touch /ro/x' > /dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 0 ] || [ -e "$TMP/ro/x" ]; then fail "root in the VM wrote to the read-only share"; fi

    step "a stopped virtiofsd child, the process that serves: status names it"
    local leader child
    leader=$(cat "$sockdir/devvm-m1.sock.pid")
    child=$(pgrep -P "$leader" | head -n 1)
    [ -n "$child" ] || fail "no child of virtiofsd $leader"
    kill -STOP "$child"
    out=$(timeout 30 "$DEVVM" status) || { kill -CONT "$child"; fail "status hung or failed: $out"; }
    kill -CONT "$child"
    assert_contains "$out" "Share:      $TMP/data (writable), served as you, but its virtiofsd (pid $child) is stopped"
    "$DEVVM" ssh ls /data > /dev/null || fail "the share after kill -CONT"

    step "root in the VM: no root's file, no setuid-root program, no device node, no change of root's file (N10)"
    if [ -n "$sudo_ok" ]; then
        sudo install -o root -g root -m 0755 /bin/true "$TMP/repo/roottrue"
    else
        echo "(no sudo without a password here: the root-owned file in the shared folder is left out)"
    fi
    "$DEVVM" ssh 'cd /workspaces/repo && sudo sh -c "
        cp /bin/sh suid; chown root:root suid; chmod 4755 suid
        mknod blk b 8 0; mknod chr c 1 3
        chmod 4755 roottrue; echo x >> roottrue
        touch rootfile; chown root:root rootfile"; ls -ln' > "$TMP/root.log" 2>&1 || true
    cat "$TMP/root.log"
    no_setuid_root "$TMP/repo/suid"
    no_setuid_root "$TMP/repo/rootfile"
    assert_eq "$(stat -c %u "$TMP/repo/suid")" "$uid" "owner of root's copy on the host"
    if [ -e "$TMP/repo/blk" ] || [ -e "$TMP/repo/chr" ]; then
        fail "a device node in the shared folder: $(ls -l "$TMP/repo")"
    fi
    assert_contains "$(cat "$TMP/root.log")" "mknod: blk: Operation not permitted"
    if [ -n "$sudo_ok" ]; then
        assert_eq "$(stat -c '%u %g %a' "$TMP/repo/roottrue")" "0 0 755" "root's file after root in the VM"
        cmp -s /bin/true "$TMP/repo/roottrue" || fail "root in the VM changed root's file"
        sudo rm -f -- "$TMP/repo/roottrue"
    fi
    rm -f suid rootfile

    step "git in the shared checkout"
    "$DEVVM" ssh 'echo from-vm > vm.txt && git add vm.txt && git -c user.name=T -c user.email=t@example.invalid commit -q -m from-vm && git status --porcelain' > "$TMP/git.log" 2>&1 ||
        fail "git in the VM: $(cat "$TMP/git.log")"
    assert_eq "$(git log -1 --format=%s)" from-vm "the commit made in the VM, on the host"
    assert_eq "$(find . ! -user "$uid" | head -n 5)" "" "files of another owner in the checkout"

    step "stop ends the virtiofsd; libvirt alone does not start the VM (fails closed)"
    "$DEVVM" stop
    assert_eq "$(vfs_of "$name")" "" "virtiofsd after stop"
    [ ! -e "$sockdir" ] || fail "$sockdir is left after stop"
    assert_contains "$("$DEVVM" status)" "Share:      $TMP/repo (writable), served as you while the VM runs"
    rc=0
    virsh -c qemu:///system start "$name" > "$TMP/virsh-start.log" 2>&1 || rc=$?
    cat "$TMP/virsh-start.log"
    [ "$rc" -ne 0 ] || fail "virsh start without devvm's virtiofsd started the VM"
    assert_eq "$(virsh -c qemu:///system domstate "$name")" "shut off" "state after virsh start"
    # A second start of the switched VM defines nothing again, so says no such line (seventh
    # double review: virsh's blank line at the end of a dump made every start redefine)
    "$DEVVM" start > "$TMP/start2.log" 2>&1 || fail "start failed: $(cat "$TMP/start2.log")"
    assert_not_contains "$(cat "$TMP/start2.log")" "from now on"
    assert_not_contains "$(cat "$TMP/start2.log")" "read-only for libvirt"
    assert_not_contains "$(cat "$TMP/start2.log")" "defined its snapshots again"
    assert_eq "$("$DEVVM" ssh cat vm.txt)" from-vm "the share after start"

    step "managed save and restore"
    "$DEVVM" ssh "echo in-ram > /dev/shm/mark"
    "$DEVVM" save
    assert_eq "$(vfs_of "$name")" "" "virtiofsd after save"
    assert_contains "$("$DEVVM" start)" "Restored $name from its saved state"
    assert_eq "$("$DEVVM" ssh cat /dev/shm/mark)" in-ram "memory after the restore"
    assert_eq "$("$DEVVM" ssh cat vm.txt)" from-vm "the share after the restore"

    step "uellue-bot/devvm#51: the host deleted a file the guest had looked at; save and start restore"
    echo gone > "$TMP/data/gone"
    echo kept > "$TMP/data/kept"
    "$DEVVM" ssh 'cat /data/gone /data/kept' > /dev/null
    rm "$TMP/data/gone"
    "$DEVVM" save
    "$DEVVM" start > "$TMP/51-start.log" 2>&1 || fail "the restore failed: $(cat "$TMP/51-start.log")"
    assert_contains "$(cat "$TMP/51-start.log")" "Restored $name from its saved state"
    assert_eq "$("$DEVVM" ssh cat /data/kept)" kept "another file of the share after the restore"
    rc=0
    "$DEVVM" ssh cat /data/gone > "$TMP/51-gone.log" 2>&1 || rc=$?
    echo "the guest, on the deleted file: rc=$rc $(cat "$TMP/51-gone.log")"
    [ "$rc" -ne 0 ] || fail "the guest read a file the host had deleted"
    echo new > "$TMP/data/new"
    assert_eq "$("$DEVVM" ssh cat /data/new)" new "a new file of the host after the restore"

    step "uellue-bot/devvm#51 with a snapshot: reset after the host deleted a file"
    echo gone2 > "$TMP/data/gone2"
    "$DEVVM" ssh cat /data/gone2 > /dev/null
    "$DEVVM" snapshot s51
    rm "$TMP/data/gone2"
    "$DEVVM" reset -y s51 > "$TMP/51-reset.log" 2>&1 || fail "the reset failed: $(cat "$TMP/51-reset.log")"
    assert_contains "$(cat "$TMP/51-reset.log")" "Reverted $name to snapshot s51"
    assert_eq "$("$DEVVM" ssh cat /data/kept)" kept "another file of the share after the reset"
    rc=0
    "$DEVVM" ssh cat /data/gone2 > "$TMP/51-gone2.log" 2>&1 || rc=$?
    echo "the guest, on the deleted file: rc=$rc $(cat "$TMP/51-gone2.log")"

    step "reset to the snapshot taken before the switch keeps devvm's virtiofsd"
    "$DEVVM" reset -y clean > "$TMP/clean.log" 2>&1 || fail "reset clean failed: $(cat "$TMP/clean.log")"
    cat "$TMP/clean.log"
    assert_not_contains "$(cat "$TMP/clean.log")" "Warning"
    out=$(vfs_of "$name")
    assert_not_contains "$out" " root"
    assert_contains "$out" " $(id -un)"
    "$DEVVM" ssh 'sudo sh -c "cp /bin/sh suid2; chown root:root suid2; chmod 4755 suid2"' 2>&1 || true
    no_setuid_root "$TMP/repo/suid2"
    rm -f suid2

    step "destroy leaves nothing"
    assert_contains "$("$DEVVM" destroy -y)" "Destroyed $name"
    assert_eq "$(vfs_of "$name")" "" "virtiofsd after destroy"
    [ ! -e "$sockdir" ] || fail "$sockdir is left"
    [ ! -e "$pool/$name.shares" ] || fail "the shares file is left"
}

run_tests
