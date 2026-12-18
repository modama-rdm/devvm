#!/bin/bash
# Machines in containers (Werkstatt's change "containers"): create --backend podman|docker,
# the lookup of a name across libvirt, Podman and Docker, ls with the column BACKEND,
# the address on 127.0.0.1 with a published port, status, start, stop, destroy, prune,
# the refusals of what containers do not offer, the agent mark as a label, --gpu and the
# prerequisites per backend. Podman, Docker and libvirt are stubs that keep their state in
# files under $TMP; they are exported functions, so that devvm run as a command sees them.
# shellcheck disable=SC1090,SC2016,SC2030,SC2031,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

VM=ctr-vm

# A container tool: $TMP/ctr/TOOL/c/NAME/ per container (labels, state, the arguments of
# create, the seed copied in), images in $TMP/ctr/TOOL/images, every call in
# $TMP/ctr/TOOL/calls. A tool without its folder is not installed (exit 127, as the
# shell's); the file "unreachable" in its folder makes it fail as a daemon it cannot
# reach; "runtimes" is what docker info says.
ctr() {
    local t=$1 d c a k f n
    shift
    d=$TMP/ctr/$t
    [ -d "$d" ] || return 127
    echo "$*" >> "$d/calls"
    if [ -e "$d/unreachable" ]; then echo "permission denied while trying to connect to the daemon" >&2; return 1; fi
    case $1 in
        --version) echo "$t version 0" ;;
        ps)
            f=${*: -1}
            for c in "$d"/c/*; do
                if [ ! -d "$c" ] || ! grep -qx devvm.machine=1 "$c/labels"; then continue; fi
                case $f in
                    '{{.Names}}') basename "$c" ;;
                    '{{.Image}}') cat "$c/image" ;;
                esac
            done ;;
        inspect)
            f=$3 n=$4 c=$d/c/$4
            [ -d "$c" ] || { echo "Error: no such container $n" >&2; return 125; }
            case $f in
                '{{.State.Status}}') cat "$c/state" ;;
                *Config.Labels*) k=${f#*\"}; k=${k%%\"*}; sed -n "s/^$k=//p" "$c/labels" ;;
                *.RW*) cat "$c/rw-binds" ;;
                *Mounts*) cat "$c/binds" ;;
                *NanoCpus*) cat "$c/size" ;;
                *Config.Image*) cat "$c/image" ;;
                *IPAddress*) [ -e "$d/no-ip" ] || [ "$(cat "$c/state")" != running ] || echo 198.51.100.2 ;;
                *) cat "$c/args" ;;
            esac ;;
        create)
            shift
            n='' c=''
            local args=("$@") i
            for ((i = 0; i < ${#args[@]}; i++)); do
                case ${args[i]} in
                    --name) n=${args[i + 1]} ;;
                esac
            done
            c=$d/c/$n
            mkdir -p "$c"
            printf '%s\n' "$*" > "$c/args"
            : > "$c/labels"; : > "$c/binds"; : > "$c/rw-binds"
            for ((i = 0; i < ${#args[@]}; i++)); do
                case ${args[i]} in
                    --label) echo "${args[i + 1]}" >> "$c/labels" ;;
                    -v) a=${args[i + 1]}
                        [[ ${a%%:*} != /* ]] || echo "devvm ${a%%:*}" >> "$c/binds"
                        [[ ${a%%:*} != /* ]] || [[ $a == *:ro ]] || echo "${a%%:*}" >> "$c/rw-binds" ;;
                esac
            done
            echo "${args[-1]}" > "$c/image"
            echo created > "$c/state"
            echo 0123abcd ;;
        # Docker's cp reports what it copied, as Docker 29 does
        cp) [ ! -e "$d/fail-cp" ] || { echo "Error: no space left on device" >&2; return 1; }
            c=$d/c/${3%%:*}; mkdir -p "$c/seed"; cp -r "$2" "$c/seed/"
            [ "$t" != docker ] || echo "Successfully copied 3.95kB (transferred 7.17kB) to $3" ;;
        start) [ ! -e "$d/fail-start" ] || { echo "Error: start failed" >&2; return 125; }
               if [ -e "$d/exits-at-start" ]; then echo exited > "$d/c/$2/state"; else echo running > "$d/c/$2/state"; fi ;;
        logs) cat "$d/exits-at-start" ;;
        stop) echo exited > "$d/c/$2/state" ;;
        unpause) echo running > "$d/c/$2/state" ;;
        rm) rm -rf "${d:?}/c/${*: -1}" ;;
        port) [ "$(cat "$d/c/$2/state")" != running ] || echo "127.0.0.1:4022" ;;
        volume|network) ;;
        image) [ "$2" = inspect ] && grep -qxF -- "$3" "$d/images" ;;
        build) echo "${*: -1}" > /dev/null; k=''
               for a; do [ "$k" != -t ] || echo "$a" >> "$d/images"; k=$a; done ;;
        images) cat "$d/images" ;;
        rmi) grep -vxF -- "$2" "$d/images" > "$d/images.new" || true; mv "$d/images.new" "$d/images" ;;
        # "security": Docker's security options, those of a daemon without user namespace
        # unless the file says otherwise
        # "rootless": what Podman says of itself (default true); "ids-unknown": the
        # question whether the tool maps ids fails
        info) if [[ $* == *SecurityOptions* || $* == *Rootless* ]] && [ -e "$d/ids-unknown" ]; then
                  echo "Cannot connect to the daemon" >&2; return 1
              elif [[ $* == *SecurityOptions* ]]; then
                  cat "$d/security" 2> /dev/null || echo '["name=apparmor","name=seccomp,profile=builtin","name=cgroupns"]'
              elif [[ $* == *Rootless* ]]; then
                  cat "$d/rootless" 2> /dev/null || echo true
              else
                  cat "$d/runtimes" 2> /dev/null || echo '{"runc":{}}'
              fi ;;
        # What the built image's /etc/os-release says: "ID ID_LIKE"
        run) cat "$d/os-release" 2> /dev/null || echo "debian" ;;
    esac
}
ctr_stub() {   # TOOLS that are installed
    local t
    # Here, not at the top: setup_env defines them as tools that are not installed
    podman() { ctr podman "$@"; }
    docker() { ctr docker "$@"; }
    for t; do mkdir -p "$TMP/ctr/$t/c"; touch "$TMP/ctr/$t/images" "$TMP/ctr/$t/calls"; done
    export -f ctr podman docker
    export TMP
}
# A container made as create makes it
container() {   # TOOL NAME [LABEL...]
    local c=$TMP/ctr/$1/c/$2
    mkdir -p "$c"
    printf '%s\n' devvm.machine=1 "${@:3}" > "$c/labels"
    echo running > "$c/state"
    echo localhost/devvm-debian-13:x > "$c/image"
    echo "2000000000 2147483648" > "$c/size"
    : > "$c/binds"
    : > "$c/rw-binds"
}

# libvirt: the VMs in $TMP/vms, no metadata; with the prerequisites of a host that has
# libvirt, unless LIBVIRT=no
libvirt_stub() {
    touch "$TMP/vms"
    virsh() {
        case $1 in -c) shift 2 ;; esac
        case $1 in
            list) cat "$TMP/vms" ;;
            dominfo) grep -qxF -- "$2" "$TMP/vms" ;;
            metadata) echo "error: metadata not found: Requested metadata element is not present" >&2; return 1 ;;
            domstate) echo running ;;
            domifaddr) echo " vnet0 52:54:00:00:00:01 ipv4 192.0.2.1/24" ;;
            snapshot-list) ;;
        esac
    }
    if [ "${LIBVIRT:-}" = no ]; then
        id() { if [ "${1:-}" = -nG ]; then echo users; else command id "$@"; fi; }
        getent() { if [ "$*" = "group libvirt" ]; then return 2; else command getent "$@"; fi; }
        export -f virsh id getent
        return
    fi
    id() { if [ "${1:-}" = -nG ]; then echo "users libvirt"; else command id "$@"; fi; }
    getent() { if [ "$*" = "group libvirt" ]; then echo "libvirt:x:120:"; else command getent "$@"; fi; }
    virt-install() { echo "unit test: the real virt-install was reached" >&2; exit 97; }
    qemu-img() { echo "unit test: the real qemu-img was reached" >&2; exit 97; }
    curl() { echo "unit test: a download was reached: $*" >&2; exit 97; }
    setfacl() { echo "unit test: the real setfacl was reached" >&2; exit 97; }
    export -f virsh id getent virt-install qemu-img curl setfacl
}

# devvm as a command; output in $TMP/out, status in RC
run_devvm() {
    RC=0
    bash "$DEVVM" "$@" > "$TMP/out" 2>&1 < /dev/null || RC=$?
}

# ssh: the real ssh -G (devvm checks what it would forward), the connection a stub
ssh_stub() {
    ssh() {
        local a
        for a; do [ "$a" != -G ] || exec /usr/bin/ssh "$@"; done
        echo "ssh $*" >> "$TMP/connected"
    }
    export -f ssh
    echo "ssh-ed25519 AAAA test" > "$TMP/pool/$VM.hostkey.pub"
}

# What create of a container needs beyond the tools: the stubs of what follows it
create_stubs() {
    DEVVM_SHARE_WORKSPACE=0
    cmd_wait() { echo "waited"; }
}

# --- The backend, and one name space (decisions 1 and 2)

test_an_unknown_backend_is_refused() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails cmd_create --backend lxc
    assert_contains "$(cat "$TMP/out")" "--backend takes libvirt, podman or docker"
    DEVVM_BACKEND=lxc
    assert_fails cmd_create
    assert_contains "$(cat "$TMP/out")" "DEVVM_BACKEND"
    [ ! -s "$TMP/ctr/podman/calls" ] || assert_not_contains "$(cat "$TMP/ctr/podman/calls")" create
}

# E94: a name that libvirt holds is not taken by a container
test_a_name_of_a_vm_is_refused_for_a_container() {
    ctr_stub docker
    libvirt_stub
    echo $VM > "$TMP/vms"
    . "$DEVVM" -n $VM
    create_stubs
    assert_fails cmd_create --backend docker
    assert_contains "$(cat "$TMP/out")" "$VM exists already, as a libvirt VM"
    assert_not_contains "$(cat "$TMP/ctr/docker/calls")" create
}

test_a_name_of_a_container_is_refused_for_a_vm() {
    ctr_stub podman
    libvirt_stub
    container podman $VM
    . "$DEVVM" -n $VM
    assert_fails cmd_create
    assert_contains "$(cat "$TMP/out")" "$VM exists already, as a Podman container"
}

test_a_name_in_libvirt_and_a_container_stops_devvm() {
    ctr_stub podman
    libvirt_stub
    echo $VM > "$TMP/vms"
    container podman $VM
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "devvm went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "both a libvirt VM"
}

test_a_name_in_podman_and_docker_stops_devvm() {
    ctr_stub podman docker
    libvirt_stub
    container podman $VM
    container docker $VM
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "devvm went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "both Podman and Docker"
}

# A container without devvm's label is not devvm's
test_containers_without_the_label_are_not_listed() {
    ctr_stub podman
    libvirt_stub
    container podman other
    : > "$TMP/ctr/podman/c/other/labels"
    run_devvm ls -a
    assert_eq "$RC" 0 "ls"
    assert_not_contains "$(cat "$TMP/out")" "other"
}

# E90: one table, with the column BACKEND
test_ls_lists_vms_and_containers_in_one_table() {
    ctr_stub podman docker
    libvirt_stub
    echo b-vm > "$TMP/vms"
    container podman a-pod
    container docker c-dock
    echo exited > "$TMP/ctr/docker/c/c-dock/state"
    run_devvm ls -a
    assert_eq "$RC" 0 "ls: $(cat "$TMP/out")"
    grep -q "^  VM  *BACKEND  *STATE" "$TMP/out" || fail "no header with BACKEND: $(cat "$TMP/out")"
    grep -q "^  a-pod  *podman  *running  *127.0.0.1:4022" "$TMP/out" || fail "podman row: $(cat "$TMP/out")"
    grep -q "^  b-vm  *libvirt  *running  *192.0.2.1" "$TMP/out" || fail "libvirt row: $(cat "$TMP/out")"
    grep -q "^  c-dock  *docker  *shut off" "$TMP/out" || fail "docker row: $(cat "$TMP/out")"
    # Sorted by name across the backends
    assert_eq "$(sed -n '2,4s/^  \([a-z-]*\).*/\1/p' "$TMP/out" | paste -sd' ')" "a-pod b-vm c-dock" "order"
}

