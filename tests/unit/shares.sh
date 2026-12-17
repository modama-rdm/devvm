#!/bin/bash
# Shared folders of libvirt VMs that devvm serves itself, as the user (N10;
# uellue-bot/devvm#40): the definition with sockets, the virtiofsd processes, the switch of
# a VM made before, and what start, stop, save, reset, destroy, create and status do with
# them. libvirt is a stub; virtiofsd a fake that keeps a locked pid file and a listening
# socket as the real one does; setfacl a stub that logs.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# The fake virtiofsd: --help and --version as 1.13.2's; otherwise it locks SOCKET.pid
# (flock, as virtiofsd does), writes its pid there, listens on SOCKET and logs its
# arguments to $TMP/vfs-args, until SIGTERM or 60 s. FAKE_VFS_FAIL=1: it says why and ends.
fake_virtiofsd() {
    mkdir -p "$TMP/bin"
    cat > "$TMP/bin/virtiofsd" <<'EOF'
#!/usr/bin/python3 -I
import fcntl, os, signal, socket, sys, time
args = sys.argv[1:]
if args == ["--version"]:
    print("virtiofsd 1.13.2"); sys.exit(0)
if args == ["--help"]:
    print("--translate-uid <TRANSLATE_UID>\n--migration-on-error <MIGRATION_ON_ERROR>\n--readonly"); sys.exit(0)
if os.environ.get("FAKE_VFS_FAIL"):
    print("Error: the shared directory is gone", file=sys.stderr); sys.exit(1)
sock = [a.split("=", 1)[1] for a in args if a.startswith("--socket-path=")][0]
with open(os.path.join(os.environ["FAKE_VFS_LOG"], "vfs-args"), "a") as f:
    f.write(" ".join(args) + "\n")
pidfile = open(sock + ".pid", "w")
fcntl.flock(pidfile, fcntl.LOCK_EX | fcntl.LOCK_NB)
pidfile.write(str(os.getpid())); pidfile.flush()
s = socket.socket(socket.AF_UNIX); s.bind(sock); s.listen(1)
os.chmod(sock, 0o700)
signal.signal(signal.SIGTERM, lambda *_: os._exit(0))
print("Waiting for vhost-user socket connection...", file=sys.stderr, flush=True)
# As virtiofsd's sandbox: a child that serves, with the socket and the pid file's lock
if os.fork() == 0:
    with open(os.path.join(os.environ["FAKE_VFS_LOG"], "vfs-child"), "a") as f:
        f.write(str(os.getpid()) + "\n")
time.sleep(60)
EOF
    chmod +x "$TMP/bin/virtiofsd"
    export FAKE_VFS_LOG=$TMP
    virtiofsd_bin() { echo "$TMP/bin/virtiofsd"; }
    OWN_VIRTIOFSD=''   # asked again, of the fake
    setfacl() { echo "setfacl $*" >> "$TMP/acl"; }
    qemu_user() { echo libvirt-qemu; }
    # The harness's own clean-up, and the fakes a test left running
    trap 'end_fakes; rm -rf "${TMP:?}"' EXIT
}
# Whether PID runs: it exists and is no zombie. kill -0 counts a zombie as running, and
# where the PID 1 of a container reaps no orphans (GitHub's job containers), every ended
# virtiofsd stays one (CI of modama-rdm/devvm#38, unit-hosts)
alive() {   # PID
    local s
    s=$(cat "/proc/$1/stat" 2> /dev/null) || return 1
    s=${s##*) }
    [ "${s%% *}" != Z ]
}
# Ends what a test left running
end_fakes() { pkill -f "^/usr/bin/python3 -I $TMP/bin/virtiofsd" 2> /dev/null || true; }

# A VM in libvirt state $TMP/state whose definition shares the checkout (writable) and
# $TMP/data (read-only); OLD=1: served by libvirt (<source dir>), as a VM made before;
# otherwise by devvm (<source socket>), with the shares file. virsh logs its calls to
# $TMP/calls, and define and snapshot-create keep the XML they get in $TMP/defined.
stub_vm() {   # STATE [old]
    echo "$1" > "$TMP/state"
    VM_OLD=${2:-}
    mkdir -p "$TMP/data"
    : > "$TMP/calls"
    require_vm() { :; }
    vm_ssh() { :; }
    vm_ip() { echo 192.0.2.1; }
    await_ssh() { echo "await_ssh $1" >> "$TMP/calls"; }
    sync_clock() { :; }
    ensure_network() { :; }
    unpushed_report() { :; }
    has_managed_save() { return 1; }
    snapshot_exists() { [ -e "$TMP/snaps/$1.xml" ]; }
    if [ -z "$VM_OLD" ]; then
        printf 'devvm-ws rw %s\ndevvm-m1 ro %s\n' "$TMP/repo" "$TMP/data" > "$(shares_file)"
    fi
    # The definition and the snapshots "clean" and "s1" (s1 current), as libvirt keeps them
    vm_xml > "$TMP/def.xml"
    mkdir -p "$TMP/snaps"
    for s in clean s1; do
        { printf '<domainsnapshot>\n<name>%s</name>\n' "$s"; vm_xml; echo '</domainsnapshot>'; } > "$TMP/snaps/$s.xml"
    done
    echo s1 > "$TMP/snap-current"
    printf 'clean\ns1\n' > "$TMP/snap-order"
    # As libvirt 12.0.0 does, and 11.3.0 but for the first point: a domain with
    # <readonly/> beside a socket does not start (qemu_validate.c), and a redefine of an
    # existing snapshot that changes <readonly/> is refused (ABI check, domain_conf.c);
    # a redefine validates nothing else (snapshot_conf.c). Each dump ends with a blank
    # line, as virsh 11.3.0 prints it (seventh double review)
    virsh() {
        echo "$*" >> "$TMP/calls"
        case $1 in
            dumpxml) cat "$TMP/def.xml"; echo ;;
            domstate) cat "$TMP/state" ;;
            dominfo) echo "State:          $(cat "$TMP/state")"; echo "Managed save:   no" ;;
            start) stub_start "$TMP/def.xml" ;;
            shutdown|destroy) echo "shut off" > "$TMP/state" ;;
            managedsave) echo "shut off" > "$TMP/state" ;;
            undefine) ;;
            define) cp "$2" "$TMP/def.xml"; cp "$2" "$TMP/defined" ;;
            snapshot-list)   # in the order made, which is parents first
                local s
                while read -r s; do [ ! -e "$TMP/snaps/$s.xml" ] || echo "$s"; done < "$TMP/snap-order" ;;
            snapshot-current)   # as virsh 11.3.0 says it where there is none
                [ -s "$TMP/snap-current" ] || { printf "error: domain '%s' has no current snapshot\n\n" "$2" >&2; return 1; }
                cat "$TMP/snap-current" ;;
            snapshot-dumpxml) cat "$TMP/snaps/$4.xml"; echo ;;
            snapshot-delete) rm "$TMP/snaps/$4.xml" ;;
            snapshot-create)
                local name
                name=$(sed -n 's|<name>\(.*\)</name>|\1|p' "$4")
                if [ -e "$TMP/snaps/$name.xml" ] &&
                    [ "$(grep -c '<readonly/>' "$TMP/snaps/$name.xml")" != "$(grep -c '<readonly/>' "$4")" ]; then
                    echo "error: unsupported configuration: Target filesystem access mode does not match source" >&2
                    return 1
                fi
                cp "$4" "$TMP/snaps/$name.xml"
                cp "$4" "$TMP/snap-$name"
                [[ " $* " != *" --current "* ]] || echo "$name" > "$TMP/snap-current" ;;
            snapshot-info) printf 'State:          running\n' ;;
            snapshot-revert)
                sed -n '/<domain/,/<\/domain>/p' "$TMP/snaps/$4.xml" > "$TMP/def.xml"
                stub_start "$TMP/def.xml" ;;
        esac
    }
}
# QEMU's start of DEFINITION: refused with <readonly/> beside a socket (libvirt 12.0.0);
# each socket must be listening
stub_start() {   # DEFINITION
    local t
    if grep -q "<source socket=" "$1" && grep -q '<readonly/>' "$1"; then
        echo "error: unsupported configuration: readonly mode cannot be set for externally started virtiofsd" >&2
        return 1
    fi
    while read -r t; do
        [ -S "$(share_socket "$t")" ] || { echo "Failed to connect to '$(share_socket "$t")'" >&2; return 1; }
    done < <(sed -n "s|.*<source socket='[^']*/\([^/']*\)\.sock'/>.*|\1|p" "$1")
    [ -z "${START_FAILS:-}" ] || { echo "error: internal error: QEMU unexpectedly closed" >&2; return 1; }
    echo running > "$TMP/state"
}
vm_xml() {
    if [ -n "$VM_OLD" ]; then cat <<EOF
<domain type='kvm'>
  <devices>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <source dir='$TMP/repo'/>
      <target dir='devvm-ws'/>
      <alias name='fs0'/>
    </filesystem>
    <filesystem type='mount' accessmode='passthrough'>
      <driver type='virtiofs'/>
      <binary path='/usr/libexec/virtiofsd'/>
      <source dir='$TMP/data'/>
      <target dir='devvm-m1'/>
      <readonly/>
    </filesystem>
  </devices>
</domain>
EOF
    else cat <<EOF
<domain type='kvm'>
  <devices>
    <filesystem type='mount'>
      <driver type='virtiofs'/>
      <source socket='$(share_socket devvm-ws)'/>
      <target dir='devvm-ws'/>
    </filesystem>
    <filesystem type='mount'>
      <driver type='virtiofs'/>
      <source socket='$(share_socket devvm-m1)'/>
      <target dir='devvm-m1'/>
    </filesystem>
  </devices>
</domain>
EOF
    fi
}

