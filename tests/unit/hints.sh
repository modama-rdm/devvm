#!/bin/bash
# What a first user who follows only devvm's output needs, from the hallway test of
# 2026-11-07: ssh CMD runs where a login starts, and messages name the next step.
# libvirt and SSH are replaced by stubs.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# ssh runs its command string in a local shell, as sshd would; the profile script that
# create writes into the VM moves to $TMP/ws
stub_ssh() {
    require_vm() { :; }
    require_ip() { echo 192.0.2.1; }   # for the check of the arguments, ssh -G
    vm_ssh() { printf '%s\n' "$*" > "$TMP/ssh-args"; (cd "$HOME" && bash -c "$*"); }
    mkdir -p "$TMP/ws"
    WS_PROFILE=$TMP/profile.sh
    ws_profile_line "$TMP/ws" > "$WS_PROFILE"
}

# Rocky's /etc/bashrc sources /etc/profile.d for every shell, also a command over ssh: such
# a command stays in the home folder (devvm cp's relative paths); a login moves
test_a_command_that_sources_the_profile_stays_home() {
    . "$DEVVM"
    stub_ssh
    assert_eq "$(cd "$HOME" && bash -c ". $WS_PROFILE; pwd")" "$HOME"
    assert_eq "$(cd "$HOME" && bash -ic ". $WS_PROFILE; pwd" 2> /dev/null)" "$TMP/ws"
    assert_eq "$(cmd_ssh pwd)" "$TMP/ws"
}

test_ssh_command_runs_in_the_workspace() {
    . "$DEVVM"
    stub_ssh
    assert_eq "$(cmd_ssh pwd)" "$TMP/ws"
    assert_eq "$(cmd_ssh 'echo "a  b"; exit 3' || echo "rc=$?")" "a  b
rc=3" "quoting and exit status"
}

test_ssh_command_without_the_profile_script_stays_home() {
    . "$DEVVM"
    stub_ssh
    rm "$WS_PROFILE"
    assert_eq "$(cmd_ssh pwd)" "$HOME"
}

test_ssh_options_go_to_ssh_unchanged() {
    . "$DEVVM"
    stub_ssh
    vm_ssh() { echo "$#"; printf "[%s]" "$@"; }
    assert_eq "$(cmd_ssh -L 8080:localhost:8080)" "2
[-L][8080:localhost:8080]"
    assert_eq "$(cmd_ssh)" "0
[]"
}

test_test_without_config_points_to_init() {
    . "$DEVVM"
    require_vm() { :; }
    assert_fails cmd_test
    assert_contains "$(cat "$TMP/out")" "run $PROG init, then set DEVVM_TEST_COMMAND in "
    mkdir -p "$PROJECT_DIR"
    touch "$PROJECT_DIR/config.env"
    assert_fails cmd_test
    assert_contains "$(cat "$TMP/out")" "set DEVVM_TEST_COMMAND in $PROJECT_DIR/config.env, see README"
}

# ls lists every machine on the host, an agent machine named outside this project's prefix
# too; -a is still taken and changes nothing (round 141 of Werkstatt's record, item 399)
test_ls_lists_every_machine_with_or_without_a() {
    . "$DEVVM"
    VMS=$(printf '%s\n' kontor "$DEVVM_VM_NAME")
    virsh() { [ "$1 ${2:-}" != "list --all" ] || echo "$VMS"; }
    vm_state() { echo "shut off"; }
    vm_ip() { :; }
    local plain all
    plain=$(cmd_ls 2>&1)
    all=$(cmd_ls -a 2>&1)
    assert_contains "$plain" "kontor"
    assert_contains "$plain" "* $DEVVM_VM_NAME"
    assert_eq "$plain" "$all" "ls and ls -a"
}

# A name longer than the column keeps the columns in line (uellue-bot/devvm#30)
test_ls_widens_the_name_column_for_a_long_name() {
    . "$DEVVM"
    VMS=$(printf '%s\n' a-machine-with-a-name-of-forty-letters "$DEVVM_VM_NAME")
    virsh() { [ "$1 ${2:-}" != "list --all" ] || echo "$VMS"; }
    vm_state() { echo "shut off"; }
    vm_ip() { :; }
    local out col
    out=$(cmd_ls 2> /dev/null)
    # BACKEND starts in the same column in the header and in every row
    col=$(head -n 1 <<< "$out" | grep -bo BACKEND | cut -d: -f1)
    while IFS= read -r line; do
        assert_eq "$(grep -bo libvirt <<< "$line" | head -n 1 | cut -d: -f1)" "$col" "column of: $line"
    done < <(tail -n +2 <<< "$out")
}

