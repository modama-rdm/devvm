#!/bin/bash
# The cloud-init user-data that create generates
# shellcheck disable=SC1090,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

# user-data as create writes it, to $TMP/user-data
make_user_data() {
    [ -f "$HOSTKEY" ] || ssh-keygen -q -t ed25519 -N '' -C "host key" -f "$HOSTKEY"
    plan_mounts
    { render "$ROOT/cloud-init/user-data.tmpl"; user_data_extra; } > "$TMP/user-data"
}

# A value from the user-data: python expression on the parsed YAML, d
yaml_get() {
    python3 -c 'import sys, yaml; d = yaml.safe_load(open(sys.argv[1])); print(eval(sys.argv[2]))' \
        "$TMP/user-data" "$1"
}

# Podman writes the host user into the container's /etc/passwd for --userns=keep-id, under
# the host's login name, with home /. The first bootcmd removes that entry by its uid,
# whatever its name, so that cloud-init can make the user with this uid (GPU runbook on the
# principal's host, 2026-12-14: host user weber, "useradd: UID 20335 is not unique", no
# user dev, sshd "Invalid user dev"). A user with a home of its own is left alone.
test_container_user_data_removes_podmans_entry_of_any_name() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    . "$DEVVM"
    [ -f "$HOSTKEY" ] || ssh-keygen -q -t ed25519 -N '' -C "host key" -f "$HOSTKEY"
    plan_mounts
    container_user_data > "$TMP/user-data"
    local cmd
    cmd=$(yaml_get 'd["bootcmd"][0][2]')
    PASSWD_ENTRY="weber:*:$VM_UID:1001::/:/bin/sh"
    getent() { [ "$1 $2" = "passwd $VM_UID" ] && echo "$PASSWD_ENTRY"; }
    userdel() { echo "userdel $*" >> "$TMP/userdel"; }
    export -f getent userdel; export PASSWD_ENTRY VM_UID TMP
    bash -c "$cmd"
    assert_eq "$(cat "$TMP/userdel" 2> /dev/null)" "userdel weber"
    rm -f "$TMP/userdel"
    PASSWD_ENTRY="anna:x:$VM_UID:1001::/home/anna:/bin/bash"
    bash -c "$cmd"
    [ ! -e "$TMP/userdel" ] || fail "removed a user with a home: $(cat "$TMP/userdel")"
}

test_user_data() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    # A key comment with characters that are special in YAML and in sed replacements, on
    # the test's real key: create takes only a valid one (uellue-bot/devvm#41)
    echo "$(cut -d' ' -f1,2 "$TMP/key.pub") it's a|b&c\\d #x" > "$TMP/key.pub.new"
    mv "$TMP/key.pub.new" "$TMP/key.pub"
    mkdir .devvm
    echo 'echo provisioned' > .devvm/provision.sh
    . "$DEVVM"
    DEVVM_PACKAGES="git build-essential"
    DEVVM_MOUNTS=source=cache,target=/cache,type=volume
    make_user_data
    assert_not_contains "$(grep -o '@[A-Z_]*@' "$TMP/user-data" || true)" @
    head -1 "$TMP/user-data" | grep -qx '#cloud-config' || fail "no #cloud-config header"
    assert_eq "$(yaml_get 'd["users"][0]["ssh_authorized_keys"][0]')" "$(cat "$TMP/key.pub")" "public key"
    assert_eq "$(yaml_get 'd["users"][0]["name"]')" dev
    # adm: the user reads /var/log, e.g. cloud-init-output.log, without sudo
    assert_eq "$(yaml_get 'sorted(d["users"][0]["groups"])')" "['adm', 'docker', 'sudo']"
    assert_eq "$(yaml_get 'd["packages"]')" "['git', 'build-essential']"
    assert_eq "$(yaml_get 'd["ssh_keys"]["ed25519_public"]')" "$(cat "$HOSTKEY.pub")"
    assert_eq "$(yaml_get 'd["ssh_keys"]["ed25519_private"]')" "$(cat "$HOSTKEY")"
    assert_contains "$(yaml_get 'd["runcmd"]')" /usr/local/lib/devvm/provision.sh
    # The generated guest script is valid bash and sets up the share and the volume
    yaml_get '[f["content"] for f in d["write_files"] if f["path"].endswith("setup.sh")][0]' |
        base64 -d > "$TMP/setup.sh"
    bash -n "$TMP/setup.sh"
    assert_contains "$(cat "$TMP/setup.sh")" "mount_fs devvm-ws /workspaces/repo"
    assert_contains "$(cat "$TMP/setup.sh")" "mount_vol cache /cache"
    yaml_get '[f["content"] for f in d["write_files"] if f["path"].endswith("provision.sh")][0]' |
        base64 -d > "$TMP/provision.sh"
    assert_eq "$(cat "$TMP/provision.sh")" "echo provisioned"
}

