#!/bin/bash
# setup-dev on an agent machine runs the site's enrolment through the interface of rows I1
# to I9 (Werkstatt's changes d7-6-enrolment-interface and d7-devvm-agent-machine,
# uellue-bot/devvm#7). The enrolment is a stand-in: a script in a local Git repository
# that records how it was called and what it could see. The VM is a local shell: what
# devvm sends with vm_ssh runs there, with standard input, and HOME as the VM user's.
# shellcheck disable=SC1090,SC2016,SC2030,SC2031,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

VM=d7vm
UPSTREAM=https://github.com/egg-bot/project

# The stand-in enrolment: bin/enrol records its arguments, user, folder, standard input,
# whether that is a terminal, the DEVVM_* and CLAUDE* variables it sees, and whether it
# can write its own tree; it says "enrolment ran" and prints a control character. egg.sh
# leaves a marker. A second commit makes bin/enrol end with status 7.
make_enrolment() {
    local w=$TMP/enrol
    git_q init -q -b main "$w"
    mkdir "$w/bin"
    cat > "$w/bin/enrol" <<'EOF'
#!/bin/bash
r=$HOME/enrol-record
{
    printf 'arg=[%s]\n' "$@"
    echo "user=$(id -un)"
    echo "pwd=$PWD"
    echo "tty=$([ -t 0 ] && echo yes || echo no)"
    echo "stdin=[$(cat)]"
    env | sed -n 's/^\(DEVVM_[A-Za-z_]*\|CLAUDE_CODE_OAUTH_TOKEN\)=.*/env=\1/p'
} > "$r"
echo "enrolment ran"
printf 'colour \033[31mred\n'
EOF
    printf '#!/bin/sh\ntouch "$HOME/egg-ran"\n' > "$w/egg.sh"
    chmod +x "$w/bin/enrol" "$w/egg.sh"
    echo "not executable" > "$w/README"
    git_q -C "$w" add -A
    git_q -C "$w" commit -q -m one
    COMMIT=$(git -C "$w" rev-parse HEAD)
    echo 'exit 7' >> "$w/bin/enrol"
    git_q -C "$w" commit -q -am seven
    COMMIT7=$(git -C "$w" rev-parse HEAD)
    git_q clone -q --bare "$w" "$TMP/enrol.git"
}

set_site() { printf '%s\n' "$@" >> "$HOME/.config/devvm/site.env"; }

enrol_site() {   # the four lines of a site that names the stand-in; COMMIT by default
    set_site "DEVVM_ENROL_REMOTE=$TMP/enrol.git" "DEVVM_ENROL_COMMIT=${1:-$COMMIT}" \
        DEVVM_ENROL_SCRIPT=bin/enrol "DEVVM_ENROL_PARAMS=$TMP/params"
    printf 'bot_login=egg-bot\nprincipal_login=egg\n' > "$TMP/params"
}

# A VM made with create --from, from the bot's fork, with a stored definition; marked
# as an agent machine unless KIND is "ordinary"
stored_vm() {   # [KIND]
    local d=$TMP/pool/$VM.definition
    mkdir -p "$d/.devvm"
    printf '%s\n' "# test" "remote=$UPSTREAM" "commit=0123456789012345678901234567890123456789" \
        "work=$UPSTREAM" "branch=" "repo=project" "agent=$([ "${1:-}" = ordinary ] && echo 0 || echo 1)" > "$d/source"
    MARK='<agent-machine/>'
    [ "${1:-}" != ordinary ] || MARK=''
    export MARK
}

# devvm sourced for the VM, libvirt and the VM as stubs. Sourced in a function, devvm
# makes the values of the environment local to it: a test of the environment sources
# devvm itself and calls stubs.
load() {
    . "$DEVVM" -n $VM
    stubs
}
stubs() {
    virsh() {
        [ "$1" != -c ] || shift 2   # the libvirt that devvm names
        case $1 in
            list) echo "$VM" ;;
            metadata) if [ -n "$MARK" ]; then echo "$MARK"; else echo "error: metadata not found: Requested metadata element is not present" >&2; return 1; fi ;;
        esac
    }
    require_vm() { :; }
    mkdir -p "$TMP/vmhome"
    ENROL_DIR=$TMP/vm/enrolment
    # Records each connection: the prefix (e.g. timeout), the ssh options, the command
    vm_ssh() {
        local opts=()
        while [ "${1:-}" = -o ]; do opts+=("$1" "$2"); shift 2; done
        printf '%s\n' "prefix=[${SSH_PREFIX:-}] options=[${opts[*]}] $*" >> "$TMP/vm-commands"
        (cd "$TMP/vmhome" && HOME=$TMP/vmhome bash -c "$*")
    }
    vm_run() { echo "vm_run $*" >> "$TMP/vm-commands"; }
    # The test is not root: sudo runs the command as it is, chown does nothing
    sudo() { "$@"; }
    chown() { :; }
    export -f sudo chown
    export TMP
}