test_the_shares_of_a_definition() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    assert_eq "$(libvirt_shares)" "devvm-ws rw own $TMP/repo
devvm-m1 ro own $TMP/data"
    assert_eq "$(vm_shares)" "devvm-ws $TMP/repo
devvm-m1 $TMP/data"
    assert_eq "$(writable_vm_shares)" ""   # devvm serves them: nothing to warn about
    stub_vm "shut off" old
    assert_eq "$(libvirt_shares)" "devvm-ws rw libvirt $TMP/repo
devvm-m1 ro libvirt $TMP/data"
    assert_eq "$(writable_vm_shares)" "$TMP/repo"
}

# Only on qemu:///system, for a user other than root, with a virtiofsd that maps ids by
# itself and has the migration options of #51
test_when_devvm_serves_the_shares() {
    . "$DEVVM"
    fake_virtiofsd
    own_virtiofsd || fail "not with a virtiofsd 1.13"
    OWN_VIRTIOFSD='' DEVVM_LIBVIRT_URI=qemu:///session
    if own_virtiofsd; then fail "a session libvirt runs virtiofsd as the user already"; fi
    OWN_VIRTIOFSD='' DEVVM_LIBVIRT_URI=qemu:///system
    id() { if [ "$1" = -u ]; then echo 0; else command id "$@"; fi; }
    if own_virtiofsd; then fail "devvm as root"; fi
    unset -f id
    OWN_VIRTIOFSD=''
    printf '#!/bin/sh\necho "--fd --shared-dir"\n' > "$TMP/bin/virtiofsd"   # 1.10, Ubuntu 24.04's
    if own_virtiofsd; then fail "a virtiofsd without --translate-uid"; fi
    # One that could not enforce read-only (third review, F8)
    OWN_VIRTIOFSD=''
    printf '#!/bin/sh\necho "--translate-uid --migration-on-error"\n' > "$TMP/bin/virtiofsd"
    if own_virtiofsd; then fail "a virtiofsd without --readonly"; fi
}

# Only rw in the shares file is writable; anything else is served read-only (third
# review, F7)
test_only_rw_is_served_writable() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    printf 'devvm-ws RW %s\ndevvm-m1 ro %s\n' "$TMP/repo" "$TMP/data" > "$(shares_file)"
    shares_start
    assert_contains "$(grep -- "--shared-dir $TMP/repo " "$TMP/vfs-args")" " --readonly"
    assert_contains "$(share_status_lines)" "Share:      $TMP/repo (read-only)"
}

test_a_share_is_served_as_the_user_and_ended() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    shares_start || fail "shares_start failed"
    local sock pid
    sock=$(share_socket devvm-ws)
    [ -S "$sock" ] || fail "no socket $sock"
    pid=$(share_pid "$sock") || fail "no virtiofsd for $sock"
    # In the pool, beside the disk (the principal, 247)
    assert_eq "$(share_dir)" "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.sockets" "the socket folder"
    assert_eq "$(stat -c %a "$(share_dir)")" 700 "mode of the socket folder"
    # The options: ids squashed to the user's, #51's migration options, read-only where set
    local args
    args=$(cat "$TMP/vfs-args")
    assert_contains "$args" "--socket-path=$sock --shared-dir $TMP/repo --translate-uid squash-guest:0:$(id -u):4294967295 --translate-gid squash-guest:0:$(id -g):4294967295 --migration-mode find-paths --migration-on-error guest-error --migration-verify-handles
"
    assert_contains "$args" "--shared-dir $TMP/data "
    assert_contains "$(grep -- "--shared-dir $TMP/data " <<< "$args")" " --readonly"
    assert_not_contains "$(grep -- "--shared-dir $TMP/repo " <<< "$args")" "--readonly"
    # QEMU's user: search on the socket folder and read and write on each socket; nothing
    # on the pool, which it can search already, as for the disks
    # The folder's whole ACL, without what a default ACL of the pool would leave (second
    # double review, opus 1)
    assert_contains "$(cat "$TMP/acl")" "setfacl -k -- $(share_dir)
setfacl --set u::rwx,g::---,o::---,u:libvirt-qemu:--x -- $(share_dir)"
    assert_contains "$(cat "$TMP/acl")" "setfacl -m u:libvirt-qemu:rw -- $sock"
    assert_not_contains "$(cat "$TMP/acl")" " -- $DEVVM_POOL_DIR
"
    # status names it
    assert_contains "$(share_status_lines)" "Share:      $TMP/repo (writable), served as you, running (pid $pid)"
    assert_contains "$(share_status_lines)" "Share:      $TMP/data (read-only), served as you, running (pid "
    # A second start ends the first one and starts anew
    shares_start
    if alive "$pid"; then fail "the first virtiofsd still runs"; fi
    pid=$(share_pid "$sock")
    shares_stop
    if alive "$pid"; then fail "virtiofsd still runs after shares_stop"; fi
    [ ! -e "$(share_dir)" ] || fail "the socket folder is left: $(ls "$(share_dir)")"
}

# virtiofsd holds none of devvm's open files: with create's lock, a second create of the
# name would say another runs, for the VM's life (second review, finding 1)
test_virtiofsd_holds_no_file_of_devvm() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    : > "$TMP/some.lock"
    exec {held}< "$TMP/some.lock"
    flock "$held"
    shares_start
    exec {held}<&-
    flock -n "$TMP/some.lock" true || fail "a virtiofsd holds devvm's lock"
}

# A stale pid file (virtiofsd ended, the lock is gone) and a pid file whose pid is
# another process: neither counts as running, and the other process is not killed
test_a_stale_pid_file_counts_for_nothing() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    mkdir -p "$(share_dir)"
    sleep 30 &
    local other=$!
    echo "$other" > "$(share_socket devvm-ws).pid"
    if share_pid "$(share_socket devvm-ws)"; then fail "an unlocked pid file counts as running"; fi
    # Locked by another process, which is no virtiofsd of this socket
    flock "$(share_socket devvm-ws).pid" sleep 30 &
    sleep 0.3
    share_pid "$(share_socket devvm-ws)" > /dev/null || fail "a locked pid file"
    share_stop "$(share_socket devvm-ws)"
    alive "$other" || fail "share_stop killed a process that is no virtiofsd of the socket"
    kill "$other" %2 2> /dev/null || true
}

test_a_virtiofsd_that_does_not_start_is_said_and_nothing_is_left() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    export FAKE_VFS_FAIL=1
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "Cannot serve $TMP/repo to $DEVVM_VM_NAME: its virtiofsd did not start. It said:
    Error: the shared directory is gone"
    [ ! -e "$(share_dir)" ] || fail "left behind: $(ls "$(share_dir)")"
}

# Paths devvm did not make are refused: a symlink or a file where the socket folder goes;
# a pool that others can write to, where one could swap the folder for theirs
test_the_socket_folder_must_be_the_users_own() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    mkdir "$TMP/elsewhere"
    ln -s "$TMP/elsewhere" "$(share_dir)"
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "$(share_dir) is not a folder of $USER_NAME's own"
    [ -z "$(ls "$TMP/elsewhere")" ] || fail "made something behind the symlink"
    rm "$(share_dir)"
    : > "$(share_dir)"
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "is not a folder of $USER_NAME's own"
    rm "$(share_dir)"
    chmod 0777 "$DEVVM_POOL_DIR"
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "other users can write to the pool $DEVVM_POOL_DIR:
others can write to it (mode 777)"
    [ ! -e "$(share_dir)" ] || fail "made the socket folder in a pool others can write to"
    chmod 0751 "$DEVVM_POOL_DIR"
    shares_start || fail "a pool of mode 751"
}