# The checkout without a machine of its default name: ls and "No VM" say how to reach a
# listed machine by its name (uellue-bot/devvm#30, modama-rdm/devvm#23)
test_no_vm_for_the_checkout_names_how_to_reach_another() {
    . "$DEVVM"
    VMS=other-branch-vm
    virsh() { [ "$1 ${2:-}" != "list --all" ] || echo "$VMS"; return 0; }
    vm_state() { echo "shut off"; }
    vm_ip() { :; }
    vm_exists() { [ "${1:-$DEVVM_VM_NAME}" = other-branch-vm ]; }
    assert_contains "$(cmd_ls 2>&1)" "a machine listed above: $PROG -n NAME COMMAND"
    VM_NAME_FROM=branch
    assert_fails require_vm
    assert_contains "$(cat "$TMP/out")" "$PROG -n NAME COMMAND"
}

test_ls_says_when_this_checkout_has_no_vm() {
    . "$DEVVM"
    VMS=other-vm
    virsh() {
        case "$1 ${2:-}" in
            "list --all") echo "$VMS" ;;
            "dominfo $VMS") ;;
            dominfo*) return 1 ;;
        esac
    }
    vm_state() { echo "shut off"; }
    vm_ip() { :; }
    assert_contains "$(cmd_ls -a 2>&1)" "No VM $DEVVM_VM_NAME for this checkout yet: $PROG create"
    VMS=$DEVVM_VM_NAME
    assert_not_contains "$(cmd_ls 2>&1)" "No VM"
}

# libvirt installed but not running: on Rocky the install enables its sockets for the next
# boot only. ls printed its header and libvirt's raw error and exited 0 (hallway test of
# 2026-12-12, bug 4); it names the command that starts libvirt and fails.
NOT_RUNNING="error: failed to connect to the hypervisor
error: Failed to connect socket to '/var/run/libvirt/virtqemud-sock': No such file or directory"

test_ls_names_how_to_start_libvirt_that_is_not_running() {
    . "$DEVVM"
    OS_RELEASE=$TMP/os-release
    printf 'ID="rocky"\nID_LIKE="rhel centos fedora"\n' > "$OS_RELEASE"
    virsh() { echo "$NOT_RUNNING" >&2; return 1; }
    assert_fails cmd_ls -a
    assert_contains "$(cat "$TMP/out")" "libvirt is installed but not running"
    assert_contains "$(cat "$TMP/out")" "    sudo systemctl start virtqemud.socket virtnetworkd.socket virtstoraged.socket"
    assert_not_contains "$(cat "$TMP/out")" "STATE"
    printf 'ID=ubuntu\nID_LIKE=debian\n' > "$OS_RELEASE"
    assert_fails cmd_ls -a
    assert_contains "$(cat "$TMP/out")" "    sudo systemctl start libvirtd"
}

test_a_command_on_a_vm_names_how_to_start_libvirt() {
    . "$DEVVM"
    OS_RELEASE=$TMP/os-release
    printf 'ID="rocky"\nID_LIKE="rhel centos fedora"\n' > "$OS_RELEASE"
    virsh() { echo "$NOT_RUNNING" >&2; return 1; }
    assert_fails vm_mark vm qemu:///system
    assert_contains "$(cat "$TMP/out")" "sudo systemctl start virtqemud.socket"
    assert_not_contains "$(cat "$TMP/out")" "agent machine"
    # Another failure keeps libvirt's words
    virsh() { echo "error: authentication unavailable" >&2; return 1; }
    assert_fails vm_mark vm qemu:///system
    assert_contains "$(cat "$TMP/out")" "authentication unavailable"
    assert_not_contains "$(cat "$TMP/out")" "systemctl"
}

test_ls_lists_what_libvirt_says() {
    . "$DEVVM"
    virsh() { case "$1 ${2:-}" in "list --all") printf 'b\na\n' ;; esac; }
    vm_state() { echo "shut off"; }
    vm_ip() { :; }
    out=$(cmd_ls -a 2> /dev/null)
    assert_eq "$(awk 'NR > 1 {print $1}' <<< "$out" | paste -sd ' ')" "a b"
}

test_confirm_without_a_terminal() {
    . "$DEVVM"
    assert_fails confirm "Destroy x?" "use destroy -y" < /dev/null
    assert_eq "$(cat "$TMP/out")" "Destroy x? (no terminal to confirm; use destroy -y)"
}

# uellue-bot/devvm#17 (field test of 2026-12-07): on a fresh Debian the hint to join the
# group libvirt came before libvirt was installed, and usermod failed. A folder of
# stand-in tools is the system's PATH; getent and id answer as on that Debian.
stub_system() {   # TOOLS that are installed
    local t
    mkdir -p "$TMP/sys"
    for t in "$@"; do printf '#!/bin/sh\n' > "$TMP/sys/$t"; chmod +x "$TMP/sys/$t"; done
    SYSTEM_PATH=$TMP/sys
    # A Debian host, whatever runs the tests (CI runs them on several families)
    OS_RELEASE=$TMP/os-release
    echo ID=debian > "$OS_RELEASE"
    in_libvirt_group() { return 1; }
    id() { echo "$USER_NAME users"; }
}