token_file() {   # a made-up token of the right form, mode 600
    (umask 077; echo "sk-ant-oat01-MADE-UP-FOR-A-TEST-0000000000000000" > "$TMP/claude-token")
    echo "$TMP/claude-token"
}

# setup-dev as the script runs it, errexit on; output in $TMP/out, status in RC
setup_dev() {
    RC=0
    set +e
    (set -e; cmd_setup_dev "$@") > "$TMP/out" 2>&1 < /dev/null
    RC=$?
    set -e
}
record() { cat "$TMP/vmhome/enrol-record"; }

test_a_stub_enrolment_sees_exactly_the_interface() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev --claude-token-file "$(token_file)"
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    out=$(record)
    # Row I3, the call
    assert_contains "$out" "arg=[--vm]
arg=[$VM]
arg=[--commit]
arg=[$COMMIT]
arg=[--checkout]
arg=[$TMP/vmhome/project]
arg=[--upstream]
arg=[$UPSTREAM]
arg=[--params]
arg=[$ENROL_DIR/params]
arg=[--claude-token-stdin]"
    assert_contains "$out" "user=$(id -un)"
    assert_contains "$out" "pwd=$ENROL_DIR/$COMMIT"
    # Row I4: the token, the one line of standard input, no terminal
    assert_contains "$out" "stdin=[sk-ant-oat01-MADE-UP-FOR-A-TEST-0000000000000000]"
    assert_contains "$out" "tty=no"
    assert_not_contains "$out" "env="
    # Row I2: the tree of the commit, not writable but by its owner; the parameters as given
    cmp "$ENROL_DIR/$COMMIT/bin/enrol" <(git -C "$TMP/enrol.git" show "$COMMIT:bin/enrol") || fail "the tree differs"
    [ -z "$(find "$ENROL_DIR/$COMMIT" -perm /022)" ] || fail "writable by others: $(find "$ENROL_DIR/$COMMIT" -perm /022)"
    cmp "$ENROL_DIR/params" "$TMP/params" || fail "the parameter file differs"
    # The token never as an argument
    assert_not_contains "$(cat "$TMP/vm-commands")" "MADE-UP"
    # Row I5: output passed on as printable ASCII, no hint that names claude
    assert_contains "$(cat "$TMP/out")" "enrolment ran"
    assert_contains "$(cat "$TMP/out")" "colour ?[31mred"
    assert_not_contains "$(cat "$TMP/out")" "claude "
    assert_not_contains "$(cat "$TMP/out")" "then: claude"
    # Decision 6: the token file stays, and devvm says so
    assert_contains "$(cat "$TMP/out")" "$TMP/claude-token stays on this workstation"
    [ -e "$TMP/claude-token" ] || fail "the token file is gone"
    # Row I8: none of guest/setup-dev.sh
    assert_not_contains "$(cat "$TMP/vm-commands")" vm_run
}

test_no_token_is_not_an_error() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_not_contains "$(record)" "--claude-token-stdin"
    assert_contains "$(record)" "stdin=[]"
    assert_not_contains "$(cat "$TMP/out")" "Log in"
    assert_not_contains "$(cat "$TMP/out")" "DEVVM_CLAUDE_TOKEN_FILE"
}

test_upstream_is_the_remote_of_create_also_the_bots_fork() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev
    assert_contains "$(record)" "arg=[--upstream]
arg=[$UPSTREAM]"
    assert_not_contains "$(cat "$TMP/out")" "trust"
}

test_the_enrolments_exit_status_is_setup_devs() {
    make_enrolment
    enrol_site "$COMMIT7"
    stored_vm
    load
    setup_dev
    assert_eq "$RC" 7 "status of setup-dev: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "enrolment ran"
}

test_a_second_call_at_another_commit() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev
    assert_eq "$RC" 0 "first call: $(cat "$TMP/out")"
    # The same commit again, then the other one; the parameter file is gone without one
    setup_dev
    assert_eq "$RC" 0 "second call at the same commit: $(cat "$TMP/out")"
    setup_dev --enrol-commit "$COMMIT7" --enrol-params ''
    assert_eq "$RC" 7 "call at the other commit: $(cat "$TMP/out")"
    grep -q 'exit 7' "$ENROL_DIR/$COMMIT7/bin/enrol" || fail "the tree of the second commit is missing"
    [ ! -e "$ENROL_DIR/params" ] || fail "the parameter file of the first call is left"
    assert_not_contains "$(record)" "--params"
}

test_no_enrolment_named_stops_and_names_what_is_missing() {
    make_enrolment
    set_site "DEVVM_ENROL_REMOTE=$TMP/enrol.git" DEVVM_ENROL_SCRIPT=bin/enrol
    stored_vm
    load
    setup_dev
    [ "$RC" -ne 0 ] || fail "setup-dev went on"
    assert_contains "$(cat "$TMP/out")" DEVVM_ENROL_COMMIT
    assert_not_contains "$(cat "$TMP/out")" DEVVM_ENROL_REMOTE
    [ ! -e "$TMP/vm-commands" ] || fail "something was sent: $(cat "$TMP/vm-commands")"
}