# Other ways for other users to write to the pool, and a network file system: refused
# before anything is made there (second double review: opus 1, 2, 4; fable 4, 5)
test_a_pool_others_can_write_to_by_acl_or_group_or_on_nfs_is_refused() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    getfacl() { printf 'user::rwx\nuser:bob:rwx\ngroup::r-x\nmask::rwx\nother::--x\ndefault:user:bob:rwx\n'; }
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "its ACL lets another user or group write to it (user:bob:rwx default:user:bob:rwx)"
    [ ! -e "$(share_dir)" ] || fail "made the socket folder"
    unset -f getfacl
    getfacl() { :; }
    # A group of the pool with other members: refused; the user's private group: taken
    chmod 0775 "$DEVVM_POOL_DIR"
    getent() { if [ "$1" = group ]; then echo "users:x:$(id -g):"; else command getent "$@"; fi; }
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "its group users can write to it (mode 775), and that group is not $USER_NAME's alone"
    getent() { if [ "$1" = group ]; then echo "$USER_NAME:x:$(id -g):"; else command getent "$@"; fi; }
    shares_start || fail "a pool of the user's private group, 775"
    shares_stop
    # NFS
    stat() { if [ "$1" = -L ] && [ "$2" = -f ]; then echo nfs; else command stat "$@"; fi; }
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "the pool $DEVVM_POOL_DIR is on nfs, a file system"
}

# The pool's path as text, not as a pattern: a pool named c++ (second double review, both)
test_a_pool_path_with_pattern_characters_is_no_pattern() {
    mkdir "$TMP/c++pool[1]"
    . "$DEVVM"
    fake_virtiofsd
    DEVVM_POOL_DIR="$TMP/c++pool[1]"
    stub_vm "shut off"
    shares_start
    local pid
    pid=$(share_pid "$(share_socket devvm-ws)")
    shares_stop
    if alive "$pid"; then fail "virtiofsd $pid is left in a pool named c++pool[1]"; fi
}

# create refuses a pool it cannot keep sockets in before the download (both reviewers)
test_create_checks_the_pool_before_the_download() {
    . "$DEVVM"
    stub_create_with_shares
    chmod 0777 "$DEVVM_POOL_DIR"
    image_download() { echo "STUB: downloaded"; }
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "Nothing was made."
    assert_not_contains "$(cat "$TMP/out")" "STUB: downloaded"
    [ ! -e "$DISK" ] || fail "the disk was made"
    assert_not_contains "$(cat "$TMP/vi-args" 2> /dev/null)" "--import"   # only --osinfo list
}

# start does not switch an older VM into a pool it cannot keep sockets in (fable 2)
test_start_does_not_switch_into_an_unusable_pool() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    chmod 0777 "$DEVVM_POOL_DIR"
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "other users can write to the pool"
    assert_not_contains "$(cat "$TMP/calls")" define
}

# Where AppArmor mediates unix sockets and libvirt uses it, devvm needs the rule for its
# sockets: without it, create, start and reset stop and say what to add with sudo; with
# it, or without the mediation, they go on (the principal on #40, 268, 274)
test_apparmor_without_the_rule_is_said_with_the_rule() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    mkdir -p "$SHARE_AA_FEATURES/network_v9"
    : > "$SHARE_AA_FEATURES/network_v9/af_unix"
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = capabilities ]; then echo capabilities >> "$TMP/calls"; echo "<secmodel><model>apparmor</model></secmodel>"
        else stub_virsh "$@"; fi
    }
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot serve the shared folders of $DEVVM_VM_NAME: AppArmor on this host lets QEMU connect only to"
    local pool file d=$SHARE_AA_DIR/abstractions/libvirt-qemu.d
    pool=$(realpath "$DEVVM_POOL_DIR")
    file=$d/devvm$(tr '/' '-' <<< "$pool")
    assert_contains "$(cat "$TMP/out")" "    sudo install -d -m 0755 $d
    echo '$pool/*.sockets/*.sock rw,' | sudo tee $file"
    # Its reach, said as it is (fifth review)
    assert_contains "$(cat "$TMP/out")" "Every QEMU on this host may then connect to every socket of devvm in the pool"
    # Once per command (fifth review)
    assert_eq "$(grep -c '^capabilities' "$TMP/calls")" 1 "checks in one start"
    assert_not_contains "$(cat "$TMP/calls")" "start $DEVVM_VM_NAME"
    [ ! -e "$(share_dir)" ] || fail "made the socket folder"
    # In a file AppArmor's include skips: still missing
    mkdir -p "$d"
    echo "$pool/*.sockets/*.sock rw," > "$d/.devvm"
    echo "$pool/*.sockets/*.sock rw," > "$d/devvm.dpkg-old"
    # (sixth review: also these, as libapparmor's _aa_is_blacklisted)
    echo "$pool/*.sockets/*.sock rw," > "$d/devvm.orig"
    echo "$pool/*.sockets/*.sock rw," > "$d/README"
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "sudo tee $file"
    # Written otherwise, with blanks and a comment: taken (fifth review)
    printf '# for devvm\n  %s/*.sockets/*.sock   rw ,  # QEMU to the sockets\n' "$pool" > "$d/admin-rules"
    SHARE_AA_DONE=''
    cmd_start > /dev/null 2>&1 || fail "start with the admin's rule failed"
    cmd_stop > /dev/null
    rm "$d/admin-rules"
    # With the rule as the message says to write it, it starts
    echo "$pool/*.sockets/*.sock rw," > "$file"
    SHARE_AA_DONE=''
    cmd_start > /dev/null 2>&1 || fail "start with the rule failed"
    cmd_stop > /dev/null
    rm "$file"
    # DEVVM_APPARMOR_CHECK=0: no check (fifth review)
    SHARE_AA_DONE='' DEVVM_APPARMOR_CHECK=0
    cmd_start > /dev/null 2>&1 || fail "start with the check off failed"
    cmd_stop > /dev/null
    DEVVM_APPARMOR_CHECK=1
    # A libvirt without AppArmor: no rule needed
    virsh() { if [ "$1" = capabilities ]; then echo "<secmodel><model>selinux</model></secmodel>"; else stub_virsh "$@"; fi; }
    SHARE_AA_DONE=''
    cmd_start > /dev/null 2>&1 || fail "start without AppArmor in libvirt failed"
}

# The rule's file: one name per pool path, and never one AppArmor's include skips (sixth
# review)
test_the_rule_file_is_one_per_pool_and_read_by_apparmor() {
    . "$DEVVM"
    local a b
    a=$(DEVVM_POOL_DIR=/a/b-c share_aa_file) b=$(DEVVM_POOL_DIR=/a-b/c share_aa_file)
    [ "$a" != "$b" ] || fail "two pools, one file: $a"
    assert_eq "$(DEVVM_POOL_DIR=/var/lib/libvirt/images/devvm share_aa_file)" \
        "$SHARE_AA_DIR/abstractions/libvirt-qemu.d/devvm-var-lib-libvirt-images-devvm" "the name of the README's example"
    assert_eq "$(DEVVM_POOL_DIR=/p/x+y share_aa_file)" "$SHARE_AA_DIR/abstractions/libvirt-qemu.d/devvm-p-x++y"
    local p f
    for p in /p/x.orig /p/x.rpmnew /p/x.dpkg-new /p/x.pacsave /p/x.rej; do
        f=$(DEVVM_POOL_DIR=$p share_aa_file)
        ! share_aa_skipped "${f##*/}" || fail "pool $p: AppArmor skips $f"
    done
    for f in README .x x.orig x.rej x.pacnew x.dpkg-remove 'x~'; do share_aa_skipped "$f" || fail "not skipped: $f"; done
    for f in devvm-p x.orig.y x.dpkg-foo; do ! share_aa_skipped "$f" || fail "skipped: $f"; done
}

# A pool path AppArmor would read as a pattern: no rule printed, the way on said
test_apparmor_and_a_pool_path_with_pattern_characters() {
    mkdir "$TMP/pool{1}"
    . "$DEVVM"
    fake_virtiofsd
    DEVVM_POOL_DIR="$TMP/pool{1}"
    stub_vm "shut off"
    mkdir -p "$SHARE_AA_FEATURES/network_v9"
    : > "$SHARE_AA_FEATURES/network_v9/af_unix"
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() { if [ "$1" = capabilities ]; then echo "<model>apparmor</model>"; else stub_virsh "$@"; fi; }
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "has characters that devvm does not"
    assert_contains "$(cat "$TMP/out")" "set DEVVM_APPARMOR_CHECK=0 in"
    assert_not_contains "$(cat "$TMP/out")" "sudo tee"
}

# A pool whose file system has no POSIX ACLs: said, nothing left running
test_a_pool_without_acls_is_said() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    setfacl() { echo "setfacl: Operation not supported" >&2; return 1; }
    assert_fails shares_start
    assert_contains "$(cat "$TMP/out")" "setfacl could not give libvirt-qemu search on $(share_dir);