test_missing_packages_are_named_before_the_group() {
    . "$DEVVM"
    stub_system virt-install
    getent() { return 2; }   # no group libvirt: libvirt-daemon-system is not installed
    local out install group
    out=$(prerequisites_hint 2>&1)
    assert_contains "$out" "virsh"
    assert_contains "$out" "qemu-img"
    assert_contains "$out" "the group libvirt"
    assert_contains "$out" "setfacl"   # the package acl, for the sockets of the shares (N10)
    assert_contains "$out" "(missing: virsh, qemu-img, setfacl, the group libvirt)"
    # qemu-img is in qemu-utils, which qemu-system-x86 only recommends (review of the field-test fixes)
    assert_contains "$out" "    sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst virtiofsd acl"
    assert_contains "$out" "sudo usermod -aG libvirt $USER_NAME"
    # The install first, the group after it
    install=$(grep -n "apt install" <<< "$out" | cut -d: -f1)
    group=$(grep -n "usermod" <<< "$out" | cut -d: -f1)
    [ "$install" -lt "$group" ] || fail "the group before the install: $out"
}

# E80 (Werkstatt's change "distros", decision 12): the install line of the host's family
test_the_install_line_follows_the_hosts_family() {
    . "$DEVVM"
    stub_system
    getent() { return 2; }
    OS_RELEASE=$TMP/os-release
    local text line
    # The whole line: Ubuntu 22.04's is a prefix of Debian's (review 1 of "distros", finding 4)
    while IFS='|' read -r text line; do
        printf '%b' "$text" > "$OS_RELEASE"
        assert_eq "$(prerequisites_hint 2>&1 | grep -x '    sudo [a-z]* install .*')" "$line" "$text"
    done <<'EOF'
ID=debian\nVERSION_ID="13"\n|    sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst virtiofsd acl
ID=ubuntu\nID_LIKE=debian\nVERSION_ID="24.04"\n|    sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst virtiofsd acl
ID=ubuntu\nID_LIKE=debian\nVERSION_ID="22.04"\n|    sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst acl
ID=ubuntu\nVERSION_ID="22.04"\n|    sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst acl
ID="rocky"\nID_LIKE="rhel centos fedora"\nVERSION_ID="10.3"\n|    sudo dnf install qemu-kvm qemu-img libvirt virt-install virtiofsd acl
ID=arch\n|    sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst virtiofsd acl
EOF
    printf 'ID=arch\n' > "$OS_RELEASE"
    assert_contains "$(prerequisites_hint 2>&1)" "Install them first (on Debian):"
    rm "$OS_RELEASE"
    assert_contains "$(prerequisites_hint 2>&1)" "Install them first (on Debian):"
}

test_with_the_packages_only_the_group_is_named() {
    . "$DEVVM"
    stub_system virsh virt-install qemu-img setfacl
    getent() { echo "libvirt:x:120:"; }
    local out
    out=$(prerequisites_hint 2>&1)
    assert_not_contains "$out" "apt install"
    assert_contains "$out" "sudo usermod -aG libvirt $USER_NAME"
    assert_not_contains "$out" "$PROG setup"
}

test_the_command_names_what_is_missing() {
    # devvm as a command, for a user outside the group libvirt (id answers so)
    mkdir "$TMP/bin"
    cat > "$TMP/bin/id" <<'EOF'
#!/bin/sh
case "$1" in -u) echo 1000 ;; -un) echo dev ;; *) echo dev users ;; esac
EOF
    chmod +x "$TMP/bin/id"
    PATH=$TMP/bin:$PATH assert_fails "$DEVVM" ls
    # Sourced without arguments: with one, devvm checks its prerequisites, which stops it
    # where they are missing and leaves the answer empty
    if [ -n "$(DEVVM=$DEVVM bash -c '. "$DEVVM"; missing_packages')" ]; then
        # The host's own install command (apt or dnf)
        assert_contains "$(head -n 3 "$TMP/out")" " install qemu"
    else
        assert_not_contains "$(cat "$TMP/out")" " install qemu"
    fi
    assert_contains "$(cat "$TMP/out")" "sudo usermod -aG libvirt dev"
}

test_without_site_settings_setup_is_the_last_step() {
    . "$DEVVM"
    stub_system
    getent() { return 2; }
    rm "$SITE_ENV"
    local out
    out=$(prerequisites_hint 2>&1)
    assert_contains "$(tail -n 1 <<< "$out")" "$PROG setup"
}

test_nothing_missing_is_said_by_nothing() {
    . "$DEVVM"
    stub_system virsh virt-install qemu-img setfacl
    getent() { echo "libvirt:x:120:"; }
    in_libvirt_group() { return 0; }
    if prerequisites_missing; then fail "nothing is missing"; fi
    assert_eq "$(prerequisites_hint 2>&1)" ""
}

run_tests