test_a_commit_that_is_not_a_full_id_stops_before_the_fetch() {
    make_enrolment
    local c
    for c in main v1 "${COMMIT:0:12}" "${COMMIT^^}"; do
        rm -rf "$TMP/pool/definitions.git" "$HOME/.config/devvm/site.env.new"
        grep -v DEVVM_ENROL "$HOME/.config/devvm/site.env" > "$TMP/site.env.new" || true
        cp "$TMP/site.env.new" "$HOME/.config/devvm/site.env"
        enrol_site "$c"
        stored_vm
        load
        setup_dev
        [ "$RC" -ne 0 ] || fail "setup-dev went on with $c"
        assert_contains "$(cat "$TMP/out")" "full commit id"
        [ ! -e "$TMP/pool/definitions.git" ] || fail "fetched with $c"
        [ ! -e "$TMP/vm-commands" ] || fail "something was sent with $c"
    done
}

test_a_script_that_is_not_in_the_tree_or_not_executable_stops() {
    make_enrolment
    local s
    for s in nosuch README ../x /bin/sh; do
        grep -v DEVVM_ENROL_SCRIPT "$HOME/.config/devvm/site.env" > "$TMP/site.env.new" || true
        cp "$TMP/site.env.new" "$HOME/.config/devvm/site.env"
        set_site "DEVVM_ENROL_REMOTE=$TMP/enrol.git" "DEVVM_ENROL_COMMIT=$COMMIT" "DEVVM_ENROL_SCRIPT=$s"
        stored_vm
        load
        setup_dev
        [ "$RC" -ne 0 ] || fail "setup-dev went on with $s"
        assert_contains "$(cat "$TMP/out")" "DEVVM_ENROL_SCRIPT"
        [ ! -e "$TMP/vmhome/enrol-record" ] || fail "an enrolment ran with $s"
    done
}

# The harmless input of the change for DEVVM_ENROL_SCRIPT (D 27, 31, 34)
test_the_environment_does_not_name_the_enrolment() {
    make_enrolment
    enrol_site
    stored_vm
    export DEVVM_ENROL_SCRIPT=egg.sh
    . "$DEVVM" -n $VM
    stubs
    [ "$DEVVM_ENROL_SCRIPT" = bin/enrol ] || fail "DEVVM_ENROL_SCRIPT=$DEVVM_ENROL_SCRIPT"
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    [ ! -e "$TMP/vmhome/egg-ran" ] || fail "egg.sh ran"
    assert_contains "$(cat "$TMP/out")" "enrolment ran"
    assert_contains "$(cat "$TMP/out")" "ignored DEVVM_ENROL_SCRIPT=egg.sh from the environment"
}

test_the_stored_definition_does_not_name_the_enrolment() {
    make_enrolment
    enrol_site
    stored_vm
    printf '%s\n' DEVVM_ENROL_SCRIPT=egg.sh "DEVVM_ENROL_COMMIT=$COMMIT7" > "$TMP/pool/$VM.definition/.devvm/config.env"
    load
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    [ ! -e "$TMP/vmhome/egg-ran" ] || fail "egg.sh ran"
    assert_contains "$(record)" "arg=[$COMMIT]"
    assert_contains "$(cat "$TMP/out")" "ignored DEVVM_ENROL_SCRIPT=egg.sh from $TMP/pool/$VM.definition/.devvm/config.env"
    assert_contains "$(cat "$TMP/out")" "ignored DEVVM_ENROL_COMMIT=$COMMIT7"
}

# The shared token's line is not used in an agent machine, wherever it is set: the file
# named with --claude-token-file is, even the same file; without the option, no token,
# and a line says why. The owner: "They name the token file, we use it, end of story."
test_the_shared_token_line_is_ignored_in_an_agent_machine() {
    make_enrolment
    enrol_site
    stored_vm
    (umask 077; echo "sk-ant-oat01-SHARED-ONE-FOR-EVERY-VM-0000000000000" > "$TMP/shared-token")
    local where
    for where in site environment project; do
        grep -v DEVVM_CLAUDE_TOKEN_FILE "$HOME/.config/devvm/site.env" > "$TMP/site.env.new" || true
        cp "$TMP/site.env.new" "$HOME/.config/devvm/site.env"
        : > "$TMP/pool/$VM.definition/.devvm/config.env"
        case $where in
            site) set_site "DEVVM_CLAUDE_TOKEN_FILE=$TMP/shared-token" ;;
            environment) export DEVVM_CLAUDE_TOKEN_FILE; DEVVM_CLAUDE_TOKEN_FILE=$TMP/shared-token ;;
            project) echo "DEVVM_CLAUDE_TOKEN_FILE=$TMP/shared-token" > "$TMP/pool/$VM.definition/.devvm/config.env" ;;
        esac
        (
            . "$DEVVM" -n $VM
            stubs
            setup_dev --claude-token-file "$(token_file)"
            assert_eq "$RC" 0 "status with the line in the $where: $(cat "$TMP/out")"
            assert_contains "$(record)" "stdin=[sk-ant-oat01-MADE-UP-FOR-A-TEST-0000000000000000]"
            setup_dev --claude-token-file "$TMP/shared-token"
            assert_eq "$RC" 0 "status with the shared file named, line in the $where: $(cat "$TMP/out")"
            assert_contains "$(record)" "stdin=[sk-ant-oat01-SHARED-ONE-FOR-EVERY-VM-0000000000000]"
            setup_dev
            assert_eq "$RC" 0 "status without the option, line in the $where: $(cat "$TMP/out")"
            assert_contains "$(record)" "stdin=[]"
            assert_contains "$(cat "$TMP/out")" "not used in an agent machine"
            assert_contains "$(cat "$TMP/out")" "--claude-token-file"
        )
        unset DEVVM_CLAUDE_TOKEN_FILE
    done
}