the pool's file system needs POSIX ACLs."
    [ ! -e "$(share_dir)" ] || fail "the empty socket folder is left (fable 8)"
    [ -z "$(pgrep -f "^/usr/bin/python3 -I $TMP/bin/virtiofsd")" ] || fail "a virtiofsd is left"
}

test_a_name_too_long_for_the_socket_is_refused() {
    . "$DEVVM"
    fake_virtiofsd
    DEVVM_VM_NAME=$(printf 'n%.0s' {1..90})
    assert_fails share_socket_check devvm-ws
    assert_contains "$(cat "$TMP/out")" "would be too long: "
    assert_contains "$(cat "$TMP/out")" "Use a shorter VM name ($PROG -n NAME create) or pool path."
    # Bytes, not characters: a pool path of 40 two-byte characters, under 108 characters
    # but not under 108 bytes (fable 7)
    local pool=$DEVVM_POOL_DIR
    DEVVM_VM_NAME=repo-main DEVVM_POOL_DIR="$TMP/$(printf 'ä%.0s' {1..40})"
    assert_fails share_socket_check devvm-ws
    DEVVM_POOL_DIR=$pool
    share_socket_check devvm-ws
}

# start: the virtiofsd before QEMU; a start that fails leaves none
test_start_serves_the_shares_before_the_vm_starts() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_not_contains "$out" "Warning"
    assert_contains "$(cat "$TMP/calls")" "start $DEVVM_VM_NAME"
    share_pid "$(share_socket devvm-ws)" > /dev/null || fail "no virtiofsd after start"
    # stop ends them
    cmd_stop > /dev/null
    [ ! -e "$(share_dir)" ] || fail "left after stop: $(ls "$(share_dir)")"
    START_FAILS=1
    assert_fails cmd_start
    [ ! -e "$(share_dir)" ] || fail "left after a failed start: $(ls "$(share_dir)")"
}

test_save_ends_what_is_left_and_start_restores_with_new_ones() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    shares_start
    cmd_save > /dev/null
    [ ! -e "$(share_dir)" ] || fail "left after save"
    echo "shut off" > "$TMP/state"
    vm_state() { echo saved; }
    cmd_start > /dev/null 2>&1 || fail "the restore failed"
    share_pid "$(share_socket devvm-m1)" > /dev/null || fail "no virtiofsd for the restore"
}

# reset of a running VM: QEMU restarts within the revert, so the VM stops first, and the
# virtiofsd are listening before the revert
test_reset_stops_the_vm_and_serves_the_shares_before_the_revert() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        [ "$1" != snapshot-revert ] || [ -S "$(share_socket devvm-ws)" ] || { echo "revert without a socket" >&2; return 1; }
        stub_virsh "$@"
    }
    out=$(cmd_reset -y 2>&1) || fail "reset failed: $out"
    assert_eq "$(grep -E '^(destroy|snapshot-revert)' "$TMP/calls" | cut -d' ' -f1 | paste -sd ' ')" "destroy snapshot-revert"
    share_pid "$(share_socket devvm-ws)" > /dev/null || fail "no virtiofsd after reset"
}

# A VM made before devvm served its shares: start while it is off switches it, its
# definition and its snapshots', with one line; no warning
test_start_switches_a_vm_made_before() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "$DEVVM_VM_NAME: devvm serves its shared folders as you from now on, no longer libvirt as root."
    assert_not_contains "$out" "Warning"
    assert_eq "$(cat "$(shares_file)")" "devvm-ws rw $TMP/repo
devvm-m1 ro $TMP/data"
    local xml
    xml=$(cat "$TMP/defined")
    assert_contains "$xml" "<filesystem type='mount'>
      <driver type='virtiofs'/>
      <source socket='$(share_socket devvm-ws)'/>
      <target dir='devvm-ws'/>
      <alias name='fs0'/>"
    assert_contains "$xml" "<source socket='$(share_socket devvm-m1)'/>"
    assert_not_contains "$xml" "accessmode"
    assert_not_contains "$xml" "<binary"
    # Not in the definition: libvirt 12.0.0 refuses it with an external virtiofsd, which
    # enforces it (--readonly, from the shares file)
    assert_not_contains "$xml" "<readonly/>"
    assert_not_contains "$xml" "source dir"
    # Each snapshot, without <readonly/>: its metadata removed (a redefine in place could
    # not drop it), leaves first, and defined again, parents first, s1 current again
    local s
    for s in clean s1; do
        assert_contains "$(cat "$TMP/snaps/$s.xml")" "<source socket='$(share_socket devvm-m1)'/>"
        assert_not_contains "$(cat "$TMP/snaps/$s.xml")" "<readonly/>"
    done
    assert_eq "$(grep -E '^snapshot-(delete|create) ' "$TMP/calls" | awk '{print $1}' | paste -sd ' ')" \
        "snapshot-delete snapshot-delete snapshot-create snapshot-create" "deletes before creates"
    assert_eq "$(grep '^snapshot-delete ' "$TMP/calls" | awk '{print $4}' | paste -sd ' ')" "s1 clean" "leaves first"
    assert_eq "$(cat "$TMP/snap-current")" s1 "the current snapshot"
    [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before" ] || fail "the saved snapshots are left"
    share_pid "$(share_socket devvm-ws)" > /dev/null || fail "no virtiofsd after the switch"
    # A reset to the snapshot from before the switch starts (libvirt 12.0.0 would refuse
    # one with <readonly/> beside a socket)
    out=$(cmd_reset -y clean 2>&1) || fail "reset failed: $out"
    assert_contains "$out" "Reverted $DEVVM_VM_NAME to snapshot clean"
}

# fs_to_sockets: folders become sockets, <readonly/> goes, a second pass changes nothing
test_fs_to_sockets() {
    . "$DEVVM"
    VM_OLD=1
    local out
    out=$(vm_xml | fs_to_sockets)
    assert_contains "$out" "<source socket='$(share_socket devvm-m1)'/>
      <target dir='devvm-m1'/>
    </filesystem>"
    assert_not_contains "$out" "<readonly/>"
    assert_eq "$(fs_to_sockets <<< "$out")" "$out" "a second pass"
}

