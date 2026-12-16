#!/bin/bash
# The SSH options devvm sets itself: no agent, no X11, no local command, whatever the
# user's SSH configuration says, and `devvm ssh` refuses arguments that switch them on
# (uellue-bot/devvm#4). The real `ssh -G` is used (it prints the resolved configuration
# and connects nowhere); the connection itself is a stub.
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# ssh reads ~/.ssh/config of the user database's home, not $HOME: tests give a file
# with -F, which also stands for the user's configuration
forwarding_config() {
    cat > "$TMP/ssh_config" <<EOF
Host *
    ForwardAgent yes
    ForwardX11 yes
    PermitLocalCommand yes
    LocalCommand touch $TMP/local-command-ran
EOF
}

# Call after sourcing devvm, which sets PATH. A stub ssh stands in for the connection and
# records its arguments in $TMP/connected; its -G is the real ssh's (the probe), unless
# STUB_G is set: then -G prints that, e.g. a configuration real ssh cannot give.
stub_connection() {
    require_vm() { :; }
    require_ip() { echo 192.0.2.1; }
    write_known_hosts() { :; }
    # libvirt, asked whether the VM is an agent machine: it lists the VM, without a mark
    virsh() {
        [ "$1" != -c ] || shift 2   # the libvirt that devvm names
        case $1 in
            list) echo "$DEVVM_VM_NAME" ;;
            metadata) echo "error: metadata not found: Requested metadata element is not present" >&2; return 1 ;;
        esac
    }
    mkdir -p "$TMP/bin"
    cat > "$TMP/bin/ssh" <<'EOF'
#!/bin/bash
for a; do
    if [ "$a" = -G ]; then
        if [ -n "${STUB_G:-}" ]; then printf '%s\n' "$STUB_G"; exit 0; fi
        exec /usr/bin/ssh "$@"
    fi
done
printf '[%s]' "$@" > "$TMP/connected"
echo connected
EOF
    chmod +x "$TMP/bin/ssh"
    export TMP
    PATH=$TMP/bin:$PATH
}

# devvm sourced with an argument starts as a command: it checks its prerequisites
# (functions count for command -v) and reads the mark of the VM while it is sourced. The
# GitHub runner has no libvirt, and the host's libvirt is not asked: exported stubs, with
# the virsh of stub_connection. Call after stub_connection.
stub_command_start() {
    virt-install() { :; }
    qemu-img() { :; }
    setfacl() { :; }   # a prerequisite (N7), as the two above
    getent() { if [ "$*" = "group libvirt" ]; then echo "libvirt:x:120:"; else command getent "$@"; fi; }
    id() { if [ "${1:-}" = -nG ]; then echo "users libvirt"; else command id "$@"; fi; }
    export -f virsh virt-install qemu-img setfacl getent id
}

# The user's configuration reaches every connection of this run, as ~/.ssh/config does
use_config() {   # FILE
    SSH_OPTS="-F $1 $SSH_OPTS"
}

set_site() {   # LINE: appended to site.env before devvm is read
    echo "$1" >> "$HOME/.config/devvm/site.env"
}

test_the_three_options_hold_against_the_users_configuration() {
    . "$DEVVM"
    forwarding_config
    # shellcheck disable=SC2086
    out=$(ssh -F "$TMP/ssh_config" $SSH_OPTS -G x)
    assert_contains "$out" "forwardagent no"
    assert_contains "$out" "forwardx11 no"
    assert_contains "$out" "permitlocalcommand no"
}

# Connection sharing in the user's configuration: a connection of devvm's neither becomes
# the shared master nor goes through one, so that create's wait for cloud-init does not
# outlive a `devvm ssh ... tail -f` in another terminal [uellue-bot/devvm#38]
test_no_connection_shares_a_master_of_the_users_configuration() {
    . "$DEVVM"
    printf 'Host *\n    ControlMaster auto\n    ControlPath %s/cm-%%C\n    ControlPersist no\n' "$TMP" > "$TMP/ssh_config"
    # shellcheck disable=SC2086
    out=$(ssh -F "$TMP/ssh_config" $SSH_OPTS -G x 2> /dev/null)
    assert_contains "$out" "controlmaster false"
    assert_not_contains "$out" "controlpath "
    stub_connection
    vm_ssh true > /dev/null
    assert_contains "$(cat "$TMP/connected")" "[-o][ControlMaster=no][-o][ControlPath=none]"
}