test_a_token_file_others_can_read_is_refused() {
    make_enrolment
    enrol_site
    stored_vm
    load
    local f mode
    f=$(token_file)
    for mode in 640 604 644; do
        chmod "$mode" "$f"
        setup_dev --claude-token-file "$f"
        [ "$RC" -ne 0 ] || fail "setup-dev went on with mode $mode"
        assert_contains "$(cat "$TMP/out")" "chmod 600"
        [ ! -e "$TMP/vm-commands" ] || fail "something was sent with mode $mode"
    done
}

test_an_ordinary_vm_does_not_run_the_enrolment() {
    make_enrolment
    enrol_site
    stored_vm ordinary
    load
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/vm-commands")" "vm_run $ROOT/guest/setup-dev.sh"
    [ ! -e "$TMP/vmhome/enrol-record" ] || fail "the enrolment ran"
}

test_the_token_option_is_for_agent_machines() {
    stored_vm ordinary
    load
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev took the option for an ordinary VM"
    assert_contains "$(cat "$TMP/out")" "DEVVM_CLAUDE_TOKEN_FILE"
    [ ! -e "$TMP/vm-commands" ] || fail "something was sent"
}

test_setup_dev_takes_no_other_argument() {
    stored_vm
    load
    setup_dev x
    [ "$RC" -ne 0 ] || fail "setup-dev took x"
    assert_eq "$(wc -l < "$TMP/out")" 1 "lines"
}

# Row I5 for every step: what the VM sends back while the tree is unpacked and the
# parameters are copied reaches the terminal as printable ASCII, as the enrolment's does
test_what_every_step_gets_back_from_the_vm_is_printable_ascii() {
    make_enrolment
    enrol_site
    stored_vm
    load
    tar() { printf 'from the VM: \033]0;title\007\033[2Jcleared\n'; command tar "$@"; }
    mv() { printf 'params: \033]0;title\007\n'; command mv "$@"; }
    export -f tar mv
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "from the VM: ?]0;title??[2Jcleared"
    assert_contains "$(cat "$TMP/out")" "params: ?]0;title?"
    ! LC_ALL=C grep -q $'[\001-\010\013-\037\177-\377]' "$TMP/out" || fail "control bytes: $(cat -v "$TMP/out")"
}

test_what_comes_back_from_the_vm_is_bounded_in_size() {
    make_enrolment
    enrol_site
    stored_vm
    load
    ENROL_MAX_BYTES=100
    tar() { head -c 5000 /dev/zero | tr '\0' x; echo; command tar "$@"; }
    export -f tar
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    ! grep -q 'x\{101\}' "$TMP/out" || fail "more than 100 bytes: $(grep -o 'xx*' "$TMP/out" | wc -L)"
    grep -q 'x\{90\}' "$TMP/out" || fail "the first 100 bytes are missing"
    assert_contains "$(cat "$TMP/out")" "enrolment ran"
}

# Werkstatt's uellue-bot/werkstatt#46: each line of the enrolment reaches the terminal as
# it is printed, not when the enrolment ends (head -c held it back through its pipe)
test_the_enrolments_lines_show_while_it_runs() {
    make_enrolment
    local w=$TMP/enrol n seen
    cat > "$w/bin/enrol" <<'EOF'
#!/bin/bash
echo "== step one"
for _ in $(seq 100); do [ -e "$TMP/go-on" ] && break; sleep 0.1; done
echo "== step two"
EOF
    git_q -C "$w" commit -q -am streaming
    git_q -C "$w" push -q "$TMP/enrol.git" main
    enrol_site "$(git -C "$w" rev-parse HEAD)"
    stored_vm
    load
    setup_dev &
    for n in $(seq 50); do grep -q "== step one" "$TMP/out" 2> /dev/null && break; sleep 0.1; done
    seen=$n
    touch "$TMP/go-on"
    wait
    [ "$seen" -lt 50 ] || fail "the first line came only at the end: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "== step two"
}