# A VM of an earlier devvm of this branch: sockets, but <readonly/> in its definition and
# snapshots, which libvirt 12.0.0 does not start; start and reset take it out (third
# review, F1, F4)
stub_vm_with_readonly_sockets() {
    stub_vm "$1"
    local f
    for f in "$TMP/def.xml" "$TMP"/snaps/*.xml; do
        awk -v ro='      <readonly/>' '{ print } /<target dir=.devvm-m1.\/>/ { print ro }' "$f" > "$f.new"
        mv "$f.new" "$f"
    done
}
test_start_and_reset_take_readonly_out_of_a_vm_with_sockets() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm_with_readonly_sockets "shut off"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "no longer mark devvm's shares read-only for libvirt (virtiofsd does)"
    assert_not_contains "$(cat "$TMP/def.xml" "$TMP"/snaps/*.xml)" "<readonly/>"
    # Again: nothing to do, nothing defined again (seventh review: virsh's blank line at
    # the end of a dump made every start redefine)
    cmd_stop > /dev/null
    : > "$TMP/calls"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_not_contains "$out" "read-only for libvirt"
    assert_not_contains "$(cat "$TMP/calls")" "define"
    assert_not_contains "$(cat "$TMP/calls")" "snapshot-delete"
    # reset of a running VM whose snapshots carry it
    cmd_stop > /dev/null
    stub_vm_with_readonly_sockets running
    out=$(cmd_reset -y clean 2>&1) || fail "reset failed: $out"
    assert_contains "$out" "Reverted $DEVVM_VM_NAME to snapshot clean"
    assert_not_contains "$(cat "$TMP/def.xml")" "<readonly/>"
    : > "$TMP/calls"
    out=$(cmd_reset -y clean 2>&1) || fail "reset failed: $out"
    assert_not_contains "$(cat "$TMP/calls")" "define"
}

# A snapshot libvirt does not take again: said, with where the old ones are kept, and the
# VM is not started
test_a_snapshot_libvirt_refuses_is_said_with_the_way_back() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = snapshot-create ] && grep -q '<name>s1</name>' "$4"; then
            echo "error: XML error: stub refusal" >&2; return 1
        fi
        stub_virsh "$@"
    }
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: libvirt refused snapshot \"s1\" with devvm's sockets: error: XML error: stub refusal"
    assert_contains "$(cat "$TMP/out")" "kept in $dir; the next $PROG start tries again from there"
    # Where libvirt refuses the same again: the way to give the snapshot up
    assert_contains "$(cat "$TMP/out")" "then drop the snapshot that was refused: $PROG -n $DEVVM_VM_NAME snapshot -d NAME"
    # The way back: only the one libvirt lacks, as it was, with its URI, current
    assert_contains "$(cat "$TMP/out")" "    virsh -c qemu:///system snapshot-create $DEVVM_VM_NAME --xmlfile $dir/2.xml --redefine --current   # s1"
    assert_not_contains "$(cat "$TMP/out")" "$dir/1.xml"
    assert_eq "$(cut -f2- "$dir/list")" "0	clean
1	s1" "the list"
    [ ! -e "$dir/list.tmp" ] || fail "list.tmp is left"
    assert_not_contains "$(cat "$TMP/calls")" "start $DEVVM_VM_NAME"
    # While the folder is there, reset and snapshot refuse and name stop and start
    local c
    local -a words
    for c in "cmd_reset -y clean" "cmd_snapshot s2" "cmd_snapshot -u clean" "cmd_snapshot -d clean"; do
        read -ra words <<< "$c"
        assert_fails "${words[@]}"
        assert_contains "$(cat "$TMP/out")" "devvm has not finished defining its snapshots again"
        assert_contains "$(cat "$TMP/out")" "$PROG -n $DEVVM_VM_NAME stop, then $PROG -n $DEVVM_VM_NAME start carries it on."
    done
    [ ! -e "$TMP/snaps/s2.xml" ] || fail "a snapshot was taken while the repair is pending"
    # The next start carries on from the folder, once libvirt takes it
    unset -f virsh
    eval "$(declare -f stub_virsh | sed 's/^stub_virsh ()/virsh ()/')"
    : > "$TMP/calls"
    out=$(cmd_start 2>&1) || fail "the start after the refusal failed: $out"
    [ ! -e "$dir" ] || fail "the folder is left once all are back"
    # Said as a repair carried on, not as the read-only switch (sixth review, F)
    assert_contains "$out" "$DEVVM_VM_NAME: devvm has defined its snapshots again for the shared folders it serves as you."
    assert_not_contains "$out" "read-only for libvirt"
    assert_contains "$(cat "$TMP/snaps/s1.xml")" "<source socket="
    assert_eq "$(cat "$TMP/snap-current")" s1 "the current snapshot"
}

# A delete libvirt refuses: said, the folder kept, nothing started; every delete asks for
# the metadata only, in a branched tree too, leaves first
test_a_refused_delete_is_said_and_every_delete_is_of_metadata() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    sed 's|<name>s1</name>|<name>s2</name>|' "$TMP/snaps/s1.xml" > "$TMP/snaps/s2.xml"
    printf 'clean\ns1\ns2\n' > "$TMP/snap-order"   # s1 and s2 both children of clean
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = snapshot-delete ] && [ "$4" = s1 ] && [ -z "${DELETES:-}" ]; then echo "error: stub delete refusal" >&2; return 1; fi
        stub_virsh "$@"
    }
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: libvirt did not remove the metadata of snapshot \"s1\": error: stub delete refusal"
    [ -f "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before/list" ] || fail "the folder is gone"
    assert_not_contains "$(cat "$TMP/calls")" "start $DEVVM_VM_NAME"
    DELETES=1
    : > "$TMP/calls"
    cmd_start > /dev/null 2>&1 || fail "the second start failed"
    assert_eq "$(grep '^snapshot-delete ' "$TMP/calls" | awk '{print $4, $5}' | paste -sd ' ')" "s1 --metadata clean --metadata" \
        "deletes (s2 went at the first try)"
    assert_eq "$(grep -c '^snapshot-create ' "$TMP/calls")" 3 "snapshots defined again"
    local s
    for s in clean s1 s2; do [ -e "$TMP/snaps/$s.xml" ] || fail "snapshot $s is missing"; done
}

# Each step of the repair is checked, though errexit is off there (start calls it as
# shares_fix start || exit 1): a snapshot libvirt does not give, a list of snapshots it
# does not give, a shares file that cannot be written stop with the reason and remove
# nothing (sixth review, A)
test_a_failed_step_of_the_repair_stops_and_removes_nothing() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before c
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        case "$1 ${4:-}" in
            "snapshot-dumpxml s1") [ -z "${FAIL_DUMP:-}" ] || { echo "error: stub: libvirtd went away" >&2; return 1; } ;;
            "snapshot-list --topological") [ -z "${FAIL_LIST:-}" ] || { echo "error: stub list" >&2; return 1; } ;;
            "snapshot-current ") [ -z "${FAIL_CURRENT:-}" ] || { echo "error: stub: libvirtd went away" >&2; return 1; } ;;
        esac
        stub_virsh "$@"
    }
    for c in "FAIL_DUMP:libvirt did not give the definition of snapshot \"s1\"" \
        "FAIL_LIST:libvirt did not list its snapshots" \
        "FAIL_CURRENT:libvirt did not say which snapshot is current: error: stub: libvirtd went away" \
        "NEW_DIR:devvm could not write $(shares_file)"; do
        FAIL_DUMP='' FAIL_LIST='' FAIL_CURRENT=''
        case ${c%%:*} in
            FAIL_DUMP) FAIL_DUMP=1 ;;
            FAIL_LIST) FAIL_LIST=1 ;;
            FAIL_CURRENT) FAIL_CURRENT=1 ;;
            NEW_DIR) mkdir "$(shares_file).new" ;;
        esac
        : > "$TMP/calls"
        assert_fails cmd_start
        assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: ${c#*:}; nothing was removed."
        assert_not_contains "$(cat "$TMP/calls")" "snapshot-delete"
        assert_not_contains "$(cat "$TMP/calls")" "define"
        assert_not_contains "$(cat "$TMP/calls")" "start $DEVVM_VM_NAME"
        [ ! -e "$dir" ] || fail "${c%%:*}: the folder was saved"
        [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-work" ] || fail "${c%%:*}: the work files are left"
    done
    rmdir "$(shares_file).new"
    # No current snapshot: virsh fails with that, and the repair goes on
    : > "$TMP/snap-current"
    : > "$TMP/calls"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    for c in clean s1; do assert_contains "$(cat "$TMP/snaps/$c.xml")" "<source socket="; done
    assert_not_contains "$(cat "$TMP/calls")" "--current"
}

# What virsh writes to stderr besides its answer (LIBVIRT_DEBUG=1, warnings) is no part of
# the current snapshot's name; on a failure the reason is virsh's error line (eighth review)
test_virsh_debug_output_neither_loses_the_current_mark_nor_hides_the_reason() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = snapshot-current ]; then
            echo "2026-12-17 15:10:50.123+0000: 4242: info : libvirt version: 11.3.0" >&2
            [ -z "${FAIL_CURRENT:-}" ] || { echo "error: stub: libvirtd went away" >&2; echo "2026-12-17 15:10:50.124+0000: 4242: debug : virConnectClose" >&2; return 1; }
        fi
        stub_virsh "$@"
    }
    # A failure among debug lines: stopped, with virsh's error
    FAIL_CURRENT=1
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: libvirt did not say which snapshot is current: error: stub: libvirtd went away; nothing was removed."
    assert_not_contains "$(cat "$TMP/calls")" "snapshot-delete"
    # Success with debug lines: s1 stays current
    FAIL_CURRENT=''
    : > "$TMP/calls"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$(grep '^snapshot-create ' "$TMP/calls" | tail -n 1)" "--current"
    assert_contains "$(cat "$TMP/snap-current")" s1
    # None current, with debug lines: the repair goes on
    cmd_stop > /dev/null
    stub_vm "shut off" old
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        [ "$1" != snapshot-current ] || echo "2026-12-17 15:10:50.123+0000: 4242: info : libvirt version: 11.3.0" >&2
        stub_virsh "$@"
    }
    : > "$TMP/snap-current"
    out=$(cmd_start 2>&1) || fail "start without a current snapshot failed: $out"
    assert_contains "$(cat "$TMP/snaps/s1.xml")" "<source socket="
}

# A file that cannot be read is not the same as another (eighth review)
test_xml_same_counts_an_unreadable_file_as_different() {
    . "$DEVVM"
    printf '<a/>\n' > "$TMP/a.xml"
    printf '<a/>\n\n' > "$TMP/b.xml"
    xml_same "$TMP/a.xml" "$TMP/b.xml" || fail "a blank line at the end made them differ"
    ! xml_same "$TMP/none1.xml" "$TMP/none2.xml" 2> /dev/null || fail "two missing files count as the same"
    ! xml_same "$TMP/a.xml" "$TMP/none2.xml" 2> /dev/null || fail "a missing file counts as the same"
}

# A definition libvirt refuses: no folder is saved, so nothing else refuses after it, and
# the refusal says what to do (sixth review, D)
test_a_refused_definition_leaves_no_folder() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = define ] && [ -z "${DEFINES:-}" ]; then echo "error: stub define refusal" >&2; return 1; fi
        stub_virsh "$@"
    }
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: libvirt refused its definition with devvm's sockets: error: stub define refusal"
    assert_contains "$(cat "$TMP/out")" "Nothing was removed, and its snapshots are as they were. See the definition (virsh -c qemu:///system edit $DEVVM_VM_NAME),"
    [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before" ] || fail "the folder was saved"
    assert_not_contains "$(cat "$TMP/calls")" "snapshot-delete"
    DEFINES=1
    out=$(cmd_start 2>&1) || fail "start failed: $out"
}

# A resumed repair: said as such, and carried on also where the definition has gained a
# share devvm cannot take over (sixth review, F)
test_a_resumed_repair_carries_on_where_the_definition_is_not_taken_over() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = snapshot-create ] && grep -q '<name>s1</name>' "$4" && [ -z "${REDEFINES:-}" ]; then
            echo "error: stub refusal" >&2; return 1
        fi
        stub_virsh "$@"
    }
    assert_fails cmd_start
    [ -f "$dir/list" ] || fail "no folder to resume from"
    [ ! -e "$TMP/snaps/s1.xml" ] || fail "s1 was not removed"
    awk -v d="$TMP/data" '/<\/devices>/ { print "    <filesystem type=\047mount\047>\n      <driver type=\047virtiofs\047/>\n      <binary path=\047/x\047>\n        <cache mode=\047none\047/>\n      </binary>\n      <source dir=\047" d "\047/>\n      <target dir=\047t\047/>\n    </filesystem>" } { print }' \
        "$TMP/def.xml" > "$TMP/def.new"
    mv "$TMP/def.new" "$TMP/def.xml"
    REDEFINES=1
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "its definition has a shared folder devvm cannot take over"
    [ -e "$TMP/snaps/s1.xml" ] || fail "s1 was not defined again"
    [ ! -e "$dir" ] || fail "the folder is left"
}

# The words of a repair that is retried or resumed say what was done: a definition taken
# before the snapshots could be saved, the snapshots repaired at the next start; a
# definition refused while snapshots are already removed (seventh review)
test_a_retried_or_resumed_repair_says_what_was_done() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before
    # The definition is taken, the snapshots cannot be saved
    sync() { return 1; }
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: devvm could not save its snapshots in $dir."
    assert_contains "$(cat "$TMP/out")" "Its definition names devvm's sockets now; its snapshots are as they were, and the next $PROG start repairs them."
    assert_not_contains "$(cat "$TMP/out")" "nothing was removed"
    unset -f sync
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "$DEVVM_VM_NAME: devvm has defined its snapshots again for the shared folders it serves as you."
    assert_not_contains "$out" "read-only for libvirt"
    # A resumed repair whose definition libvirt refuses: the snapshots removed are kept
    cmd_stop > /dev/null
    stub_vm "shut off" old
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = snapshot-create ] && grep -q '<name>s1</name>' "$4" && [ -z "${REDEFINES:-}" ]; then
            echo "error: stub refusal" >&2; return 1
        fi
        if [ "$1" = define ] && [ -n "${REDEFINES:-}" ]; then echo "error: stub define refusal" >&2; return 1; fi
        stub_virsh "$@"
    }
    assert_fails cmd_start
    [ -f "$dir/list" ] || fail "no folder to resume from"
    VM_OLD=1 vm_xml > "$TMP/def.xml"   # the definition as it was, changed outside devvm
    REDEFINES=1
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "Cannot start $DEVVM_VM_NAME: libvirt refused its definition with devvm's sockets: error: stub define refusal"
    # Not sure: the earlier run may have been a reset, and may have stopped before any
    # was removed (eighth review)
    assert_contains "$(cat "$TMP/out")" "An earlier $PROG start or reset may have removed the metadata of snapshots, which are kept in $dir;"
    assert_not_contains "$(cat "$TMP/out")" "Nothing was removed"
    [ -f "$dir/list" ] || fail "the folder is gone"
    # A resumed repair that also defines the definition again (it was changed outside
    # devvm): said with the snapshots (eighth review)
    stub_vm_with_readonly_sockets "shut off"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "$DEVVM_VM_NAME: devvm has defined the VM and its snapshots again for the shared folders it serves as you."
    assert_not_contains "$out" "read-only for libvirt"
    [ ! -e "$dir" ] || fail "the folder is left"
}

# One lock order, the VM's snapshots lock before the pool's shares lock: start and reset
# wait for the first without holding the second, which destroy takes in shares_stop while
# it holds the first; reset stops the VM only once it holds the first; neither lock is
# held while start waits for SSH (sixth review, B, C)
test_start_and_reset_wait_for_the_snapshots_lock_holding_nothing_else() {
    . "$DEVVM"
    fake_virtiofsd
    local f=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots.lock c held pid
    local -a args
    for c in start reset; do
        args=()
        if [ "$c" = start ]; then stub_vm "shut off" old; else stub_vm running old; args=(-y); fi
        touch "$f"
        exec {held}< "$f"
        flock "$held"
        ( exec {held}<&-; "cmd_$c" "${args[@]}" > "$TMP/$c.log" 2>&1 ) &
        pid=$!
        sleep 0.5
        assert_contains "$(cat "$TMP/$c.log")" "Waiting for another devvm that works on the snapshots of $DEVVM_VM_NAME"
        flock -n "$DEVVM_POOL_DIR/shares.lock" true || fail "$c holds the shares lock while it waits for the snapshots lock"
        assert_not_contains "$(cat "$TMP/calls")" "destroy"
        exec {held}<&-
        wait "$pid" || fail "$c failed: $(cat "$TMP/$c.log")"
    done
    cmd_stop > /dev/null
    stub_vm "shut off"
    await_ssh() {
        flock -n "$f" true || echo "the snapshots lock held" >> "$TMP/calls"
        flock -n "$DEVVM_POOL_DIR/shares.lock" true || echo "the shares lock held" >> "$TMP/calls"
    }
    cmd_start > /dev/null
    assert_not_contains "$(cat "$TMP/calls")" "lock held"
}

# A repair begun while reset waited for the snapshots lock: reset looks again under it and
# refuses, also for a VM without shares devvm serves (seventh review)
test_reset_looks_for_a_repair_again_under_the_lock() {
    . "$DEVVM"
    stub_vm running
    libvirt_shares() { :; }
    local f=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots.lock held pid rc=0
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before
    touch "$f"
    exec {held}< "$f"
    flock "$held"
    ( exec {held}<&-; cmd_reset -y clean > "$TMP/reset.log" 2>&1 ) &
    pid=$!
    sleep 0.5
    assert_contains "$(cat "$TMP/reset.log")" "Waiting for another devvm that works on the snapshots of $DEVVM_VM_NAME"
    mkdir -p "$dir"
    printf '1\t1\ts1\n' > "$dir/list"
    exec {held}<&-
    wait "$pid" || rc=$?
    [ "$rc" != 0 ] || fail "reset went on: $(cat "$TMP/reset.log")"
    assert_contains "$(cat "$TMP/reset.log")" "Cannot reset $DEVVM_VM_NAME: devvm has not finished defining its snapshots again"
    assert_not_contains "$(cat "$TMP/calls")" "snapshot-revert"
}

# A snapshot deleted while reset waited for the snapshots lock: reset looks for it again
# under the lock and stops before the VM is stopped (eighth review)
test_reset_looks_for_the_snapshot_again_under_the_lock() {
    . "$DEVVM"
    stub_vm running
    libvirt_shares() { :; }
    local f=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots.lock held pid rc=0
    touch "$f"
    exec {held}< "$f"
    flock "$held"
    ( exec {held}<&-; cmd_reset -y s1 > "$TMP/reset.log" 2>&1 ) &
    pid=$!
    sleep 0.5
    assert_contains "$(cat "$TMP/reset.log")" "Waiting for another devvm that works on the snapshots of $DEVVM_VM_NAME"
    rm "$TMP/snaps/s1.xml"
    exec {held}<&-
    wait "$pid" || rc=$?
    [ "$rc" != 0 ] || fail "reset went on: $(cat "$TMP/reset.log")"
    assert_contains "$(cat "$TMP/reset.log")" "No snapshot \"s1\""
    assert_not_contains "$(cat "$TMP/calls")" "destroy"
    assert_not_contains "$(cat "$TMP/calls")" "snapshot-revert"
}

# stop against a start of the same VM: stop finds it shut off, waits for the shares lock
# that the start holds, and once it has it, leaves the virtiofsd of the VM that runs
# again (eighth review)
test_stop_leaves_the_shares_of_a_vm_started_meanwhile() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    shares_start
    shares_unlock
    local f=$DEVVM_POOL_DIR/shares.lock held pid vfs
    vfs=$(share_pid "$(share_socket devvm-ws)")
    exec {held}< "$f"
    flock "$held"
    ( exec {held}<&-; cmd_stop > "$TMP/stop.log" 2>&1 ) &
    pid=$!
    sleep 0.5
    assert_contains "$(cat "$TMP/stop.log")" "Waiting for another devvm that starts or stops shared folders"
    echo running > "$TMP/state"   # as the start holding the lock does
    exec {held}<&-
    wait "$pid" || fail "stop failed: $(cat "$TMP/stop.log")"
    [ -S "$(share_socket devvm-ws)" ] || fail "stop removed the socket of the VM started meanwhile"
    alive "$vfs" || fail "stop ended the virtiofsd of the VM started meanwhile"
}

# create's restart (stop, then start in the same devvm): stop gives the shares lock up
# again, so that start waits for the snapshots lock holding nothing; a start that finds
# the VM running gives both up (seventh review)
test_the_restart_in_create_keeps_the_lock_order() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    shares_start
    shares_unlock
    local f=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots.lock held pid
    IMAGE_FAMILY=el
    vm_ssh() { echo yes; }
    touch "$f"
    exec {held}< "$f"
    flock "$held"
    ( exec {held}<&-; image_restart_if_needed > "$TMP/restart.log" 2>&1 ) &
    pid=$!
    sleep 1
    assert_contains "$(cat "$TMP/restart.log")" "Waiting for another devvm that works on the snapshots of $DEVVM_VM_NAME"
    flock -n "$DEVVM_POOL_DIR/shares.lock" true || fail "the restart holds the shares lock while it waits for the snapshots lock"
    exec {held}<&-
    wait "$pid" || fail "the restart failed: $(cat "$TMP/restart.log")"
    # Already running: both locks given up
    cmd_start > "$TMP/start.log" 2>&1   # here, not in a subshell, which would end with its locks
    assert_contains "$(cat "$TMP/start.log")" "is already running"
    flock -n "$f" true || fail "start holds the snapshots lock after \"already running\""
    flock -n "$DEVVM_POOL_DIR/shares.lock" true || fail "start holds the shares lock after \"already running\""
}

# Without a list, the way back comes in the order saved, with the names as libvirt has
# them (sixth review)
test_the_way_back_without_a_list_is_in_order_with_libvirts_names() {
    . "$DEVVM"
    stub_vm "shut off"
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before n out
    mkdir -p "$dir"
    for n in 1 2 10; do
        printf '<domainsnapshot>\n  <name>s%s&amp;&lt;x</name>\n</domainsnapshot>\n' "$n" > "$dir/$n.xml"
        cp "$dir/$n.xml" "$dir/$n.new.xml"
    done
    out=$(shares_fix_way_back "$dir" 2>&1)
    assert_eq "$(grep -o -- '--xmlfile [^ ]*' <<< "$out" | sed 's|.*/||' | paste -sd ' ')" "1.xml 2.xml 10.xml" "the order"
    assert_contains "$out" "# $(printf %q 's10&<x')"
}