test_the_three_options_come_first_among_the_options() {
    . "$DEVVM"
    assert_eq "${SSH_OPTS%% -o UserKnownHostsFile*}" "-o ForwardAgent=no -o ForwardX11=no -o PermitLocalCommand=no"
}

test_git_gets_the_same_options() {
    . "$DEVVM"
    stub_connection
    # shellcheck disable=SC2016  # the stub's own variable
    printf '#!/bin/sh\necho "$GIT_SSH_COMMAND"\n' > "$TMP/bin/git"
    chmod +x "$TMP/bin/git"
    require_repo() { :; }
    out=$(vm_git fetch)
    assert_eq "${out#ssh }" "$SSH_OPTS"
    assert_contains "$out" "ssh -o ForwardAgent=no -o ForwardX11=no -o PermitLocalCommand=no "
}

test_x11_is_refused() {
    . "$DEVVM"
    stub_connection
    local flag
    for flag in -X -Y -tX; do
        assert_fails cmd_ssh "$flag" true
        assert_contains "$(cat "$TMP/out")" "X11 forwarding"
        [ ! -e "$TMP/connected" ] || fail "connected with $flag"
    done
}

test_a_local_command_of_the_configuration_is_switched_off() {
    . "$DEVVM"
    stub_connection
    forwarding_config
    # no flag of ssh switches PermitLocalCommand on, so the check of cmd_ssh only
    # sees it off, also against -o
    assert_eq "$(cmd_ssh -F "$TMP/ssh_config" -o PermitLocalCommand=yes true)" connected
}

test_the_users_configuration_does_not_forward_through_devvm_ssh() {
    . "$DEVVM"
    stub_connection
    forwarding_config
    assert_eq "$(cmd_ssh -F "$TMP/ssh_config" -o ForwardAgent=yes true)" connected
    assert_eq "$(cmd_ssh -F "$TMP/ssh_config" -L 8080:localhost:8080)" connected
    assert_contains "$(cat "$TMP/connected")" "[-L][8080:localhost:8080]"
}

# Item 1 of the review: ForwardAgent takes a path or a variable name, and such a value
# in the configuration beats -o ForwardAgent=no (tried with OpenSSH 10.0p2), so every
# connection is probed, not only those of devvm ssh with arguments
agent_path_config() {
    printf 'Host *\n    ForwardAgent %s\n' "$1" > "$TMP/ssh_config"
    use_config "$TMP/ssh_config"
}

test_an_agent_path_in_the_configuration_is_refused_on_every_connection() {
    . "$DEVVM"
    stub_connection
    require_repo() { :; }
    printf '#!/bin/sh\necho git-ran\n' > "$TMP/bin/git"
    chmod +x "$TMP/bin/git"
    local value
    # shellcheck disable=SC2016  # a variable name for ssh, not for this shell
    for value in '$SSH_AUTH_SOCK' /tmp/agent.sock; do
        agent_path_config "$value"
        rm -f "$TMP/connected"
        assert_fails cmd_ssh
        assert_contains "$(cat "$TMP/out")" "ForwardAgent $value"
        assert_fails cmd_ssh true
        assert_fails vm_ssh -o ConnectTimeout=5 -o BatchMode=yes true
        assert_fails vm_git fetch
        assert_not_contains "$(cat "$TMP/out")" git-ran
        [ ! -e "$TMP/connected" ] || fail "connected with ForwardAgent $value"
    done
}

test_an_agent_path_for_the_command_git_runs_is_refused() {
    . "$DEVVM"
    stub_connection
    require_repo() { :; }
    printf '#!/bin/sh\necho git-ran\n' > "$TMP/bin/git"
    chmod +x "$TMP/bin/git"
    printf 'Match command "git-*"\n    ForwardAgent /tmp/agent.sock\n' > "$TMP/ssh_config"
    ssh -F "$TMP/ssh_config" -G x > /dev/null 2>&1 || skip "this ssh has no Match command (OpenSSH 9.6 has not)"
    use_config "$TMP/ssh_config"
    local sub
    for sub in fetch push; do
        assert_fails vm_git "$sub"
        assert_contains "$(cat "$TMP/out")" "ForwardAgent /tmp/agent.sock"
    done
}

test_an_agent_path_is_refused_also_where_dash_a_is_allowed() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    . "$DEVVM"
    stub_connection
    agent_path_config /tmp/agent.sock
    assert_fails cmd_ssh true
    assert_contains "$(cat "$TMP/out")" "ForwardAgent /tmp/agent.sock"
}