# Row I4: no terminal, whatever the person's ssh configuration says (RequestTTY force);
# every connection limited in time by a plain timeout, which also ends what ssh started (a
# ProxyCommand: under timeout --foreground it kept the step open past its limit). First, a
# probe in batch mode that the key works without a question.
test_every_connection_asks_for_no_terminal_and_has_a_time_limit() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev --claude-token-file "$(token_file)"
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    local line n=0
    while IFS= read -r line; do
        n=$((n + 1))
        if [ "$n" = 1 ]; then   # the probe, limited in time also after the key exchange
            assert_contains "$line" "prefix=[timeout 20] options=[-o ConnectTimeout=5 -o BatchMode=yes] true"
            continue
        fi
        assert_contains "$line" "options=[-o RequestTTY=no]"
        assert_contains "$line" "prefix=[timeout "
        assert_not_contains "$line" "--foreground"
    done < "$TMP/vm-commands"
    [ "$n" -ge 4 ] || fail "only $n connections: $(cat "$TMP/vm-commands")"
}

# A key that needs its passphrase: setup-dev stops before anything is sent and says to
# load the key, instead of waiting out a time limit in silence (the owner's rollout,
# 2026-12-09)
test_a_key_that_needs_a_passphrase_stops_before_anything_is_sent() {
    make_enrolment
    enrol_site
    stored_vm
    load
    vm_ssh() {
        printf '%s\n' "$*" >> "$TMP/vm-commands"
        case $* in *BatchMode=yes*) echo "egg@vm: Permission denied (publickey)." >&2; return 255 ;; esac
        return 1
    }
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on with a key that needs a passphrase"
    [ -n "$SSH_KEY" ] || fail "the test needs a private key beside the public one"
    # The key by its path: ssh-add alone loads only the default names in ~/.ssh
    assert_contains "$(cat "$TMP/out")" "ssh-add $SSH_KEY"
    assert_contains "$(cat "$TMP/out")" "Nothing was sent"
    assert_eq "$(wc -l < "$TMP/vm-commands")" 1 "connections: $(cat "$TMP/vm-commands")"
    # No private key beside the public one: probe_ssh says where ssh looks; no ssh-add
    : > "$TMP/vm-commands"
    SSH_KEY=''
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on without a private key"
    assert_contains "$(cat "$TMP/out")" "finds no private key"
    assert_not_contains "$(cat "$TMP/out")" "ssh-add"
    assert_contains "$(cat "$TMP/out")" "Nothing was sent"
}

# At a terminal, a key that needs its passphrase is asked for once: one connection without
# a time limit opens ssh's ControlMaster, every later connection of the run goes through
# it, and the end of setup-dev closes it and removes its folder (the owner, 2026-12-15:
# "just let the user enter the passphrase")
# What the real ssh makes of a connection's options for sharing (ssh -G prints the
# resolved configuration and connects nowhere): batchmode, controlmaster and controlpath,
# which ssh leaves out for none. ssh takes the first value given for an option, so the
# order of devvm's options decides [uellue-bot/devvm#38].
sharing() {   # OPTION...
    # shellcheck disable=SC2086  # SSH_OPTS: words, as vm_ssh passes them
    command ssh -F /dev/null $SSH_OPTS "$@" -G vm 2> /dev/null |
        awk '$1 == "batchmode" || $1 == "controlmaster" || $1 == "controlpath" { printf "%s=%s ", $1, $2 }'
}

test_a_key_that_needs_a_passphrase_is_asked_for_once_at_a_terminal() {
    make_enrolment
    enrol_site
    stored_vm
    load
    stdin_is_terminal() { true; }
    vm_ssh() {
        local opts=() s
        while [ "${1:-}" = -o ]; do opts+=("$1" "$2"); shift 2; done
        s=$(sharing "${opts[@]}")
        printf '%s\n' "prefix=[${SSH_PREFIX:-}] sharing=[$s] $*" >> "$TMP/vm-commands"
        case $s in
            *controlmaster=true*)
                local path=${s##*controlpath=}
                : > "${path%% *}"; echo "${path%% *}" > "$TMP/socket"; return 0 ;;
            *controlpath=*) ;;
            *batchmode=yes*) echo "egg@vm: Permission denied (publickey)." >&2; return 255 ;;
        esac
        [ $# -gt 0 ] || return 0
        (cd "$TMP/vmhome" && HOME=$TMP/vmhome bash -c "$*")
    }
    ssh() { printf '%s\n' "ssh $*" >> "$TMP/vm-commands"; }
    setup_dev --claude-token-file "$(token_file)"
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "once, for the whole setup-dev"
    local master socket
    master=$(grep -n 'controlmaster=true' "$TMP/vm-commands")
    assert_eq "$(grep -c 'controlmaster=true' "$TMP/vm-commands")" 1 "masters: $master"
    socket=$(cat "$TMP/socket")
    assert_contains "$master" "controlpath=$socket "
    # Without a time limit, so that the question can be answered, and in the background
    assert_contains "$master" "prefix=[]"
    assert_contains "$master" "-f -N"
    # The connections before it share nothing
    if sed -n "1,$((${master%%:*} - 1))p" "$TMP/vm-commands" | grep -v 'controlmaster=false \]'; then
        fail "a connection before the master that shares one"
    fi
    # Every connection after it goes through it, also those with a time limit
    local after
    after=$(sed -n "$((${master%%:*} + 1)),\$p" "$TMP/vm-commands" | grep -v '^ssh ')
    [ -n "$after" ] || fail "no connection after the master"
    # and fails at once, without a question, should the master be gone (BatchMode)
    if grep -vF "sharing=[batchmode=yes controlmaster=false controlpath=$socket ]" <<< "$after"; then
        fail "a connection that does not go through the master"
    fi
    grep -q 'prefix=\[timeout' <<< "$after" || fail "no connection with a time limit went through it"
    # Closed at the end, its folder gone
    assert_contains "$(grep '^ssh ' "$TMP/vm-commands")" "ControlPath=$socket -O exit"
    [ ! -e "$(dirname "$socket")" ] || fail "the master's folder was left: $(dirname "$socket")"
    assert_contains "$(record)" "stdin=[sk-ant-oat01-MADE-UP-FOR-A-TEST-0000000000000000]"
}