# Under reset the words say reset; a save cut short (no list) is begun anew; destroy
# removes the folder
test_reset_wording_a_folder_without_list_and_destroy() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running old
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    virsh() {
        if [ "$1" = snapshot-create ] && grep -q '<name>s1</name>' "$4"; then echo "error: stub refusal" >&2; return 1; fi
        stub_virsh "$@"
    }
    # A refusal under reset: reset's words, and the VM is said to be left off
    assert_fails cmd_reset -y clean
    assert_contains "$(cat "$TMP/out")" "Cannot reset $DEVVM_VM_NAME: libvirt refused snapshot \"s1\""
    assert_contains "$(cat "$TMP/out")" "$DEVVM_VM_NAME is left off and not reverted."
    assert_not_contains "$(cat "$TMP/out")" "Cannot start"
    assert_eq "$(cat "$TMP/state")" "shut off" "the VM's state"
    # A folder without a list, as an earlier devvm left one after removing metadata:
    # never removed by devvm; start refuses with the names read from the files
    rm "$dir/list"
    unset -f virsh
    eval "$(declare -f stub_virsh | sed 's/^stub_virsh ()/virsh ()/')"
    assert_fails cmd_start
    assert_contains "$(cat "$TMP/out")" "$dir holds snapshots saved by devvm, but not the list"
    assert_contains "$(cat "$TMP/out")" "--xmlfile $dir/2.xml --redefine   # s1"
    assert_contains "$(cat "$TMP/out")" "then remove the folder (rm -r $dir) and run the command again."
    [ -e "$dir/1.xml" ] || fail "devvm removed the folder without a list"
    assert_not_contains "$(cat "$TMP/calls")" "start $DEVVM_VM_NAME"
    # destroy removes it
    vm_is_agent_machine() { return 1; }
    cmd_destroy -y > /dev/null
    [ ! -e "$dir" ] || fail "destroy left the folder"
}