# A tool that is installed but does not answer is named under the table
test_ls_names_a_tool_it_cannot_ask() {
    ctr_stub podman docker
    libvirt_stub
    container podman a-pod
    touch "$TMP/ctr/docker/unreachable"
    run_devvm ls -a
    assert_eq "$RC" 0 "ls: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "a-pod"
    assert_contains "$(cat "$TMP/out")" "Docker did not answer"
}

# E99: a host with Podman and without libvirt
test_ls_on_a_host_without_libvirt() {
    ctr_stub podman
    LIBVIRT=no libvirt_stub
    container podman a-pod
    run_devvm ls -a
    assert_eq "$RC" 0 "ls: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "a-pod"
    assert_contains "$(cat "$TMP/out")" "libvirt: not asked"
    # Commands on the container need no libvirt either
    run_devvm -n a-pod ip
    assert_eq "$RC" 0 "ip: $(cat "$TMP/out")"
    assert_eq "$(cat "$TMP/out")" "127.0.0.1:4022"
}

# E99, task 2.7: libvirt's prerequisites where libvirt is used
test_a_vm_on_a_host_without_libvirt_names_what_is_missing() {
    ctr_stub podman
    LIBVIRT=no libvirt_stub
    run_devvm -n $VM create --backend libvirt
    [ "$RC" != 0 ] || fail "create went on"
    assert_contains "$(cat "$TMP/out")" "sudo usermod -aG libvirt"
    # And the old message where no backend is there at all
    rm -r "$TMP/ctr/podman"
    run_devvm ls -a
    [ "$RC" != 0 ] || fail "ls went on without any backend"
    assert_contains "$(cat "$TMP/out")" "sudo usermod -aG libvirt"
}

test_a_backend_that_is_not_installed_is_named() {
    ctr_stub docker
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    assert_fails cmd_create --backend podman
    assert_contains "$(cat "$TMP/out")" "Podman is not installed"
    touch "$TMP/ctr/docker/unreachable"
    assert_fails cmd_create --backend docker
    assert_contains "$(cat "$TMP/out")" "Docker does not answer"
    assert_contains "$(cat "$TMP/out")" "group docker"
}

# --- create (decisions 3 to 8, 10)

# A linked worktree is bound at its host path, as in a VM [uellue-bot/devvm#42]
test_a_podman_container_binds_a_linked_worktree_at_its_host_path() {
    ctr_stub podman
    libvirt_stub
    git_q worktree add -q -b other ../wt
    cd ../wt
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_SHARE_WORKSPACE=1
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    local c=$TMP/ctr/podman/c/$VM
    assert_contains "$(cat "$c/args")" "-v $TMP/wt:$TMP/wt -v $TMP/repo/.git:$TMP/repo/.git"
    assert_contains "$(cat "$c/labels")" "devvm.workspace.guest=$TMP/wt"
}

test_create_makes_a_podman_container() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_SHARE_WORKSPACE=1 DEVVM_VCPUS=2 DEVVM_RAM_MB=2048
    DEVVM_MOUNTS='source=cache,target=/var/cache/x,type=volume'
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    local c=$TMP/ctr/podman/c/$VM args
    args=$(cat "$c/args")
    for a in "--name $VM" "--hostname $VM" "--userns=keep-id --user 0:0" "-p 127.0.0.1::22" \
        "--cpus 2" "--memory 2048m" "--label devvm.machine=1" \
        "-v $TMP/repo:/workspaces/repo" "-v $VM-cache:/var/cache/x"; do
        assert_contains "$args" "$a"
    done
    assert_not_contains "$args" "devvm.agent"
    for a in --cap-add --security-opt --privileged --cgroupns --device SYS_ADMIN; do assert_not_contains "$args" "$a"; done
    assert_contains "$(cat "$c/labels")" "devvm.workspace.guest=/workspaces/repo"
    # The image is built once, from devvm's Containerfile
    assert_contains "$(cat "$TMP/ctr/podman/calls")" "build"
    assert_contains "$(cat "$TMP/ctr/podman/calls")" "$HERE/container/Containerfile"
    # The seed: copied in before the first start, without hostname, with the host key
    grep -n '' "$TMP/ctr/podman/calls" | grep -q ":cp .*:start\|cp " || fail "no cp: $(cat "$TMP/ctr/podman/calls")"
    [ "$(grep -n '^cp ' "$TMP/ctr/podman/calls" | cut -d: -f1)" -lt "$(grep -n '^start ' "$TMP/ctr/podman/calls" | cut -d: -f1)" ] ||
        fail "started before the seed was copied: $(cat "$TMP/ctr/podman/calls")"
    local ud
    ud=$(cat "$c"/seed/user-data)
    assert_not_contains "$ud" "