test_user_data_schema() {
    command -v cloud-init > /dev/null || skip "no cloud-init"
    . "$DEVVM"
    local image
    for image in debian:13 ubuntu:24.04 rocky:9; do
        image_entry "$image"
        make_user_data
        cloud-init schema -c "$TMP/user-data" > "$TMP/schema" 2>&1 ||
            fail "cloud-init schema of $image: $(cat "$TMP/schema")"
    done
}

# @docker stands for the family's Docker; the user is in the family's admin group
test_packages_and_admin_group_per_family() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    . "$DEVVM"
    image_entry debian:13
    make_user_data
    assert_eq "$(yaml_get 'd["packages"]')" "['git', 'curl', 'ca-certificates', 'docker.io', 'docker-compose', 'docker-buildx']"
    assert_eq "$(yaml_get 'sorted(d["users"][0]["groups"])')" "['adm', 'docker', 'sudo']"
    assert_eq "$(yaml_get '"yum_repos" in d')" False
    image_entry ubuntu:26.04
    make_user_data
    assert_eq "$(yaml_get 'd["packages"]')" "['git', 'curl', 'ca-certificates', 'docker.io', 'docker-compose-v2', 'docker-buildx']"
    assert_eq "$(yaml_get 'sorted(d["users"][0]["groups"])')" "['adm', 'docker', 'sudo']"
    image_entry rocky:9
    make_user_data
    assert_eq "$(yaml_get 'd["packages"]')" "['git', 'curl', 'ca-certificates', 'docker-ce', 'docker-ce-cli', 'containerd.io', 'docker-buildx-plugin', 'docker-compose-plugin']"
    assert_eq "$(yaml_get 'sorted(d["users"][0]["groups"])')" "['adm', 'docker', 'wheel']"
    # shellcheck disable=SC2016  # dnf's variables
    assert_eq "$(yaml_get 'd["yum_repos"]["docker-ce-stable"]["baseurl"]')" 'https://download.docker.com/linux/rhel/$releasever/$basearch/stable'
    assert_eq "$(yaml_get 'd["yum_repos"]["docker-ce-stable"]["gpgcheck"]')" True
    # Docker's key comes with devvm (review 1 of "distros", finding 1): no key from the network
    # is trusted at install time. write_files runs before yum_repos and the packages.
    assert_eq "$(yaml_get 'd["yum_repos"]["docker-ce-stable"]["gpgkey"]')" file:///etc/pki/rpm-gpg/devvm-docker-ce.asc
    yaml_get '[f["content"] for f in d["write_files"] if f["path"] == "/etc/pki/rpm-gpg/devvm-docker-ce.asc"][0]' |
        base64 -d > "$TMP/key"
    cmp -s "$TMP/key" "$ROOT/cloud-init/docker-ce-rhel.asc" || fail "the key written is not cloud-init/docker-ce-rhel.asc"
    # The file as downloaded from https://download.docker.com/linux/rhel/gpg on 2026-12-12; its
    # key's fingerprint 060A 61C5 1B55 8A7F 742B 77AA C52F EB6B 621E 9F35 is the one
    # https://docs.docker.com/engine/install/rhel/ names (gpg --show-keys, read the same day)
    assert_eq "$(sha256sum < "$ROOT/cloud-init/docker-ce-rhel.asc" | cut -d' ' -f1)" \
        e6c650e0700b1bf4868b693b30761b926844befc8a0acb7ac0dd9b1faf1b7423 "sha256 of the key file"
    # Rocky 10 (probe P1): Docker CE pulls a newer kernel's modules, and Docker starts only in it; a
    # Docker that fails while needs-restarting asks for a restart is no error of cloud-init, create
    # restarts the VM. Without the tool, a Docker that fails is an error (review 1, finding 7).
    assert_contains "$(yaml_get 'd["runcmd"]')" "systemctl enable --now docker || { command -v needs-restarting > /dev/null && ! needs-restarting -r; }"
    image_entry debian:13
    make_user_data
    assert_eq "$(yaml_get '[f["path"] for f in d["write_files"] if "rpm-gpg" in f["path"]]')" "[]"
}

# A project's list without @docker gets no Docker and no Docker repository
test_packages_without_docker() {
    python3 -c 'import yaml' 2> /dev/null || skip "no python3-yaml"
    . "$DEVVM"
    image_entry rocky:10
    DEVVM_PACKAGES="git make"
    make_user_data
    assert_eq "$(yaml_get 'd["packages"]')" "['git', 'make']"
    assert_eq "$(yaml_get '"yum_repos" in d')" False
    # A project that extends the default keeps it
    DEVVM_PACKAGES="git curl ca-certificates @docker build-essential"
    image_entry ubuntu:24.04
    make_user_data
    assert_eq "$(yaml_get 'd["packages"]')" "['git', 'curl', 'ca-certificates', 'docker.io', 'docker-compose-v2', 'docker-buildx', 'build-essential']"
}

test_invalid_packages() {
    . "$DEVVM"
    DEVVM_PACKAGES='git; rm -rf /'
    assert_fails user_data_extra
    assert_contains "$(cat "$TMP/out")" "Invalid DEVVM_PACKAGES"
}

run_tests