# Printed commands are quoted for a shell: a pool path with a space
test_the_way_back_is_quoted() {
    mkdir "$TMP/my pool"
    . "$DEVVM"
    fake_virtiofsd
    DEVVM_POOL_DIR="$TMP/my pool"
    stub_vm "shut off" old
    mkdir -p "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before"
    printf '1\t1\tmy snap\n' > "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before/list"
    out=$(shares_fix_way_back "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before" 2>&1)
    assert_contains "$out" "--xmlfile $(printf %q "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before/1.xml") --redefine --current   # my\\ snap"
}

# A mixed definition (one share served by devvm, one by libvirt): the switch keeps the mode
# of devvm's own in the shares file, written through a new file
test_the_switch_of_a_mixed_definition_keeps_the_shares_file() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    echo "devvm-m9 ro /elsewhere" > "$(shares_file)"
    out=$(shares_fix start 2>&1) || fail "the switch failed: $out"
    assert_eq "$(sort "$(shares_file)")" "devvm-m1 ro $TMP/data
devvm-m9 ro /elsewhere
devvm-ws rw $TMP/repo" "the shares file"
    [ ! -e "$(shares_file).new" ] || fail "the new file is left"
    [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-work" ] || fail "the work files are left"
    [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before" ] || fail "the saved snapshots are left"
}

# reset checks the pool and AppArmor before it discards a saved state; create removes the
# folders of an earlier VM of the name; destroy asks before it waits for the lock
test_reset_checks_before_discarding_and_create_clears_stale_folders() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    has_managed_save() { return 0; }
    chmod 0777 "$DEVVM_POOL_DIR"
    assert_fails cmd_reset -y clean
    assert_not_contains "$(cat "$TMP/calls")" "managedsave-remove"
    chmod 0751 "$DEVVM_POOL_DIR"
    # destroy: no answer, no lock file made
    vm_is_agent_machine() { return 1; }
    assert_fails cmd_destroy < /dev/null
    [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots.lock" ] || fail "destroy locked before its question"
    # create: the folders of a VM of this name removed outside devvm
    mkdir -p "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before" "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-work"
    stub_create_with_shares
    out=$(cmd_create --no-wait 2>&1) || fail "create failed: $out"
    assert_contains "$out" "Removed $DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before: left by an earlier VM $DEVVM_VM_NAME, which no longer exists."
    [ ! -e "$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-work" ] || fail "the work folder is left"
}

# create keeps the folders where it does not go on, and where libvirt could not say
# whether the VM exists (sixth review, E)
test_create_keeps_the_folders_where_it_stops_or_libvirt_cannot_tell() {
    . "$DEVVM"
    local dir=$DEVVM_POOL_DIR/$DEVVM_VM_NAME.snapshots-before
    mkdir -p "$dir"
    stub_create_with_shares
    local key=$DEVVM_SSH_PUBKEY_FILE
    DEVVM_SSH_PUBKEY_FILE=$TMP/no-key
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "Cannot read $TMP/no-key"
    [ -e "$dir" ] || fail "removed by a create that stopped"
    DEVVM_SSH_PUBKEY_FILE=$key
    eval "$(declare -f virsh | sed 's/^virsh ()/stub_virsh ()/')"
    # virsh says the same for any failed lookup (virshLookupDomainInternal, 11.3.0 and
    # 12.0.0): whether the VM exists comes from the list (seventh review)
    virsh() {
        case $1 in
            dominfo) printf "error: failed to get domain '%s'\n\n" "$2" >&2; return 1 ;;
            list) [ -z "${LIST_FAILS:-}" ] || { echo "error: failed to connect to the hypervisor" >&2; return 1; }
                  printf '%s\n' other ${LISTED:+"$DEVVM_VM_NAME"}; echo ;;
        esac
        stub_virsh "$@"
    }
    LISTED=1
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "VM $DEVVM_VM_NAME already exists"
    LISTED='' LIST_FAILS=1
    out=$(cmd_create --no-wait 2>&1) || fail "create failed: $out"
    [ -e "$dir" ] || fail "removed where libvirt could not say whether the VM exists"
}