hostname:"
    assert_contains "$ud" "preserve_hostname: true"
    assert_contains "$ud" "userdel"
    assert_contains "$ud" "ed25519_private"
    assert_not_contains "$(cat "$c"/seed/meta-data)" "local-hostname"
    # The setup script mounts nothing and needs no systemd; the volume goes to the user
    local setup
    setup=$(sed -n 's/^    content: //p' <<< "$ud" | head -n 1 | base64 -d)
    assert_not_contains "$setup" "mount_fs devvm"
    assert_not_contains "$setup" "systemctl"
    assert_contains "$setup" "own_vol /var/cache/x"
    # No copy of the seed with the private key stays on the host
    [ -z "$(find "$TMP" -path "$TMP/ctr" -prune -o -name user-data -print)" ] || fail "a user-data stayed on the host"
    assert_contains "$out" "waited"
    assert_contains "$out" "no disk size"
    assert_not_contains "$out" 'snapshot "clean"'
    assert_not_contains "$out" "DEVVM_DISK_GB"
}

test_create_makes_a_docker_container_without_extra_privileges() {
    ctr_stub docker
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    out=$(DEVVM_BACKEND=docker cmd_create 2>&1) || fail "create failed: $out"
    args=$(cat "$TMP/ctr/docker/c/$VM/args")
    # Review 1, finding 2 (the principal, item 90): a network of its own without traffic
    # between containers, and no published port, which Docker opens to every interface
    assert_contains "$args" "--network devvm-$VM"
    assert_not_contains "$args" "-p 127.0.0.1"
    assert_contains "$(cat "$TMP/ctr/docker/calls")" "network create -o com.docker.network.bridge.enable_icc=false --label devvm.machine=1 devvm-$VM"
    assert_not_contains "$args" "--userns"
    for a in --cap-add --security-opt --privileged --cgroupns --device --gpus SYS_ADMIN apparmor; do
        assert_not_contains "$args" "$a"
    done
}

# N10: Docker runs root of the machine as root of the host and cannot map the ids of one
# container, so root in it could leave setuid-root files in a writable shared folder
# (probe of 2026-12-15): such a folder is refused, a read-only one is shared
test_docker_refuses_a_writable_shared_folder() {
    ctr_stub docker
    libvirt_stub
    mkdir "$TMP/data"
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_SHARE_WORKSPACE=1
    assert_fails cmd_create --backend docker
    for a in "Cannot share $TMP/repo writable: Docker cannot map the ids of one container: its root is root of this host." \
        "root in the machine could create files owned by root there, setuid ones too" \
        "Nothing was made" "DEVVM_SHARE_WORKSPACE=0" "--backend podman"; do
        assert_contains "$(cat "$TMP/out")" "$a"
    done
    # Before the size is asked
    assert_not_contains "$(cat "$TMP/out")" "Size of"
    [ ! -e "$TMP/ctr/docker/c/$VM" ] || fail "a container was made"
    # A further folder: the way on is readonly
    DEVVM_SHARE_WORKSPACE=0 DEVVM_MOUNTS="source=$TMP/data,target=/data"
    assert_fails cmd_create --backend docker
    assert_contains "$(cat "$TMP/out")" "Cannot share $TMP/data writable"
    assert_contains "$(cat "$TMP/out")" ") readonly, or remove it"
    [ ! -e "$TMP/ctr/docker/c/$VM" ] || fail "a container was made"
    DEVVM_MOUNTS="source=$TMP/data,target=/data,readonly"
    out=$(cmd_create --backend docker 2>&1) || fail "create with a read-only folder failed: $out"
    assert_contains "$(cat "$TMP/ctr/docker/c/$VM/args")" "-v $TMP/data:/data:ro"
}

# A Docker that maps ids itself (rootless, or userns-remap) and Podman get writable folders
test_a_writable_shared_folder_where_root_is_mapped() {
    ctr_stub docker podman
    libvirt_stub
    mkdir "$TMP/data"
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_MOUNTS="source=$TMP/data,target=/data"
    out=$(cmd_create --backend podman 2>&1) || fail "podman: $out"
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM/args")" "-v $TMP/data:/data "
    rm -rf "$TMP/ctr/podman/c/$VM"
    assert_not_contains "$(cat "$TMP/ctr/podman/c/$VM/args")" ":/data:ro"
    rm -rf "$TMP/ctr/podman/c/$VM"
    for s in '["name=seccomp,profile=builtin","name=rootless","name=cgroupns"]' '["name=apparmor","name=userns"]'; do
        echo "$s" > "$TMP/ctr/docker/security"
        rm -rf "$TMP/ctr/docker/c/$VM"
        out=$(cmd_create --backend docker 2>&1) || fail "docker with $s: $out"
        assert_contains "$(cat "$TMP/ctr/docker/c/$VM/args")" "-v $TMP/data:/data "
        assert_not_contains "$(cat "$TMP/ctr/docker/c/$VM/args")" ":/data:ro"
    done
}

# Review M1: Podman run as root (devvm as root) is rootful, and its keep-id maps root of
# the machine to root of the host (reviewer's probe: -rwsr-xr-x 0 0): as Docker
test_rootful_podman_gets_no_writable_shared_folder() {
    ctr_stub podman
    libvirt_stub
    mkdir "$TMP/data"
    echo false > "$TMP/ctr/podman/rootless"
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_MOUNTS="source=$TMP/data,target=/data"
    assert_fails cmd_create --backend podman
    assert_contains "$(cat "$TMP/out")" "Cannot share $TMP/data writable: Podman runs as root here (not rootless): root of the machine is root of this host."
    assert_contains "$(cat "$TMP/out")" "Nothing was made"
    [ ! -e "$TMP/ctr/podman/c/$VM" ] || fail "a container was made"
    # A machine made earlier: start warns, status flags it
    container podman $VM
    echo "$TMP/data" > "$TMP/ctr/podman/c/$VM/rw-binds"
    echo exited > "$TMP/ctr/podman/c/$VM/state"
    probe_ssh() { echo ok; }
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "Warning: $TMP/data is shared writable, and Podman runs as root here"
    assert_contains "$(cmd_status 2>&1)" "Unsafe:     $TMP/data is shared writable, and Podman runs as root here"
}

# Review L4: when the tool does not say whether it maps ids, create refuses (fail closed)
# and start and status say that it could not be asked
test_a_tool_that_does_not_say_whether_it_maps_ids() {
    ctr_stub docker
    libvirt_stub
    mkdir "$TMP/data"
    touch "$TMP/ctr/docker/ids-unknown"
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_MOUNTS="source=$TMP/data,target=/data"
    assert_fails cmd_create --backend docker
    assert_contains "$(cat "$TMP/out")" "Cannot share $TMP/data writable: devvm could not ask Docker whether it maps the ids of its containers (docker info failed)"
    container docker $VM
    echo "$TMP/data" > "$TMP/ctr/docker/c/$VM/rw-binds"
    echo exited > "$TMP/ctr/docker/c/$VM/state"
    probe_ssh() { echo ok; }
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "Warning: $TMP/data is shared writable, and devvm could not ask Docker whether it maps"
    assert_contains "$(cmd_status 2>&1)" "Unsafe:     $TMP/data is shared writable, and devvm could not ask Docker"
}

# A Docker machine made before N10 with a writable folder: start warns and starts it
# (the principal, 2026-12-15: "168 warn"), status says why
test_a_docker_machine_with_a_writable_folder_starts_with_a_warning() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    echo "$TMP/repo" > "$TMP/ctr/docker/c/$VM/rw-binds"
    echo exited > "$TMP/ctr/docker/c/$VM/state"
    . "$DEVVM" -n $VM
    probe_ssh() { echo ok; }
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_contains "$out" "Warning: $TMP/repo is shared writable, and Docker cannot map"
    assert_contains "$out" "$PROG -n $VM destroy"
    assert_eq "$(cat "$TMP/ctr/docker/c/$VM/state")" running "state after start"
    assert_contains "$(cmd_status 2>&1)" "Unsafe:     $TMP/repo is shared writable, and Docker cannot map"
    # Read-only: no warning
    cmd_stop > /dev/null
    : > "$TMP/ctr/docker/c/$VM/rw-binds"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_not_contains "$out" "Warning:"
    assert_not_contains "$(cmd_status 2>&1)" "Unsafe:"
}

test_the_image_is_reused() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    podman rm -f $VM > /dev/null
    : > "$TMP/ctr/podman/calls"
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    assert_not_contains "$(cat "$TMP/ctr/podman/calls")" "build"
}

# Decision 10: no Docker inside a container, said by create
# --- The image per short name, and an OCI reference (decision 5, task 1.4)