test_a_connection_is_probed_once_per_run_of_the_same_arguments() {
    . "$DEVVM"
    stub_connection
    mkdir -p "$TMP/bin"
    cat > "$TMP/bin/ssh" <<'EOF'
#!/bin/bash
case " $* " in *" -G "*) echo probe >> "$TMP/probes"; printf 'forwardagent no\nforwardx11 no\npermitlocalcommand no\n' ;; *) echo connected ;; esac
EOF
    local i
    for i in 1 2 3; do vm_ssh -o ConnectTimeout=5 true > /dev/null; done
    assert_eq "$(wc -l < "$TMP/probes")" 1 "probes of ssh -G"
}

# An answer holds for the arguments it was asked with, not for the address alone
test_different_arguments_for_one_address_are_probed_each() {
    . "$DEVVM"
    stub_connection
    cat > "$TMP/bin/ssh" <<'EOF'
#!/bin/bash
case " $* " in *" -G "*) echo probe >> "$TMP/probes"; printf 'forwardagent no\nforwardx11 no\npermitlocalcommand no\n' ;; *) echo connected ;; esac
EOF
    vm_ssh -o ConnectTimeout=5 true > /dev/null
    vm_ssh -L 8080:localhost:8080 true > /dev/null
    assert_eq "$(wc -l < "$TMP/probes")" 2 "probes of ssh -G"
}

test_dash_a_is_refused_by_default_and_the_message_says_how_to_allow_it() {
    . "$DEVVM"
    stub_connection
    local args
    for args in "-A true" "-tA true" "-F /dev/null -A"; do
        # shellcheck disable=SC2086
        assert_fails cmd_ssh $args
        out=$(cat "$TMP/out")
        assert_contains "$out" "ssh -A is refused"
        assert_contains "$out" "DEVVM_SSH_FORWARD_AGENT=1"
        assert_contains "$out" "$SITE_ENV"
        assert_contains "$out" "every process in the VM can use your keys"
        [ ! -e "$TMP/connected" ] || fail "connected with $args"
    done
}

test_dash_a_is_allowed_by_site_env_and_warns() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    . "$DEVVM"
    stub_connection
    out=$(cmd_ssh -A true 2>&1)
    assert_contains "$out" "every process in the VM can use your keys"
    assert_contains "$out" connected
    assert_eq "$(grep -c warning <<< "$out")" 1 "one line of warning"
    out=$(cmd_ssh -tA true 2>&1)
    assert_contains "$out" connected
}

test_site_env_allowing_dash_a_does_not_forward_without_it() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    . "$DEVVM"
    stub_connection
    forwarding_config
    out=$(cmd_ssh -F "$TMP/ssh_config" true 2>&1)
    assert_eq "$out" connected
    assert_not_contains "$out" warning
}

test_x11_stays_refused_where_dash_a_is_allowed() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    . "$DEVVM"
    stub_connection
    assert_fails cmd_ssh -AX true
    assert_contains "$(cat "$TMP/out")" "X11 forwarding"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

test_the_environment_does_not_allow_dash_a() {
    export DEVVM_SSH_FORWARD_AGENT=1
    . "$DEVVM"
    stub_connection
    assert_fails cmd_ssh -A true
    assert_contains "$(cat "$TMP/out")" "ssh -A is refused"
}

# A new run of devvm with the project's file in place, and an environment
fresh_run_dash_a() {   # LINE [EXPECTED]
    local line=$1 expected=${2:-ssh -A is refused}
    set --   # . without arguments passes this function's to devvm
    . "$DEVVM"
    stub_connection
    mkdir -p "$PROJECT_DIR"
    echo "$line" > "$PROJECT_DIR/config.env"
    export TMP
    stub_command_start
    out=$(bash -c '. "$1"; PATH=$TMP/bin:$PATH
        require_vm() { :; }; require_ip() { echo 192.0.2.1; }; write_known_hosts() { :; }
        cmd_ssh -A true' _ "$DEVVM" 2>&1) && fail "allowed: $out"
    assert_contains "$out" "$expected"
}

test_a_project_does_not_allow_dash_a() {
    fresh_run_dash_a "DEVVM_SSH_FORWARD_AGENT=1"
}

test_a_project_cannot_set_what_devvm_remembers_of_the_site() {
    fresh_run_dash_a "site_forward_agent=1; DEVVM_SSH_FORWARD_AGENT=1"
}

test_a_project_cannot_point_devvm_to_a_site_file_of_its_own() {
    echo DEVVM_SSH_FORWARD_AGENT=1 > "$TMP/own-site.env"
    # devvm stops, and bash names the file, the line and the variable
    fresh_run_dash_a "SITE_ENV=$TMP/own-site.env" "config.env: line 1: SITE_ENV: readonly variable"
}

test_the_environment_cannot_set_what_devvm_remembers_of_the_site() {
    export site_forward_agent=1
    fresh_run_dash_a "true"
}

test_dash_a_into_an_agent_machine_is_refused_even_where_it_is_allowed() {
    set_site DEVVM_SSH_FORWARD_AGENT=1
    . "$DEVVM"
    stub_connection
    # libvirt holds the mark of an agent machine for this VM (d7: create --agent --from)
    virsh() {
        [ "$1" != -c ] || shift 2
        case $1 in
            list) echo "$DEVVM_VM_NAME" ;;
            metadata) echo "<agent-machine/>" ;;
        esac
    }
    assert_fails cmd_ssh -A true
    assert_contains "$(cat "$TMP/out")" "$DEVVM_VM_NAME is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