# The passphrase is not given (or wrong three times): nothing is sent, the folder is gone
test_a_passphrase_not_given_at_a_terminal_sends_nothing() {
    make_enrolment
    enrol_site
    stored_vm
    load
    stdin_is_terminal() { true; }
    vm_ssh() {
        local opts=() s
        while [ "${1:-}" = -o ]; do opts+=("$1" "$2"); shift 2; done
        s=$(sharing "${opts[@]}")
        printf '%s\n' "sharing=[$s] $*" >> "$TMP/vm-commands"
        case $s in
            *controlmaster=true*)
                local path=${s##*controlpath=}
                dirname "${path%% *}" > "$TMP/socketdir"
                echo "egg@vm: Permission denied (publickey)." >&2; return 255 ;;
            *batchmode=yes*) echo "egg@vm: Permission denied (publickey)." >&2; return 255 ;;
        esac
        return 1
    }
    ssh() { :; }
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on without the passphrase"
    assert_contains "$(cat "$TMP/out")" "Nothing was sent"
    assert_eq "$(wc -l < "$TMP/vm-commands")" 2 "connections: $(cat "$TMP/vm-commands")"
    [ -s "$TMP/socketdir" ] || fail "no master was tried"
    [ ! -e "$(cat "$TMP/socketdir")" ] || fail "the master's folder was left"
}

# A step that fails after the master opened: the master is still closed, its folder gone
test_a_failing_step_after_the_passphrase_still_closes_the_connection() {
    make_enrolment
    enrol_site
    stored_vm
    load
    stdin_is_terminal() { true; }
    vm_ssh() {
        local opts=() s
        while [ "${1:-}" = -o ]; do opts+=("$1" "$2"); shift 2; done
        s=$(sharing "${opts[@]}")
        case $s in
            *controlmaster=true*)
                local path=${s##*controlpath=}
                : > "${path%% *}"; echo "${path%% *}" > "$TMP/socket"; return 0 ;;
            *controlpath=*) echo "the step fails" >&2; return 3 ;;
            *batchmode=yes*) echo "egg@vm: Permission denied (publickey)." >&2; return 255 ;;
        esac
    }
    ssh() { printf '%s\n' "ssh $*" >> "$TMP/vm-commands"; }
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on after a failed step"
    [ -s "$TMP/socket" ] || fail "no master was opened: $(cat "$TMP/out")"
    local socket
    socket=$(cat "$TMP/socket")
    assert_contains "$(cat "$TMP/vm-commands")" "ControlPath=$socket -O exit"
    [ ! -e "$(dirname "$socket")" ] || fail "the master's folder was left: $(dirname "$socket")"
}

# SSH does not answer: setup-dev stops after the probe's tries, before anything is sent
test_no_ssh_connection_stops_before_anything_is_sent() {
    make_enrolment
    enrol_site
    stored_vm
    load
    vm_ssh() {
        printf '%s\n' "$*" >> "$TMP/vm-commands"
        echo "ssh: connect to host 192.0.2.2 port 22: Connection refused" >&2
        return 255
    }
    sleep() { :; }   # the probe's pause between tries
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on without SSH"
    assert_contains "$(cat "$TMP/out")" "No SSH connection to $VM; last error: ssh: connect to host"
    assert_contains "$(cat "$TMP/out")" "Nothing was sent"
    assert_eq "$(grep -vc BatchMode=yes "$TMP/vm-commands")" 0 "connections beyond the probe: $(cat "$TMP/vm-commands")"
}

# Each step says what it does before it starts, so a long wait has a name
test_each_step_says_what_it_does() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev --claude-token-file "$(token_file)"
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    local out
    out=$(grep -E "^(Fetching|Sending|Copying|Running) " "$TMP/out" | cut -d' ' -f1 | tr '\n' ' ')
    assert_eq "$out" "Fetching Sending Copying Running " "the steps, in order"
}