# Every short name of the table names its container image too
test_every_short_name_has_a_container_image() {
    . "$DEVVM"
    local n
    for n in $(image_names); do
        container_image_entry "$n" || fail "no container image for $n"
        [[ $CONTAINER_BASE == */*:* ]] || fail "$n: $CONTAINER_BASE"
        assert_eq "$CONTAINER_IMAGE_STEM" "localhost/devvm-${n/:/-}"
    done
}
test_a_short_name_builds_from_its_container_image() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    out=$(cmd_create --backend podman --image rocky:9 2>&1) || fail "create failed: $out"
    local calls
    calls=$(grep '^build ' "$TMP/ctr/podman/calls")
    assert_contains "$calls" "BASE=docker.io/rockylinux/rockylinux:9"
    assert_contains "$calls" "-t localhost/devvm-rocky-9:"
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM/image")" localhost/devvm-rocky-9:
    # The family's admin group, from the table
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM"/seed/user-data)" "groups: [wheel, docker, adm]"
    # Another short name is another image
    podman rm -f $VM > /dev/null
    DEVVM_IMAGE=ubuntu:24.04
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    assert_contains "$(grep '^build ' "$TMP/ctr/podman/calls")" "BASE=docker.io/library/ubuntu:24.04"
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM"/seed/user-data)" "groups: [sudo, docker, adm]"
}
test_an_oci_reference_is_the_base_of_the_build() {
    ctr_stub docker
    libvirt_stub
    echo "rocky rhel centos fedora" > "$TMP/ctr/docker/os-release"
    . "$DEVVM" -n $VM
    create_stubs
    out=$(cmd_create --backend docker --image quay.io/example/el:9 2>&1) || fail "create failed: $out"
    assert_contains "$(grep '^build ' "$TMP/ctr/docker/calls")" "BASE=quay.io/example/el:9"
    assert_contains "$(cat "$TMP/ctr/docker/c/$VM/image")" localhost/devvm-oci:
    assert_contains "$(cat "$TMP/ctr/docker/c/$VM"/seed/user-data)" "groups: [wheel, docker, adm]"
}
test_an_oci_image_of_another_family_is_refused() {
    ctr_stub podman
    libvirt_stub
    echo "alpine" > "$TMP/ctr/podman/os-release"
    . "$DEVVM" -n $VM
    create_stubs
    assert_fails cmd_create --backend podman --image docker.io/library/alpine:3
    assert_contains "$(cat "$TMP/out")" "alpine"
    assert_contains "$(cat "$TMP/out")" "Debian, Ubuntu or Rocky"
    [ ! -e "$TMP/ctr/podman/c/$VM" ] || fail "a container was made"
}
test_a_spec_a_container_cannot_use_is_refused_before_anything_is_made() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    assert_fails cmd_create --backend podman --image "https://example.org/x.qcow2#sha256=$(printf '0%.0s' {1..64})&family=debian"
    assert_contains "$(cat "$TMP/out")" "for the libvirt backend only"
    assert_fails cmd_create --backend podman --image debian:12
    assert_contains "$(cat "$TMP/out")" "debian:13"
    assert_fails cmd_create --backend podman --image 'Docker.io/x;y'
    assert_contains "$(cat "$TMP/out")" "OCI image reference"
    assert_not_contains "$(cat "$TMP/ctr/podman/calls")" "build"
    assert_not_contains "$(cat "$TMP/ctr/podman/calls")" "create"
}
# create --from takes an OCI reference for a container, and keeps it with the definition
test_create_from_takes_an_oci_reference_for_a_container() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails create_from_remote --from https://example.invalid/r --image docker.io/library/debian:13
    assert_contains "$(cat "$TMP/out")" "needs --backend podman or docker"
    git_q init -q -b main "$TMP/r"
    git_q -C "$TMP/r" commit -q --allow-empty -m one
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
    create_vm_from_definition() { :; }
    cmd_create --trust-unread-definition --no-agent --from "$TMP/r.git" --work https://example.invalid/w --backend podman \
        --image docker.io/library/debian:13 > "$TMP/out" 2>&1 || fail "create --from failed: $(cat "$TMP/out")"
    assert_eq "$(grep '^image=' "$TMP/pool/$VM.definition/source")" image=docker.io/library/debian:13
}
# The default DEVVM_PACKAGES names @docker, which a container leaves out
test_the_default_packages_get_no_docker_in_a_container() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    out=$(cmd_create --backend podman --image rocky:10 2>&1) || fail "create failed: $out"
    assert_contains "$out" "left out @docker"
    local ud
    ud=$(cat "$TMP/ctr/podman/c/$VM"/seed/user-data)
    assert_not_contains "$ud" "docker-ce"
    assert_not_contains "$ud" "yum_repos"
    assert_contains "$ud" "  - git"
}
test_docker_packages_are_left_out_of_a_container() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_PACKAGES="git docker.io curl docker-compose docker-buildx"
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    assert_contains "$out" "left out docker.io docker-compose docker-buildx"
    ud=$(cat "$TMP/ctr/podman/c/$VM"/seed/user-data)
    assert_contains "$ud" "  - curl"
    assert_not_contains "$ud" "docker.io"
}

# A start that fails leaves no container behind, so that create can be run again
test_a_failed_create_removes_its_container() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    touch "$TMP/ctr/podman/fail-start"
    assert_fails cmd_create --backend podman
    [ ! -e "$TMP/ctr/podman/c/$VM" ] || fail "the container is left"
}

# The size of a container: cores and memory, no disk; the site's disk limit is not in the way
test_a_container_has_no_disk_size() {
    ctr_stub podman
    libvirt_stub
    echo DEVVM_MAX_DISK_GB=10 >> "$HOME/.config/devvm/site.env"
    . "$DEVVM" -n $VM
    create_stubs
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    assert_not_contains "$out" "disk:"
}

# --- Using a container (decisions 3 and 9)

test_ip_ssh_and_git_use_the_published_port() {
    ctr_stub podman
    libvirt_stub
    container podman $VM
    ssh_stub
    run_devvm -n $VM ip
    assert_eq "$(cat "$TMP/out")" "127.0.0.1:4022"
    run_devvm -n $VM ssh true
    assert_eq "$RC" 0 "ssh: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/connected")" "-p 4022 dev@127.0.0.1"
    . "$DEVVM" -n $VM
    env() { echo "env $*" >> "$TMP/connected"; }
    vm_git fetch "dev@127.0.0.1:repo"
    assert_contains "$(tail -n 1 "$TMP/connected")" "-p 4022"
}

test_a_stopped_container_has_no_address() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    echo exited > "$TMP/ctr/docker/c/$VM/state"
    run_devvm -n $VM ip
    [ "$RC" != 0 ] || fail "ip went on"
    assert_contains "$(cat "$TMP/out")" "$VM is shut off, see: devvm start"
}

test_status_of_a_container() {
    ctr_stub podman
    libvirt_stub
    container podman $VM devvm.gpu=all
    run_devvm -n $VM status
    assert_eq "$RC" 0 "status: $(cat "$TMP/out")"
    for a in "Backend:    Podman container" "State:      running" "IP:         127.0.0.1:4022" \
        "Size:       2 cores, 2048 MB memory" "GPU:        all" "Snapshots:  not offered for containers"; do
        assert_contains "$(cat "$TMP/out")" "$a"
    done
    # A container is no VM (hallway test of 2026-12-12)
    assert_contains "$(head -n 1 "$TMP/out")" "Machine:    $VM"
    # -v: a summary and the command for the rest, not the tool's whole inspect
    run_devvm -n $VM status -v
    assert_eq "$RC" 0 "status -v: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "All details: podman inspect $VM"
    assert_contains "$(cat "$TMP/ctr/podman/calls")" "inspect --format Container:"
    grep -qx "inspect $VM" "$TMP/ctr/podman/calls" && fail "the whole inspect was printed: $(cat "$TMP/out")"
    # Outside a checkout (bash stopped on the unset name of the work repository)
    cd "$TMP"
    run_devvm -n $VM status
    assert_eq "$RC" 0 "status outside a checkout: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Workspace:  none shared"
}

# Bug 4: setup-dev's next steps name no snapshot or reset for a container
test_setup_dev_names_no_snapshot_for_a_container() {
    ctr_stub podman
    libvirt_stub
    container podman $VM
    . "$DEVVM" -n $VM
    out=$(setup_dev_next)
    assert_contains "$out" "$PROG -n $VM ssh"
    assert_not_contains "$out" snapshot
    assert_not_contains "$out" reset
}

# Bug 5: hints repeat -n NAME (N5), and the advice to make a VM names another name
test_hints_on_a_container_repeat_the_name() {
    ctr_stub podman
    libvirt_stub
    container podman $VM
    run_devvm -n $VM save
    [ "$RC" != 0 ] || fail "save went on"
    assert_contains "$(cat "$TMP/out")" "devvm -n $VM stop"
    assert_contains "$(cat "$TMP/out")" "make a VM of another name: devvm -n NAME create --backend libvirt"
    . "$DEVVM" -n $VM
    require_ip() { echo 127.0.0.1:4022; }
    probe_ssh() { echo ok; }
    vm_ssh() { :; }
    out=$(cmd_wait 2>&1)
    assert_contains "$out" "To watch: $PROG -n $VM ssh sudo tail"
}

# The ssh -A refusal recommends push and fetch only where they work
test_the_ssh_a_refusal_fits_a_shared_checkout() {
    ctr_stub podman
    libvirt_stub
    container podman $VM "devvm.workspace.host=$TMP/repo" devvm.workspace.guest=/workspaces/repo
    ssh_stub
    run_devvm -n $VM ssh -A true
    [ "$RC" != 0 ] || fail "ssh -A went on"
    assert_not_contains "$(cat "$TMP/out")" "push and"
    assert_contains "$(cat "$TMP/out")" "shares the checkout $TMP/repo"
}

# The surprise of the hallway test: a duplicate made by hand is marked in ls -a
test_ls_marks_a_name_held_twice() {
    ctr_stub podman docker
    libvirt_stub
    container podman twice
    container docker twice
    run_devvm ls -a
    assert_eq "$RC" 0 "ls: $(cat "$TMP/out")"
    assert_eq "$(grep -c "twice.*also a" "$TMP/out")" 2 "marked rows: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "also a Docker container"
    assert_contains "$(cat "$TMP/out")" "also a Podman container"
}

# Ctrl-C during create: before the first start the container goes; after it, the machine
# provisions on, and create says how to go on. The test sends TERM, which create traps with
# INT: tests/run.sh starts each file in the background, where INT is ignored, and bash 5.3
# (Ubuntu 26.04) then keeps it ignored despite the trap
test_an_interrupted_create_says_how_to_go_on() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    cmd_wait() { kill -TERM "$BASHPID"; sleep 2; }
    out=$( (cmd_create --backend podman) 2>&1) && fail "create went on: $out"
    assert_contains "$out" "create of $VM was interrupted while it provisions"
    assert_contains "$out" "$PROG -n $VM wait"
    assert_contains "$out" "$PROG -n $VM destroy"
    [ -e "$TMP/ctr/podman/c/$VM" ] || fail "the started container went"
    rm -rf "${TMP:?}/ctr/podman/c/$VM"
    create_stubs
    ctr_cp_interrupts() { kill -TERM "$BASHPID"; sleep 2; }
    ctool() { if [ "$2" = cp ]; then ctr_cp_interrupts; fi; as_user "$@"; }
    out=$( (cmd_create --backend podman) 2>&1) && fail "create went on: $out"
    assert_contains "$out" "Removed the container $VM that this run made"
    [ ! -e "$TMP/ctr/podman/c/$VM" ] || fail "the container is left"
}

test_start_and_stop_a_container() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    . "$DEVVM" -n $VM
    probe_ssh() { echo ok; }
    out=$(cmd_stop 2>&1) || fail "stop failed: $out"
    assert_eq "$(cat "$TMP/ctr/docker/c/$VM/state")" exited "state after stop"
    assert_contains "$out" "$VM is shut off"
    out=$(cmd_start 2>&1) || fail "start failed: $out"
    assert_eq "$(cat "$TMP/ctr/docker/c/$VM/state")" running "state after start"
    assert_contains "$out" "$VM is up, at 198.51.100.2:22"
    out=$(cmd_start 2>&1)
    assert_contains "$out" "already running"
}

# Review 1, finding 3: a container whose first process ends at once says why
test_a_container_that_stops_at_start_shows_its_last_words() {
    ctr_stub podman
    libvirt_stub
    container podman $VM
    echo exited > "$TMP/ctr/podman/c/$VM/state"
    echo "devvm-start: no SSH host key, so sshd cannot start" > "$TMP/ctr/podman/exits-at-start"
    ssh_stub
    ssh() { local a; for a; do [ "$a" != -G ] || exec /usr/bin/ssh "$@"; done; echo "Connection refused" >&2; return 255; }
    export -f ssh
    run_devvm -n $VM start
    [ "$RC" != 0 ] || fail "start went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$VM is shut off"
    assert_contains "$(cat "$TMP/out")" "no SSH host key"
    assert_contains "$(cat "$TMP/ctr/podman/calls")" "logs --tail 5 $VM"
}

test_destroy_removes_the_container_and_its_volumes() {
    ctr_stub podman
    libvirt_stub
    container podman $VM devvm.volumes=$VM-cache
    : > "$TMP/pool/$VM.known_hosts"
    : > "$TMP/pool/$VM.hostkey"
    run_devvm -n $VM destroy -y
    assert_eq "$RC" 0 "destroy: $(cat "$TMP/out")"
    [ ! -e "$TMP/ctr/podman/c/$VM" ] || fail "the container is left"
    assert_contains "$(cat "$TMP/ctr/podman/calls")" "volume rm $VM-cache"
    [ ! -e "$TMP/pool/$VM.known_hosts" ] || fail "known_hosts is left"
    [ -e "$TMP/pool/$VM.hostkey" ] || fail "the host key of an ordinary machine went"
}

# Review 1, finding 2: a Docker machine is reached at its own address, on its network,
# which destroy and a failed create remove
test_a_docker_machine_on_its_own_network() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    run_devvm -n $VM ip
    assert_eq "$(cat "$TMP/out")" "198.51.100.2:22"
    run_devvm -n $VM destroy -y
    assert_eq "$RC" 0 "destroy: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/ctr/docker/calls")" "network rm devvm-$VM"
    . "$DEVVM" -n $VM
    create_stubs
    touch "$TMP/ctr/docker/fail-start"
    assert_fails cmd_create --backend docker
    assert_contains "$(tail -n 3 "$TMP/ctr/docker/calls")" "network rm devvm-$VM"
}

test_prune_removes_devvm_images_no_container_uses() {
    ctr_stub podman
    LIBVIRT=no libvirt_stub
    container podman $VM
    printf '%s\n' localhost/devvm-debian-13:x localhost/devvm-debian-13:old > "$TMP/ctr/podman/images"
    run_devvm -n $VM prune
    assert_eq "$RC" 0 "prune: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "delete podman image localhost/devvm-debian-13:old"
    assert_contains "$(cat "$TMP/out")" "keep   podman image localhost/devvm-debian-13:x"
    assert_eq "$(cat "$TMP/ctr/podman/images")" localhost/devvm-debian-13:x "images left"
}

# --- What containers do not offer (decision 10; E92, E93)

test_snapshots_reset_and_save_are_refused() {
    ctr_stub podman
    libvirt_stub
    container podman $VM
    for cmd in snapshot "snapshot -l" reset save; do
        # shellcheck disable=SC2086  # the command's words
        run_devvm -n $VM $cmd
        [ "$RC" != 0 ] || fail "$cmd went on"
        assert_contains "$(cat "$TMP/out")" "$VM is a Podman container:"
        assert_contains "$(cat "$TMP/out")" "devvm -n NAME create --backend libvirt"
    done
}

test_test_without_no_reset_is_refused() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    . "$DEVVM" -n $VM
    DEVVM_TEST_COMMAND=true
    assert_fails cmd_test
    assert_contains "$(cat "$TMP/out")" "$VM is a Docker container: it cannot be reset"
    assert_contains "$(cat "$TMP/out")" "test --no-reset"
    vm_workspace() { echo /workspaces/repo; }
    vm_ssh() { echo "ssh $*"; }
    out=$(cmd_test --no-reset 2>&1) || fail "test --no-reset failed: $out"
    assert_contains "$out" 'cd\ /workspaces/repo\ \&\&\ true'
}

# --- Agent machines in containers (decision 11, E95)

test_the_agent_mark_is_a_label_read_at_start_up() {
    ctr_stub podman
    libvirt_stub
    container podman $VM devvm.agent=1
    ssh_stub
    echo DEVVM_SSH_FORWARD_AGENT=1 >> "$HOME/.config/devvm/site.env"
    run_devvm -n $VM ssh -A true
    [ "$RC" != 0 ] || fail "ssh -A went on"
    assert_contains "$(cat "$TMP/out")" "$VM is an agent machine"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
    run_devvm -n $VM status
    assert_contains "$(cat "$TMP/out")" "Kind:       agent machine"
}

test_an_unreadable_label_stops_devvm() {
    ctr_stub podman
    libvirt_stub
    container podman $VM devvm.agent=1
    # The list answers, the read of the labels fails
    ctr() {
        if [ "$2" = inspect ]; then echo "Error: storage is broken" >&2; return 125; fi
        [ "$1" = podman ] || return 127
        shift
        [ "$1" != ps ] || echo ctr-vm
    }
    export -f ctr
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "status went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Cannot read whether $VM is an agent machine"
}

# Review 1, finding 1: a tool that fails once must not let a later lookup find a machine
# whose mark start-up did not read. Podman's list fails at its Nth call, answers otherwise.
podman_fails_at() {   # N
    echo 0 > "$TMP/ps-count"
    ctr() {
        local n
        if [ "$1" = podman ] && [ "$2" = ps ]; then
            n=$(( $(cat "$TMP/ps-count") + 1 )); echo "$n" > "$TMP/ps-count"
            if [ "$n" = "$(cat "$TMP/ps-fails-at")" ]; then echo "Error: cannot connect" >&2; return 125; fi
        fi
        ctr_real "$@"
    }
    echo "$1" > "$TMP/ps-fails-at"
    export -f ctr ctr_real
}
test_a_tool_that_fails_once_does_not_unmark_an_agent_machine() {
    ctr_stub podman
    libvirt_stub
    eval "ctr_real() $(declare -f ctr | tail -n +2)"
    container podman $VM devvm.agent=1
    ssh_stub
    echo DEVVM_SSH_FORWARD_AGENT=1 >> "$HOME/.config/devvm/site.env"
    local n
    for n in 1 2 3; do
        podman_fails_at "$n"
        rm -f "$TMP/connected"
        run_devvm -n $VM ssh -A true
        [ "$RC" != 0 ] || fail "ssh -A went on with the list failing at call $n: $(cat "$TMP/out")"
        [ ! -e "$TMP/connected" ] || fail "connected with the list failing at call $n: $(cat "$TMP/connected")"
    done
    # A failure after start-up stops devvm and says why
    podman_fails_at 2
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "status went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Podman answered when devvm started and failed now"
    # A tool that fails at start-up is left out for the whole run: the machine is not found
    podman_fails_at 1
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "status went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "No VM $VM"
}

test_create_from_a_remote_records_the_backend() {
    ctr_stub docker
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails create_from_remote --from https://example.invalid/r --backend lxc
    assert_contains "$(cat "$TMP/out")" "--backend takes libvirt, podman or docker"
    # Review 1, finding 6: the backend reaches the stored definition's source, from the
    # option and from DEVVM_BACKEND, and the remote's .devvm/ does not choose it
    git_q init -q -b main "$TMP/r"
    mkdir "$TMP/r/.devvm"
    echo 'DEVVM_BACKEND=libvirt' > "$TMP/r/.devvm/config.env"
    git_q -C "$TMP/r" add -A
    git_q -C "$TMP/r" commit -q -m one
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
    create_vm_from_definition() { :; }
    cmd_create --trust-unread-definition --no-agent --from "$TMP/r.git" --work https://example.invalid/w --backend docker \
        > "$TMP/out" 2>&1 || fail "create --from failed: $(cat "$TMP/out")"
    assert_eq "$(grep '^backend=' "$TMP/pool/$VM.definition/source")" backend=docker
    rm -rf "${TMP:?}/pool/$VM.definition"
    DEVVM_BACKEND=podman cmd_create --trust-unread-definition --no-agent --from "$TMP/r.git" --work https://example.invalid/w \
        > "$TMP/out" 2>&1 || fail "create --from failed: $(cat "$TMP/out")"
    assert_eq "$(grep '^backend=' "$TMP/pool/$VM.definition/source")" backend=podman
}

# The create of a stored definition takes the recorded backend, whatever DEVVM_BACKEND says
test_the_create_of_a_definition_takes_its_backend() {
    ctr_stub podman
    libvirt_stub
    mkdir -p "$TMP/pool/$VM.definition/.devvm"
    printf '%s\n' "remote=https://example.invalid/r" "commit=0123456789012345678901234567890123456789" \
        "work=https://example.invalid/w" "branch=" "repo=w" agent=0 backend=podman > "$TMP/pool/$VM.definition/source"
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_BACKEND=libvirt
    # The clone in the machine fails here (no sshd); the container is made first
    out=$(cmd_create 2>&1) || true
    [ -e "$TMP/ctr/podman/c/$VM/args" ] || fail "no Podman container: $out"
}

# Review 1, finding 4: under sudo, the seed folder and its files are the user's, whose
# podman or docker cp reads them
test_the_seed_is_written_as_the_user() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    as_user() { echo "$*" >> "$TMP/as-user"; "$@"; }
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    assert_contains "$(cat "$TMP/as-user")" "mktemp -d"
    # Review 2, finding 2: the seed's own files, not only known_hosts
    grep -q '^tee .*/user-data$' "$TMP/as-user" || fail "user-data not written as the user: $(cat "$TMP/as-user")"
    grep -q '^tee .*/meta-data$' "$TMP/as-user" || fail "meta-data not written as the user: $(cat "$TMP/as-user")"
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM/seed/user-data")" "ed25519_private"
    # Review 2, finding 3: the private host key is readable by its owner only, also once
    # copied into the container
    assert_eq "$(stat -c %a "$TMP/ctr/podman/c/$VM/seed/user-data")" 600 "mode of user-data"
}
# Docker's "Successfully copied" stays out of create's output; a failed copy shows the
# tool's words (uellue-bot/devvm#30)
test_a_docker_create_keeps_the_copy_report_back() {
    ctr_stub docker
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    out=$(cmd_create --backend docker 2>&1) || fail "create failed: $out"
    assert_not_contains "$out" "Successfully copied"
    docker rm -f $VM > /dev/null
    touch "$TMP/ctr/docker/fail-cp"
    out=$( (cmd_create --backend docker) 2>&1) && fail "create went on: $out"
    assert_contains "$out" "no space left on device"
    assert_contains "$out" "Cannot copy the seed into $VM"
}

# Review 2, finding 1: a Docker create names the FORWARD policy's risk when it is not
# DROP, and how to check when devvm cannot read it; Podman's create says nothing of it
test_a_docker_create_names_the_forward_policy() {
    ctr_stub docker podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    iptables() { echo "-P FORWARD ACCEPT"; }
    out=$(cmd_create --backend docker 2>&1) || fail "create failed: $out"
    assert_contains "$out" "FORWARD policy is ACCEPT, not DROP"
    docker rm -f $VM > /dev/null
    iptables() { echo "iptables: Permission denied (you must be root)." >&2; return 4; }
    out=$(cmd_create --backend docker 2>&1) || fail "create failed: $out"
    assert_contains "$out" "sudo iptables -S FORWARD"
    docker rm -f $VM > /dev/null
    iptables() { printf '%s\n' "-P FORWARD DROP" "-A FORWARD -j DOCKER-USER"; }
    out=$(cmd_create --backend docker 2>&1) || fail "create failed: $out"
    assert_not_contains "$out" "FORWARD"
    docker rm -f $VM > /dev/null
    iptables() { echo "-P FORWARD ACCEPT"; }
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    assert_not_contains "$out" "FORWARD"
}
# Review 2, finding 4a, and bug 1 of the hallway test of 2026-12-12: while an installed
# tool does not answer, create refuses, as it cannot check the name there; the way on
# names the setting that leaves the tool out on purpose (the lean of item 98)
test_create_refuses_while_a_tool_does_not_answer() {
    ctr_stub podman docker
    libvirt_stub
    container docker $VM
    touch "$TMP/ctr/docker/unreachable"
    for b in podman libvirt; do
        run_devvm -n $VM create --backend $b
        [ "$RC" != 0 ] || fail "create --backend $b went on: $(cat "$TMP/out")"
        assert_contains "$(cat "$TMP/out")" "Docker did not answer, so devvm cannot check that it has no machine named $VM; nothing was made"
        assert_contains "$(cat "$TMP/out")" "permission denied"
        assert_contains "$(cat "$TMP/out")" "DEVVM_CONTAINER_TOOLS=podman"
        assert_not_contains "$(cat "$TMP/ctr/podman/calls")" create
    done
    # The way on: Docker left out on purpose
    echo DEVVM_CONTAINER_TOOLS=podman >> "$HOME/.config/devvm/site.env"
    : > "$TMP/ctr/docker/calls"
    . "$DEVVM" -n $VM
    container_tools_probe
    create_stubs
    out=$(cmd_create --backend podman 2>&1) || fail "create failed: $out"
    [ -e "$TMP/ctr/podman/c/$VM" ] || fail "no container made"
    [ ! -s "$TMP/ctr/docker/calls" ] || fail "Docker was asked: $(cat "$TMP/ctr/docker/calls")"
}

# Both tools silent: the way on leaves both out (review 3, L2)
test_the_way_on_leaves_every_silent_tool_out() {
    ctr_stub podman docker
    libvirt_stub
    touch "$TMP/ctr/docker/unreachable" "$TMP/ctr/podman/unreachable"
    run_devvm -n $VM create --backend libvirt
    [ "$RC" != 0 ] || fail "create went on"
    assert_contains "$(cat "$TMP/out")" "Or leave Podman Docker out"
    assert_contains "$(cat "$TMP/out")" 'DEVVM_CONTAINER_TOOLS="" in'
}

# A tool left out by DEVVM_CONTAINER_TOOLS (site.env or the environment) is not asked:
# ls says so, and create --backend of it refuses
test_a_tool_left_out_is_not_asked() {
    ctr_stub podman docker
    libvirt_stub
    container docker d-one
    container podman p-one
    echo DEVVM_CONTAINER_TOOLS=podman >> "$HOME/.config/devvm/site.env"
    run_devvm ls -a
    assert_eq "$RC" 0 "ls: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" p-one
    assert_not_contains "$(cat "$TMP/out")" d-one
    assert_contains "$(cat "$TMP/out")" "Docker: left out by DEVVM_CONTAINER_TOOLS"
    [ ! -s "$TMP/ctr/docker/calls" ] || fail "Docker was asked: $(cat "$TMP/ctr/docker/calls")"
    run_devvm -n $VM create --backend docker
    [ "$RC" != 0 ] || fail "create went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Docker is left out by DEVVM_CONTAINER_TOOLS"
    [ ! -e "$TMP/ctr/docker/c/$VM" ] || fail "a container was made"
    # The environment beats site.env, as for other settings
    DEVVM_CONTAINER_TOOLS="podman docker" run_devvm ls -a
    assert_contains "$(cat "$TMP/out")" d-one
    # A project's config.env neither sets it nor is named as its origin
    mkdir -p .devvm
    echo "DEVVM_CONTAINER_TOOLS='podman docker'" > .devvm/config.env
    run_devvm ls -a
    assert_not_contains "$(cat "$TMP/out")" d-one
    assert_contains "$(cat "$TMP/out")" "DEVVM_CONTAINER_TOOLS ($HOME/.config/devvm/site.env)"
    rm -r .devvm
    DEVVM_CONTAINER_TOOLS="podman lxc" run_devvm ls -a
    [ "$RC" != 0 ] || fail "ls went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "DEVVM_CONTAINER_TOOLS (set in the environment) takes podman and docker, not: lxc"
}

# Bug 6: the remedy for a Docker that does not answer fits the user's groups
test_the_remedy_for_docker_fits_the_groups() {
    ctr_stub docker
    libvirt_stub
    touch "$TMP/ctr/docker/unreachable"
    . "$DEVVM" -n $VM
    create_stubs
    id() { if [ "${1:-}" = -nG ]; then echo "users libvirt"; else command id "$@"; fi; }
    assert_fails cmd_create --backend docker
    assert_contains "$(cat "$TMP/out")" "sudo usermod -aG docker"
    # In the group, but not this session
    id() { if [ "${1:-}" = -nG ] && [ -n "${2:-}" ]; then echo "users docker"; elif [ "${1:-}" = -nG ]; then echo users; else command id "$@"; fi; }
    assert_fails cmd_create --backend docker
    assert_not_contains "$(cat "$TMP/out")" "usermod"
    assert_contains "$(cat "$TMP/out")" "log in again"
    # In the group: the daemon itself does not answer
    id() { if [ "${1:-}" = -nG ]; then echo "users docker"; else command id "$@"; fi; }
    assert_fails cmd_create --backend docker
    assert_not_contains "$(cat "$TMP/out")" "usermod"
    assert_contains "$(cat "$TMP/out")" "Docker's daemon itself does not answer"
}

# Bug 7: a machine of a tool that does not answer is not reported as missing alone
test_a_machine_of_a_tool_that_does_not_answer_is_said_so() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    touch "$TMP/ctr/docker/unreachable"
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "status went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Docker did not answer, so its machines are not seen: permission denied"
}

# Bug 2: a libvirt that does not answer hides only its own VMs, as a container tool does
unreachable_libvirt() {   # [once]: fails at the first list only
    [ -z "${1:-}" ] || touch "$TMP/list-fails-once"
    eval "virsh_real() $(declare -f virsh | tail -n +2)"
    virsh() {
        local a
        for a; do
            [ "$a" = list ] || continue
            if [ ! -e "$TMP/list-fails-once" ] || [ ! -e "$TMP/list-failed" ]; then
                touch "$TMP/list-failed"
                echo "error: failed to connect to the hypervisor" >&2
                [ ! -e "$TMP/libvirt-down" ] ||
                    echo "error: Failed to connect socket to '/var/run/libvirt/libvirt-sock': No such file or directory" >&2
                return 1
            fi
        done
        virsh_real "$@"
    }
    export -f virsh virsh_real
}
test_an_unreachable_libvirt_hides_only_its_vms() {
    ctr_stub podman
    libvirt_stub
    unreachable_libvirt
    container podman a-pod
    echo $VM > "$TMP/vms"
    run_devvm ls -a
    # ls lists what answered and fails, as distros' ls does for a libvirt that does not
    # answer (its hallway test of 2026-12-12, bug 5)
    [ "$RC" != 0 ] || fail "ls exited 0: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" a-pod
    assert_contains "$(cat "$TMP/out")" "libvirt (qemu:///system) did not answer, so its VMs are not listed: error: failed to connect"
    assert_not_contains "$(cat "$TMP/out")" "systemctl"
    run_devvm -n a-pod ip
    assert_eq "$RC" 0 "ip: $(cat "$TMP/out")"
    assert_eq "$(cat "$TMP/out")" "127.0.0.1:4022"
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "status went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "libvirt (qemu:///system) did not answer, so its VMs are not seen"
    run_devvm -n new-one create --backend podman
    [ "$RC" != 0 ] || fail "create went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "libvirt (qemu:///system) did not answer, so devvm cannot check that it has no machine named new-one"
    [ ! -e "$TMP/ctr/podman/c/new-one" ] || fail "a container was made"
}
# The checkout's VM may be one of libvirt's that ls cannot see: no "create it" line then
# (review 4 of the change, finding 3)
test_ls_with_a_silent_libvirt_does_not_offer_create() {
    ctr_stub podman
    libvirt_stub
    unreachable_libvirt
    run_devvm ls
    [ "$RC" != 0 ] || fail "ls exited 0: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "did not answer, so its VMs are not listed"
    assert_not_contains "$(cat "$TMP/out")" "for this checkout yet"
}
# libvirt installed but not running, found by the probe at start-up: every message that
# says libvirt did not answer names the command that starts it, as distros' messages do
# for a libvirt asked later (its hallway test of 2026-12-12, bug 4): one probe, one hint
test_a_libvirt_that_is_not_running_at_start_up_names_how_to_start_it() {
    ctr_stub podman
    libvirt_stub
    unreachable_libvirt
    touch "$TMP/libvirt-down"
    container podman a-pod
    echo $VM > "$TMP/vms"
    run_devvm ls -a
    [ "$RC" != 0 ] || fail "ls exited 0: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" a-pod
    assert_contains "$(cat "$TMP/out")" "libvirt is installed but not running"
    assert_contains "$(cat "$TMP/out")" "    sudo systemctl start"
    run_devvm -n $VM status
    [ "$RC" != 0 ] || fail "status went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "    sudo systemctl start"
    run_devvm -n new-one create --backend podman
    [ "$RC" != 0 ] || fail "create went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "    sudo systemctl start"
    run_devvm -n new-vm create --backend libvirt
    [ "$RC" != 0 ] || fail "create went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "    sudo systemctl start"
}
# Review 1, finding 1 kept closed for libvirt: a libvirt that does not answer at start-up
# and answers later is not asked later, so its VM is never taken for an ordinary one
test_a_libvirt_that_answers_later_is_not_asked() {
    ctr_stub podman
    libvirt_stub
    unreachable_libvirt once
    echo $VM > "$TMP/vms"
    ssh_stub
    echo DEVVM_SSH_FORWARD_AGENT=1 >> "$HOME/.config/devvm/site.env"
    run_devvm -n $VM ssh -A true
    [ "$RC" != 0 ] || fail "ssh went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "did not answer"
    [ ! -e "$TMP/connected" ] || fail "connected: $(cat "$TMP/connected")"
}
# Review 2, finding 4b: the definition of a machine made from a remote stays when a tool
# that did not answer at start-up holds the machine now, or still does not answer
test_from_cleanup_asks_every_tool_again() {
    ctr_stub podman
    libvirt_stub
    touch "$TMP/ctr/podman/unreachable"
    . "$DEVVM" -n $VM
    container_tools_probe
    FROM_DEF_MADE=1 FROM_TMP_REF='' FROM_TMP_DIR=''
    mkdir -p "$TMP/pool/$VM.definition"
    from_cleanup
    [ -d "$TMP/pool/$VM.definition" ] || fail "removed while Podman did not answer"
    rm "$TMP/ctr/podman/unreachable"
    container podman $VM
    from_cleanup
    [ -d "$TMP/pool/$VM.definition" ] || fail "removed while Podman holds $VM"
    rm -rf "${TMP:?}/ctr/podman/c/$VM"
    from_cleanup
    [ ! -d "$TMP/pool/$VM.definition" ] || fail "kept without a machine"
}
# Review 2, finding 6: Docker publishes no port; the message names the address
test_a_docker_machine_without_an_address_says_so() {
    ctr_stub docker
    libvirt_stub
    container docker $VM
    touch "$TMP/ctr/docker/no-ip"
    . "$DEVVM" -n $VM
    assert_fails require_ip
    assert_contains "$(cat "$TMP/out")" "No address of $VM on its network devvm-$VM"
    assert_not_contains "$(cat "$TMP/out")" "published"
}

# Review 1, finding 5: -v SRC:DST[:ro] cannot hold a ':' (or a ',' for --mount), and a
# target ending in :U would be taken as Podman's option that chowns the source
test_a_path_with_a_colon_is_refused_for_a_container() {
    ctr_stub podman
    libvirt_stub
    mkdir -p "$TMP/a:b" "$TMP/plain"
    . "$DEVVM" -n $VM
    create_stubs
    for m in "source=$TMP/a:b,target=/x" "source=$TMP/plain,target=/x:U"; do
        DEVVM_MOUNTS=$m
        assert_fails cmd_create --backend podman
        assert_contains "$(cat "$TMP/out")" "cannot be shared into a container"
        # Before the size is shown, with the way on (hallway test of 2026-12-12)
        assert_not_contains "$(cat "$TMP/out")" "Size of"
        assert_contains "$(cat "$TMP/out")" "DEVVM_MOUNTS"
        [ ! -e "$TMP/ctr/podman/c/$VM" ] || fail "a container was made for $m"
    done
    # The checkout itself
    DEVVM_MOUNTS=''
    git_q clone -q "$TMP/repo" "$TMP/w:s"
    cd "$TMP/w:s"
    . "$DEVVM" -n $VM
    create_stubs
    DEVVM_SHARE_WORKSPACE=1
    assert_fails cmd_create --backend podman
    assert_contains "$(cat "$TMP/out")" "cannot be shared into a container"
    assert_contains "$(cat "$TMP/out")" "DEVVM_SHARE_WORKSPACE=0"
    assert_not_contains "$(cat "$TMP/out")" "Size of"
}

# --- GPU (decision 12; E97 by stub, E98)

test_gpu_is_refused_for_a_vm() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    assert_fails cmd_create --gpu
    assert_contains "$(cat "$TMP/out")" "not offered for libvirt machines yet"
}

test_gpu_with_docker_needs_the_nvidia_runtime() {
    ctr_stub docker
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    nvidia-ctk() { return 127; }
    assert_fails cmd_create --backend docker --gpu
    assert_contains "$(cat "$TMP/out")" "nvidia-ctk runtime configure --runtime=docker"
    assert_contains "$(cat "$TMP/out")" "Install the NVIDIA Container Toolkit"
    [ ! -e "$TMP/ctr/docker/c/$VM" ] || fail "a container was made"
    # Bug 6: with the toolkit installed, only the step that is missing
    nvidia-ctk() { echo "NVIDIA Container Toolkit CLI version 1.20.2"; }
    assert_fails cmd_create --backend docker --gpu
    assert_contains "$(cat "$TMP/out")" "nvidia-ctk runtime configure --runtime=docker"
    assert_not_contains "$(cat "$TMP/out")" "Install the NVIDIA Container Toolkit"
    echo '{"nvidia":{"path":"nvidia-container-runtime"},"runc":{}}' > "$TMP/ctr/docker/runtimes"
    out=$(cmd_create --backend docker --gpu 2>&1) || fail "create failed: $out"
    assert_contains "$(cat "$TMP/ctr/docker/c/$VM/args")" "--gpus all"
    assert_contains "$(cat "$TMP/ctr/docker/c/$VM/labels")" "devvm.gpu=all"
}

test_gpu_with_podman_needs_a_cdi_specification() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    create_stubs
    nvidia-ctk() { return 127; }
    assert_fails cmd_create --backend podman --gpu
    assert_contains "$(cat "$TMP/out")" "nvidia-ctk cdi generate"
    assert_contains "$(cat "$TMP/out")" "Install the NVIDIA Container Toolkit"
    nvidia-ctk() { [ "$1" = cdi ] || { echo "version 1.20.2"; return; }; echo "INFO Found 0 CDI devices" >&2; }
    assert_fails cmd_create --backend podman --gpu
    assert_contains "$(cat "$TMP/out")" "nvidia-ctk cdi generate"
    assert_not_contains "$(cat "$TMP/out")" "Install the NVIDIA Container Toolkit"
    nvidia-ctk() { echo "INFO Found 2 CDI devices"; echo nvidia.com/gpu=0; echo nvidia.com/gpu=all; }
    out=$(cmd_create --backend podman --gpu 2>&1) || fail "create failed: $out"
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM/args")" "--device nvidia.com/gpu=all"
}

# Agent machines with the GPU (the principal, 2026-12-14, items 111, 115, 116): create
# --from takes --gpu for Podman and Docker and records it in the stored definition; a
# refusal comes before anything is fetched
test_create_from_a_remote_records_the_gpu() {
    ctr_stub podman
    libvirt_stub
    . "$DEVVM" -n $VM
    git_q init -q -b main "$TMP/r"
    git_q -C "$TMP/r" commit -q --allow-empty -m one
    git_q clone -q --bare "$TMP/r" "$TMP/r.git"
    create_vm_from_definition() { :; }
    from=(--trust-unread-definition --no-agent --from "$TMP/r.git" --work https://example.invalid/w)
    assert_fails cmd_create "${from[@]}" --backend libvirt --gpu
    assert_contains "$(cat "$TMP/out")" "not offered for libvirt machines yet"
    [ ! -e "$TMP/pool/$VM.definition" ] || fail "fetched before the refusal"
    nvidia-ctk() { return 127; }
    assert_fails cmd_create "${from[@]}" --backend podman --gpu
    assert_contains "$(cat "$TMP/out")" "nvidia-ctk cdi generate"
    [ ! -e "$TMP/pool/$VM.definition" ] || fail "fetched before the refusal"
    nvidia-ctk() { echo "INFO Found 2 CDI devices"; echo nvidia.com/gpu=0; echo nvidia.com/gpu=all; }
    cmd_create "${from[@]}" --backend podman --gpu > "$TMP/out" 2>&1 || fail "create --from failed: $(cat "$TMP/out")"
    assert_eq "$(grep '^gpu=' "$TMP/pool/$VM.definition/source")" gpu=1
    rm -rf "${TMP:?}/pool/$VM.definition"
    cmd_create "${from[@]}" --backend podman > "$TMP/out" 2>&1 || fail "create --from failed: $(cat "$TMP/out")"
    assert_eq "$(grep '^gpu=' "$TMP/pool/$VM.definition/source")" gpu=
}

# The create of a stored definition gives the machine the GPU where create --from recorded it
test_the_create_of_a_definition_takes_its_gpu() {
    ctr_stub podman
    libvirt_stub
    mkdir -p "$TMP/pool/$VM.definition/.devvm"
    printf '%s\n' "remote=https://example.invalid/r" "commit=0123456789012345678901234567890123456789" \
        "work=https://example.invalid/w" "branch=" "repo=w" agent=0 backend=podman gpu=1 > "$TMP/pool/$VM.definition/source"
    . "$DEVVM" -n $VM
    create_stubs
    nvidia-ctk() { echo "INFO Found 2 CDI devices"; echo nvidia.com/gpu=0; echo nvidia.com/gpu=all; }
    # The clone in the machine fails here (no sshd); the container is made first
    out=$(cmd_create 2>&1) || true
    assert_contains "$(cat "$TMP/ctr/podman/c/$VM/args" 2> /dev/null)" "--device nvidia.com/gpu=all"
}

run_tests