# A saved VM made before is restored as it was saved: libvirt's virtiofsd, with the warning
test_a_saved_vm_made_before_is_not_switched() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off" old
    vm_state() { echo saved; }
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_not_contains "$out" "from now on"
    assert_contains "$out" "Warning: root in the VM can leave a program in $TMP/repo"
    assert_not_contains "$(cat "$TMP/calls")" define
    assert_contains "$(share_status_lines)" "Share:      $TMP/repo (writable), served by libvirt as root; devvm serves it as you from the next start of the VM while it is off"
}

# A definition devvm did not write: not switched
test_a_binary_with_content_is_not_switched() {
    . "$DEVVM"
    fake_virtiofsd
    local out
    out=$(printf "<filesystem type='mount'>\n<driver type='virtiofs'/>\n<binary path='/x'>\n<cache mode='none'/>\n</binary>\n<source dir='/d'/>\n<target dir='t'/>\n</filesystem>\n" | fs_to_sockets) && fail "switched: $out"
    true
}

# status: never stats a folder through virtiofsd, and says what is wrong
test_status_of_shares_that_are_not_running() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    assert_contains "$(share_status_lines)" "Share:      $TMP/repo (writable), served as you, but its virtiofsd is not running: the VM cannot reach the folder; $PROG stop (where that hangs: virsh destroy $DEVVM_VM_NAME), then $PROG start"
    echo "shut off" > "$TMP/state"
    assert_contains "$(share_status_lines)" "Share:      $TMP/data (read-only), served as you while the VM runs"
    # A stopped virtiofsd: the VM's access waits
    shares_start
    local pid
    pid=$(share_pid "$(share_socket devvm-ws)")
    kill -STOP "$pid"
    sleep 0.2
    out=$(share_status_lines)
    kill -CONT "$pid"
    assert_contains "$out" "its virtiofsd (pid $pid) is stopped, and the VM waits on the folder: kill -CONT -- -$pid"
}

# virtiofsd's sandboxed child serves and holds the lock too: stopped, status names it;
# killed parent, the child still counts; shares_stop ends both (review, finding 1)
test_the_child_that_serves_is_watched_and_ended_too() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    shares_start
    local sock pid child
    sock=$(share_socket devvm-ws)
    pid=$(share_pid "$sock")
    child=$(pgrep -P "$pid") || fail "no child of $pid"
    kill -STOP "$child"
    sleep 0.2
    assert_contains "$(share_status_lines)" "its virtiofsd (pid $child) is stopped, and the VM waits on the folder: kill -CONT -- -$pid"
    kill -TERM "$pid"
    sleep 0.3
    share_pid "$sock" > /dev/null || fail "the stopped child holds the lock, but does not count"
    shares_stop
    if alive "$child"; then fail "the stopped child $child is left"; fi
    [ ! -e "$(share_dir)" ] || fail "left: $(ls "$(share_dir)")"
}

# A second start of the same VM waits for the first, then finds it running, and leaves its
# virtiofsd alone (review, finding 3)
test_a_second_start_waits_and_leaves_the_first_ones_virtiofsd() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    local f=$DEVVM_POOL_DIR/shares.lock pid
    touch "$f"
    exec {held}< "$f"
    flock "$held"
    # Without the test's copy of the lock, which would hold it for the second start too
    ( exec {held}<&-; cmd_start > "$TMP/second.log" 2>&1 ) &
    local second=$!
    sleep 0.5
    assert_contains "$(cat "$TMP/second.log")" "Waiting for another devvm that starts or stops shared folders"
    # The first start, meanwhile, which holds the lock
    SHARES_LOCK_FD=$held
    shares_start
    pid=$(share_pid "$(share_socket devvm-ws)")
    echo running > "$TMP/state"
    shares_unlock
    wait "$second" || fail "the second start failed: $(cat "$TMP/second.log")"
    assert_contains "$(cat "$TMP/second.log")" "is already running"
    alive "$pid" || fail "the second start ended the first one's virtiofsd"
}

# reset with a pool that cannot hold the sockets refuses before it stops the VM (review,
# finding 5)
test_reset_with_an_unusable_pool_leaves_the_vm_running() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    chmod 0777 "$DEVVM_POOL_DIR"
    assert_fails cmd_reset -y
    assert_contains "$(cat "$TMP/out")" "other users can write to the pool"
    assert_eq "$(cat "$TMP/state")" running "the VM's state"
    assert_not_contains "$(cat "$TMP/calls")" destroy
}

# create_cleanup ends the shares also on the early return of an agent machine's branch
# (review, finding 4; an agent machine shares no folder today)
test_create_cleanup_ends_the_shares_first() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm "shut off"
    shares_start
    virsh() { return 1; }   # no VM
    remove_unmarked_vm() { :; }
    CREATE_SHARES=1 MARK_PENDING=1 CREATE_DEFINED=1
    create_cleanup
    [ ! -e "$(shares_file)" ] || fail "the shares file is left"
    [ ! -e "$(share_dir)" ] || fail "left: $(ls "$(share_dir)")"
}

test_destroy_ends_the_shares_and_removes_the_shares_file() {
    . "$DEVVM"
    fake_virtiofsd
    stub_vm running
    vm_is_agent_machine() { return 1; }
    shares_start
    local pid
    pid=$(share_pid "$(share_socket devvm-ws)")
    cmd_destroy -y > /dev/null
    if alive "$pid"; then fail "virtiofsd runs after destroy"; fi
    [ ! -e "$(shares_file)" ] || fail "the shares file is left"
    [ ! -e "$(share_dir)" ] || fail "the socket directory is left"
}

# create: the definition names the sockets, the shares file the folders, the virtiofsd
# run before virt-install; no warning
stub_create_with_shares() {
    fake_virtiofsd
    DEVVM_SHARE_WORKSPACE=1
    DEVVM_MOUNTS="source=$TMP/data,target=/data,readonly"
    mkdir -p "$TMP/data"
    image_entry "$DEVVM_IMAGE"
    mkdir -p "$BASE_DIR"
    : > "$BASE_IMAGE"
    # No such VM: as virsh 11.3.0 says it
    virsh() {
        case "$1" in
            dominfo) [ -e "$TMP/defined" ] || { printf "error: failed to get domain '%s'\n\n" "$2" >&2; return 1; } ;;
            net-info) echo "Active:         yes" ;;
        esac
    }
    qemu-img() { qemu_img_info "$@" && return; : > "$DISK"; }
    virt-install() {
        printf '%s\n' "$@" > "$TMP/vi-args"
        [ -S "$(share_socket devvm-ws)" ] || { echo "virtiofsd not listening" >&2; return 1; }
        [ -z "${VI_FAILS:-}" ] || return 1
        : > "$TMP/defined"
    }
    require_ip() { echo 192.0.2.1; }
}
test_create_serves_the_shares_as_the_user() {
    . "$DEVVM"
    stub_create_with_shares
    out=$(cmd_create --no-wait 2>&1) || fail "create failed: $out"
    assert_contains "$out" "  shares $TMP/data at /data, read-only
  serves them as you (virtiofsd 1.13.2, 2 processes)"
    assert_not_contains "$out" "Warning"
    assert_contains "$(cat "$TMP/vi-args")" "type=mount,driver.type=virtiofs,source.socket=$(share_socket devvm-ws),target.dir=devvm-ws"
    # No readonly in the definition (libvirt 12.0.0 refuses it); virtiofsd --readonly
    assert_contains "$(cat "$TMP/vi-args")" "source.socket=$(share_socket devvm-m1),target.dir=devvm-m1
"
    assert_not_contains "$(cat "$TMP/vi-args")" "readonly"
    assert_contains "$(cat "$TMP/vfs-args")" "--shared-dir $TMP/data --translate-uid"
    assert_contains "$(grep -- "--shared-dir $TMP/data " "$TMP/vfs-args")" " --readonly"
    assert_not_contains "$(cat "$TMP/vi-args")" "source.dir"
    assert_eq "$(cat "$(shares_file)")" "devvm-ws rw $TMP/repo
devvm-m1 ro $TMP/data"
}

test_a_failed_create_leaves_no_virtiofsd_and_no_shares_file() {
    . "$DEVVM"
    stub_create_with_shares
    VI_FAILS=1
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "virt-install failed"
    [ ! -e "$(shares_file)" ] || fail "the shares file is left"
    [ ! -e "$(share_dir)" ] || fail "left: $(ls "$(share_dir)")"
    [ -z "$(pgrep -f "^/usr/bin/python3 -I $TMP/bin/virtiofsd")" ] || fail "a virtiofsd is left"
}

run_tests