# A step that reaches its time limit says so, with the limit; the enrolment's own step
# says it once, in its own words
test_a_step_at_its_time_limit_says_so() {
    make_enrolment
    enrol_site
    stored_vm
    load
    vm_ssh() {   # the unpacking connection reaches the time limit, as timeout reports it
        while [ "${1:-}" = -o ]; do shift 2; done
        case $* in *"tar -x"*) cat > /dev/null; return 124 ;; esac
        (cd "$TMP/vmhome" && HOME=$TMP/vmhome bash -c "$*")
    }
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on after the time limit"
    assert_contains "$(cat "$TMP/out")" "reached its time limit of 300 s"
    # A key that left the agent after the probe would end here: the hint stays
    assert_contains "$(cat "$TMP/out")" "ssh-add"
    assert_contains "$(cat "$TMP/out")" "Cannot unpack the enrolment"
    vm_ssh() {   # now the enrolment itself
        while [ "${1:-}" = -o ]; do shift 2; done
        case $* in *"bin/enrol"*) cat > /dev/null; return 124 ;; esac
        (cd "$TMP/vmhome" && HOME=$TMP/vmhome bash -c "$*")
    }
    setup_dev --claude-token-file "$(token_file)"
    [ "$RC" -ne 0 ] || fail "setup-dev went on after the enrolment's time limit"
    assert_contains "$(cat "$TMP/out")" "did not end within"
    assert_not_contains "$(cat "$TMP/out")" "reached its time limit"
}

# Requirement D1 of Werkstatt's change w1-werkstatt-commands: the four values as options
# of setup-dev, each winning over its line of site.env
enrol_options() {   # the four options that name the stand-in at COMMIT
    printf 'bot_login=egg-bot\nprincipal_login=egg\n' > "$TMP/params"
    ENROL_OPTS=(--enrol-remote "$TMP/enrol.git" --enrol-commit "$COMMIT"
        --enrol-script bin/enrol --enrol-params "$TMP/params")
}

test_the_enrolment_named_by_options_without_site_lines() {
    make_enrolment
    enrol_options
    stored_vm
    load
    setup_dev "${ENROL_OPTS[@]}"
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_contains "$(record)" "arg=[--commit]
arg=[$COMMIT]"
    assert_contains "$(record)" "arg=[--params]"
    cmp "$ENROL_DIR/params" "$TMP/params" || fail "the parameter file differs"
}

test_each_option_wins_over_its_site_line() {
    make_enrolment
    printf 'other=1\n' > "$TMP/params.site"
    set_site "DEVVM_ENROL_REMOTE=$TMP/nosuch.git" "DEVVM_ENROL_COMMIT=$COMMIT7" \
        DEVVM_ENROL_SCRIPT=egg.sh "DEVVM_ENROL_PARAMS=$TMP/params.site"
    enrol_options
    stored_vm
    load
    setup_dev "${ENROL_OPTS[@]}"
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_contains "$(record)" "arg=[$COMMIT]"
    [ ! -e "$TMP/vmhome/egg-ran" ] || fail "the script of site.env ran"
    cmp "$ENROL_DIR/params" "$TMP/params" || fail "the parameter file is not the option's"
}

test_options_are_checked_as_the_lines_are() {
    make_enrolment
    stored_vm
    load
    local bad
    for bad in "--enrol-commit main" "--enrol-commit ${COMMIT:0:12}" "--enrol-script ../x" \
        "--enrol-remote http://example.org/x" "--enrol-params $TMP/nosuch"; do
        enrol_options
        rm -f "$TMP/vm-commands"
        # shellcheck disable=SC2086
        setup_dev "${ENROL_OPTS[@]}" $bad
        [ "$RC" -ne 0 ] || fail "setup-dev went on with $bad"
        [ ! -e "$TMP/vm-commands" ] || fail "something was sent with $bad"
        [ ! -e "$TMP/pool/$VM.definition/enrolment" ] || fail "stored with $bad"
    done
    setup_dev --enrol-commit
    [ "$RC" -ne 0 ] || fail "setup-dev took --enrol-commit without a value"
    assert_contains "$(cat "$TMP/out")" "--enrol-commit needs"
}

# The form of the remote is checked before anything is fetched, from an option and from the
# stored values alike (a mutant that survived the review of w1)
test_the_remotes_form_is_checked_from_an_option_and_the_stored_values() {
    make_enrolment
    stored_vm
    load
    local remote
    for remote in "http://example.org/x" "ext::sh -c touch% $TMP/x" "-oProxyCommand=x"; do
        enrol_options
        setup_dev "${ENROL_OPTS[@]}" --enrol-remote "$remote"
        [ "$RC" -ne 0 ] || fail "setup-dev went on with $remote"
        assert_contains "$(cat "$TMP/out")" "--enrol-remote takes https://HOST/PATH"
        [ ! -e "$TMP/pool/definitions.git" ] || fail "something was fetched with $remote"
    done
    printf '%s\n' "remote=http://example.org/x" "commit=$COMMIT" "script=bin/enrol" "params=" \
        > "$TMP/pool/$VM.definition/enrolment"
    setup_dev
    [ "$RC" -ne 0 ] || fail "setup-dev went on with the stored remote"
    assert_contains "$(cat "$TMP/out")" "DEVVM_ENROL_REMOTE as stored for $VM"
    [ ! -e "$TMP/pool/definitions.git" ] || fail "something was fetched with the stored remote"
}