test_without_a_mark_vm_is_no_agent_machine() {
    . "$DEVVM"
    stub_connection   # libvirt lists the VM without a mark; not the host's libvirt
    declare -F vm_is_agent_machine > /dev/null || fail "vm_is_agent_machine is missing"
    ! vm_is_agent_machine "$DEVVM_VM_NAME" || fail "a VM without a mark is an agent machine"
}

test_other_options_pass_unchanged() {
    . "$DEVVM"
    stub_connection
    assert_eq "$(cmd_ssh -L 8080:localhost:8080)" connected
    assert_contains "$(cat "$TMP/connected")" "[-L][8080:localhost:8080]"
}

# Item 3 of the review: mutants no test caught
test_every_connection_carries_the_three_options() {
    . "$DEVVM"
    stub_connection
    vm_ssh true > /dev/null
    assert_contains "$(cat "$TMP/connected")" "[-o][ForwardAgent=no][-o][ForwardX11=no][-o][PermitLocalCommand=no]"
}

test_a_local_command_in_the_probe_is_refused() {
    . "$DEVVM"
    stub_connection
    export STUB_G='forwardagent no
forwardx11 no
permitlocalcommand yes'
    assert_fails vm_ssh true
    assert_contains "$(cat "$TMP/out")" "PermitLocalCommand"
    [ ! -e "$TMP/connected" ] || fail "connected"
}

# Item 4: SSH_PREFIX runs in front of ssh and must not come from the environment
test_ssh_prefix_from_the_environment_is_not_used() {
    export SSH_PREFIX="touch $TMP/prefix-ran;"
    . "$DEVVM"
    [ -z "$SSH_PREFIX" ] || fail "SSH_PREFIX kept: $SSH_PREFIX"
}

test_ssh_prefix_from_a_project_is_not_used() {
    . "$DEVVM"
    mkdir -p "$PROJECT_DIR"
    echo "SSH_PREFIX='touch $TMP/prefix-ran;'" > "$PROJECT_DIR/config.env"
    stub_connection
    stub_command_start
    out=$(bash -c '. "$1"; echo "[$SSH_PREFIX]"' _ "$DEVVM" 2>&1)
    assert_eq "$out" "[]" "SSH_PREFIX after the project's file"
}

# Item 6: what a first user was told
test_the_refusal_of_dash_a_says_what_to_do_instead() {
    . "$DEVVM"
    stub_connection
    assert_fails cmd_ssh -A true
    assert_contains "$(cat "$TMP/out")" "$PROG push and $PROG fetch"
}

test_the_x11_refusal_says_it_once() {
    . "$DEVVM"
    stub_connection
    assert_fails cmd_ssh -X true
    assert_not_contains "$(cat "$TMP/out")" "refused: X11 forwarding is refused"
}

test_options_that_print_something_else_are_told_plainly() {
    . "$DEVVM"
    stub_connection
    local flag
    for flag in -V "-Q cipher"; do
        # shellcheck disable=SC2086
        assert_fails cmd_ssh $flag
        assert_contains "$(cat "$TMP/out")" "takes no such option"
        assert_not_contains "$(cat "$TMP/out")" "X11"
    done
}

test_ip_is_listed_in_the_usage_with_the_columns_of_the_others() {
    out=$(bash "$DEVVM" help 2>&1)
    assert_contains "$out" "  ip                print the VM's IP address"
}

test_a_failing_probe_refuses() {
    . "$DEVVM"
    stub_connection
    assert_fails cmd_ssh --no-such-flag
    [ ! -e "$TMP/connected" ] || fail "connected after a probe that failed"
}

run_tests