# A relative --enrol-params is stored as an absolute path, so that a later setup-dev from
# another folder finds it (a mutant that survived the review of w1)
test_a_relative_parameter_file_is_stored_absolute() {
    make_enrolment
    stored_vm
    load
    enrol_options
    mkdir -p "$TMP/here"
    cp "$TMP/params" "$TMP/here/params"
    (cd "$TMP/here" && setup_dev --enrol-remote "$TMP/enrol.git" --enrol-commit "$COMMIT" \
        --enrol-script bin/enrol --enrol-params params; echo "$RC" > "$TMP/rc")
    assert_eq "$(cat "$TMP/rc")" 0 "setup-dev: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/pool/$VM.definition/enrolment")" "params=$TMP/here/params"
    setup_dev
    assert_eq "$RC" 0 "the later setup-dev from another folder: $(cat "$TMP/out")"
    cmp "$ENROL_DIR/params" "$TMP/here/params" || fail "the parameter file differs"
}

test_a_value_with_a_line_break_is_refused() {
    make_enrolment
    stored_vm
    load
    enrol_options
    local odd=$TMP/a$'\n'commit=x
    mkdir -p "$odd"
    printf 'x=1\n' > "$odd/params"
    setup_dev "${ENROL_OPTS[@]}" --enrol-params "$odd/params"
    [ "$RC" -ne 0 ] || fail "setup-dev took a line break"
    assert_contains "$(cat "$TMP/out")" "--enrol-params"
    [ ! -e "$TMP/vm-commands" ] || fail "something was sent"
    [ ! -e "$TMP/pool/$VM.definition/enrolment" ] || fail "stored"
}

test_the_options_are_for_agent_machines() {
    make_enrolment
    stored_vm ordinary
    load
    enrol_options
    setup_dev "${ENROL_OPTS[@]}"
    [ "$RC" -ne 0 ] || fail "setup-dev took the options for an ordinary VM"
    assert_contains "$(cat "$TMP/out")" "agent machine"
    [ ! -e "$TMP/vm-commands" ] || fail "something was sent"
}

# Requirement D2: the values used are stored with the definition, used by a later call
# without options before site.env, and shown by status
test_a_later_call_without_options_uses_the_stored_values() {
    make_enrolment
    enrol_options
    stored_vm
    load
    setup_dev "${ENROL_OPTS[@]}"
    assert_eq "$RC" 0 "first call: $(cat "$TMP/out")"
    rm -f "$TMP/vmhome/enrol-record"
    # site.env names another commit and script now: the stored ones count
    set_site "DEVVM_ENROL_REMOTE=$TMP/enrol.git" "DEVVM_ENROL_COMMIT=$COMMIT7" DEVVM_ENROL_SCRIPT=egg.sh
    load
    setup_dev
    assert_eq "$RC" 0 "second call: $(cat "$TMP/out")"
    assert_contains "$(record)" "arg=[$COMMIT]"
    assert_contains "$(record)" "arg=[--params]"
    [ ! -e "$TMP/vmhome/egg-ran" ] || fail "the script of site.env ran"
    # An option still wins over a stored value, and is stored in its place
    setup_dev --enrol-commit "$COMMIT7"
    assert_eq "$RC" 7 "third call: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/pool/$VM.definition/enrolment")" "commit=$COMMIT7"
    assert_contains "$(cat "$TMP/pool/$VM.definition/enrolment")" "script=bin/enrol"
}

test_values_of_site_env_are_stored_too() {
    make_enrolment
    enrol_site
    stored_vm
    load
    setup_dev
    assert_eq "$RC" 0 "status of setup-dev: $(cat "$TMP/out")"
    assert_eq "$(cat "$TMP/pool/$VM.definition/enrolment")" "remote=$TMP/enrol.git
commit=$COMMIT
script=bin/enrol
params=$TMP/params"
}

test_status_shows_the_stored_values() {
    make_enrolment
    enrol_options
    stored_vm
    load
    setup_dev "${ENROL_OPTS[@]}"
    assert_eq "$RC" 0 "setup-dev: $(cat "$TMP/out")"
    virsh() {
        [ "$1" != -c ] || shift 2
        case $1 in
            list) echo "$VM" ;;
            metadata) echo "$MARK" ;;
            dominfo) printf 'CPU(s):         2\nMax memory:     2097152 KiB\n' ;;
            *) : ;;
        esac
    }
    vm_state() { echo running; }
    vm_ip() { echo 192.0.2.2; }   # an address for examples (RFC 5737), not a private one
    vm_workspace() { :; }
    list_snapshots() { :; }
    missing_shares() { :; }
    out=$(cmd_status)
    assert_contains "$out" "Enrolment:  bin/enrol of $TMP/enrol.git at commit $COMMIT"
    assert_contains "$out" "parameters $TMP/params"
}

run_tests
