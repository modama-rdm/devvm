#!/bin/bash
# The guest's image: --image SPEC and DEVVM_IMAGE, the table of short names (images), the
# base images stored by checksum, and the osinfo fallback. libvirt, virt-install, curl
# and the image tools are replaced by stubs.
# shellcheck disable=SC1090,SC2030,SC2031,SC2034,SC2317  # SC2317: stubs, called indirectly
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/../lib.sh"

HEX=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
FORM='https://…qcow2#sha256=HEX&family=debian|ubuntu|el[&osinfo=ID]'

# Stubs for a create that gets as far as virt-install; virt-install's arguments go to
# $TMP/virt-install, qemu-img's to $TMP/qemu-img. OSINFO_LIST: what --osinfo list prints.
stub_create() {
    DEVVM_SHARE_WORKSPACE=0
    OSINFO_LIST=${OSINFO_LIST:-$'debian13, debiantrixie\nubuntu22.04, ubuntujammy\nubuntu24.04, ubuntunoble\nrocky9\nlinux2024'}
    virsh() { case "$1" in dominfo) return 1 ;; net-info) echo "Active: yes" ;; esac; }
    qemu-img() { qemu_img_info "$@" && return; echo "$*" > "$TMP/qemu-img"; : > "$DISK"; }
    virt-install() {
        if [ "$*" = "--osinfo list" ]; then printf '%s\n' "$OSINFO_LIST"; return; fi
        echo "$*" > "$TMP/virt-install"
    }
    require_ip() { echo 192.0.2.1; }
    curl() { echo "curl $*" >> "$TMP/curl"; return 1; }
}

# A stand-in for the base image of SPEC, so that create downloads nothing
stand_in() {   # SPEC
    image_entry "$1"
    mkdir -p "$BASE_DIR"
    : > "$BASE_IMAGE"
}

test_spec_kinds() {
    . "$DEVVM"
    assert_eq "$(image_spec https://example.org/x.qcow2#sha256=$HEX)" url
    assert_eq "$(image_spec ghcr.io/o/image:1)" oci
    assert_eq "$(image_spec docker.io/library/debian:13)" oci
    assert_eq "$(image_spec ubuntu:24.04)" name
}

test_default_is_debian_13() {
    . "$DEVVM"
    assert_eq "$DEVVM_IMAGE" debian:13
    image_entry "$DEVVM_IMAGE"
    assert_eq "$IMAGE_FAMILY" debian
    assert_eq "$IMAGE_OSINFO" debian13
    assert_contains "$IMAGE_URL" https://cloud.debian.org/images/cloud/trixie/
    assert_eq "$BASE_IMAGE" "$TMP/pool/base/sha256-$IMAGE_SHA256.qcow2"
}

test_a_short_name_resolves_through_the_table() {
    . "$DEVVM"
    image_entry rocky:9
    assert_eq "$IMAGE_FAMILY" el
    assert_eq "$IMAGE_OSINFO" rocky9
    assert_contains "$IMAGE_URL" https://dl.rockylinux.org/
    [[ $IMAGE_SHA256 =~ ^[0-9a-f]{64}$ ]] || fail "sha256: $IMAGE_SHA256"
}

# E79: an unknown name is refused, with the names of the table
test_an_unknown_short_name_lists_the_names() {
    . "$DEVVM"
    assert_fails image_entry debian:12
    assert_contains "$(cat "$TMP/out")" "debian:12"
    assert_contains "$(cat "$TMP/out")" "debian:13"
    assert_contains "$(cat "$TMP/out")" "ubuntu:24.04"
    assert_contains "$(cat "$TMP/out")" "rocky:9"
}

test_the_table_ignores_unknown_keys_and_comments() {
    . "$DEVVM"
    IMAGES_FILE=$TMP/images
    printf '%s\n' "# a comment" "" "x:1 oci=docker.io/library/x:1 url=https://example.org/x.qcow2 sha256=$HEX family=ubuntu future=1" > "$IMAGES_FILE"
    image_entry x:1
    assert_eq "$IMAGE_URL" https://example.org/x.qcow2
    assert_eq "$IMAGE_OSINFO" linux2024 "osinfo by default"
    # A line without the libvirt keys (another backend's only) is no libvirt image
    printf '%s\n' "y:1 oci=docker.io/library/y:1" >> "$IMAGES_FILE"
    assert_fails image_entry y:1
    assert_contains "$(cat "$TMP/out")" "y:1"
}

# Every entry is complete, and its release still in standard support today
test_every_entry_is_complete_and_supported() {
    . "$DEVVM"
    local today name n=0
    today=$(date +%F)
    while read -r name _; do
        n=$((n + 1))
        image_entry "$name" > "$TMP/out" 2>&1 || fail "$name: $(cat "$TMP/out")"
        [[ $IMAGE_URL == https://* ]] || fail "$name: url $IMAGE_URL"
        case $IMAGE_URL in *latest*|*/current/*|*/release/*) fail "$name: not a dated build: $IMAGE_URL" ;; esac
        [ "$IMAGE_OSINFO" != linux2024 ] || fail "$name: no osinfo"
        [[ $IMAGE_EOL =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || fail "$name: eol $IMAGE_EOL is not YYYY-MM-DD"
        [[ $IMAGE_EOL > $today ]] || fail "$name: its standard support ended on $IMAGE_EOL; remove the entry from images"
    done < <(grep -Ev '^[[:space:]]*(#|$)' "$ROOT/images")
    [ "$n" -ge 6 ] || fail "only $n entries"
}

test_a_url_with_checksum_and_family() {
    . "$DEVVM"
    image_entry "https://example.org/d/x.qcow2#sha256=$HEX&family=ubuntu"
    assert_eq "$IMAGE_URL" https://example.org/d/x.qcow2
    assert_eq "$IMAGE_SHA256" "$HEX"
    assert_eq "$IMAGE_FAMILY" ubuntu
    assert_eq "$IMAGE_OSINFO" linux2024
    image_entry "https://example.org/d/x.qcow2#family=el&osinfo=rocky9&sha256=$HEX"
    assert_eq "$IMAGE_FAMILY" el
    assert_eq "$IMAGE_OSINFO" rocky9
}

# E79: each of these is refused before any download, and the message shows the form
test_urls_without_what_they_need_are_refused() {
    . "$DEVVM"
    local spec
    for spec in https://example.org/x.qcow2 \
        "https://example.org/x.qcow2#family=debian" \
        "https://example.org/x.qcow2#sha256=$HEX" \
        "https://example.org/x.qcow2#sha256=${HEX:1}&family=debian" \
        "https://example.org/x.qcow2#sha256=${HEX^^}&family=debian" \
        "https://example.org/x.qcow2#sha256=$HEX&family=arch" \
        "https://example.org/x.qcow2#sha256=$HEX&family=debian&size=1" \
        "https://example.org/x.qcow2#sha256=$HEX&family=debian&osinfo=a;b" \
        "http://example.org/x.qcow2#sha256=$HEX&family=debian" \
        "file:///tmp/x.qcow2#sha256=$HEX&family=debian" \
        "https://example.org/a b.qcow2#sha256=$HEX&family=debian"; do
        assert_fails image_entry "$spec"
        assert_contains "$(cat "$TMP/out")" "$FORM"
    done
}

# Review 1 of the change "distros", finding 5: a user or password in the URL would show in
# messages, in the process list and in a stored definition; ~/.netrc is the way
test_a_url_with_credentials_is_refused() {
    . "$DEVVM"
    local spec
    for spec in "https://u:secret@example.org:8443/x.qcow2#sha256=$HEX&family=debian" \
        "https://u@example.org/x.qcow2#sha256=$HEX&family=debian"; do
        assert_fails image_entry "$spec"
        assert_contains "$(cat "$TMP/out")" 'into ~/.netrc'
        assert_not_contains "$(cat "$TMP/out")" "secret"
    done
    # An @ in the path names no user
    image_entry "https://example.org/a@b/x.qcow2#sha256=$HEX&family=debian"
    assert_eq "$IMAGE_URL" https://example.org/a@b/x.qcow2
}

# The message names the option that takes an OCI reference, --backend, which this branch
# has (hallway test of 2026-12-12, bug 6: it named --backend before create took it)
test_an_oci_reference_is_refused_for_a_vm() {
    . "$DEVVM"
    assert_fails image_entry ghcr.io/o/image:1
    assert_contains "$(cat "$TMP/out")" "ghcr.io/o/image:1 is an OCI image reference"
    assert_contains "$(cat "$TMP/out")" "ubuntu:24.04"
    assert_contains "$(cat "$TMP/out")" "needs --backend podman or docker"
}

# Each refusal of a URL names what is wrong with it (hallway test of 2026-12-12: osinfo=a;b
# got the general message; a repeated key was taken, the last one winning)
test_a_refused_url_names_the_key() {
    . "$DEVVM"
    local spec said
    while IFS='|' read -r spec said; do
        assert_fails image_entry "https://example.org/x.qcow2#$spec"
        assert_contains "$(cat "$TMP/out")" "$said"
    done <<EOF
sha256=$HEX&family=debian&osinfo=a;b|osinfo=
sha256=$HEX&family=debian&family=el|family= is given twice
sha256=$HEX&sha256=$HEX&family=debian|sha256= is given twice
sha256=${HEX:1}&family=debian|sha256=
sha256=$HEX&family=arch|family=
EOF
}

# A bad DEVVM_IMAGE is refused with where it is set (hallway test of 2026-12-12)
test_a_bad_setting_names_where_it_is_set() {
    mkdir .devvm
    echo DEVVM_IMAGE=ubuntu:2404 > .devvm/config.env
    . "$DEVVM"
    stub_create
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "DEVVM_IMAGE=ubuntu:2404 (set in $TMP/repo/.devvm/config.env)"
    assert_fails cmd_create --no-wait --image ubuntu:2404
    assert_not_contains "$(cat "$TMP/out")" "set in"
}

test_precedence_of_the_settings() {
    mkdir .devvm
    echo DEVVM_IMAGE=ubuntu:22.04 >> "$HOME/.config/devvm/site.env"
    . "$DEVVM"
    assert_eq "$DEVVM_IMAGE" ubuntu:22.04 "site.env"
    echo DEVVM_IMAGE=ubuntu:24.04 > .devvm/config.env
    . "$DEVVM"
    assert_eq "$DEVVM_IMAGE" ubuntu:24.04 "config.env over site.env"
    (
        export DEVVM_IMAGE=rocky:9
        . "$DEVVM"
        assert_eq "$DEVVM_IMAGE" rocky:9 "the environment over config.env"
    )
}

# --image wins over DEVVM_IMAGE; the disk is backed by the image of its checksum
test_image_option_over_the_setting() {
    export DEVVM_IMAGE=ubuntu:22.04
    . "$DEVVM"
    stub_create
    stand_in rocky:9
    cmd_create --no-wait --image rocky:9 > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/qemu-img")" "-b $TMP/pool/base/sha256-$IMAGE_SHA256.qcow2"
    assert_contains "$(cat "$TMP/virt-install")" "--osinfo rocky9"
    [ ! -e "$TMP/curl" ] || fail "downloaded: $(cat "$TMP/curl")"
    assert_fails cmd_create --no-wait --image
    assert_contains "$(cat "$TMP/out")" "--image needs"
}

test_old_variables_are_refused() {
    mkdir .devvm
    echo DEVVM_IMAGE_RELEASE=20261026-2643 > .devvm/config.env
    . "$DEVVM"
    stub_create
    stand_in debian:13
    assert_fails cmd_create --no-wait
    assert_contains "$(cat "$TMP/out")" "DEVVM_IMAGE_RELEASE"
    assert_contains "$(cat "$TMP/out")" "$TMP/repo/.devvm/config.env"
    assert_contains "$(cat "$TMP/out")" "DEVVM_IMAGE="
    [ ! -e "$DISK" ] || fail "a disk was made"
}

# The image is downloaded to its checksum's name; a second VM of the same file, named by
# its URL, downloads nothing
test_a_download_is_stored_by_its_checksum() {
    . "$DEVVM"
    stub_create
    curl() {
        local o=''
        echo "curl $*" >> "$TMP/curl"
        while [ $# -gt 0 ]; do [ "$1" != -o ] || o=$2; shift; done
        echo the-image > "$o"
    }
    local sum
    sum=$(echo the-image | sha256sum | cut -d' ' -f1)
    cmd_create --no-wait --image "https://example.org/x.qcow2#sha256=$sum&family=debian" > "$TMP/out" 2>&1 ||
        fail "$(cat "$TMP/out")"
    [ -f "$TMP/pool/base/sha256-$sum.qcow2" ] || fail "not stored by checksum: $(ls "$TMP/pool/base")"
    # The image, and the lock of its download (finding 8 of review 1)
    assert_eq "$(find "$TMP/pool/base" -mindepth 1 -printf '%f\n' | sort | paste -sd ' ' -)" \
        "sha256-$sum.qcow2 sha256-$sum.qcow2.lock" "files in base/"
    assert_contains "$(cat "$TMP/curl")" "https://example.org/x.qcow2"
    assert_not_contains "$(cat "$TMP/curl")" "#"
    # Credentials come from ~/.netrc (finding 5); https only, also after a redirect
    assert_contains "$(cat "$TMP/curl")" "--netrc-optional"
    assert_contains "$(cat "$TMP/curl")" "--proto =https --proto-redir =https"
    # No progress meter into a log (hallway test of 2026-12-12)
    assert_contains "$(cat "$TMP/curl")" "--no-progress-meter"
    : > "$TMP/curl"
    DEVVM_VM_NAME=second DISK=$TMP/pool/second.qcow2
    cmd_create --no-wait --image "https://example.org/other.qcow2#sha256=$sum&family=debian" > "$TMP/out" 2>&1 ||
        fail "$(cat "$TMP/out")"
    assert_eq "$(cat "$TMP/curl")" "" "a second download"
}

# E78: a download with another checksum is not used, and the message names both
test_a_download_with_another_checksum_is_not_used() {
    . "$DEVVM"
    stub_create
    curl() {
        local o=''
        while [ $# -gt 0 ]; do [ "$1" != -o ] || o=$2; shift; done
        echo not-the-image > "$o"
    }
    local actual
    actual=$(echo not-the-image | sha256sum | cut -d' ' -f1)
    # Also without errexit: the check is create's own
    set +e
    (cmd_create --no-wait --image "https://example.org/x.qcow2#sha256=$HEX&family=debian") > "$TMP/out" 2>&1
    local rc=$?
    set -e
    [ "$rc" -ne 0 ] || fail "create went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "$HEX"
    assert_contains "$(cat "$TMP/out")" "$actual"
    assert_eq "$(ls -A "$TMP/pool/base")" "sha256-$HEX.qcow2.lock" "files in base/"
    [ ! -e "$DISK" ] || fail "a disk was made"
}

# E79: refused before anything is made or downloaded
test_create_refuses_a_bad_spec_before_anything() {
    . "$DEVVM"
    stub_create
    assert_fails cmd_create --no-wait --image https://example.org/x.qcow2
    assert_contains "$(cat "$TMP/out")" "$FORM"
    assert_fails cmd_create --no-wait --image debian:12
    [ ! -e "$TMP/curl" ] || fail "downloaded: $(cat "$TMP/curl")"
    [ ! -e "$DISK" ] || fail "a disk was made"
    [ ! -e "$HOSTKEY" ] || fail "a host key was made"
}

# E81: an osinfo id the host does not know becomes linux2024, said in one line
test_an_unknown_osinfo_falls_back() {
    . "$DEVVM"
    stub_create
    stand_in ubuntu:26.04
    cmd_create --no-wait --image ubuntu:26.04 > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/virt-install")" "--osinfo linux2024"
    assert_contains "$(cat "$TMP/out")" "does not know ubuntu26.04"
    # An alias in the list counts
    DEVVM_VM_NAME=second DISK=$TMP/pool/second.qcow2
    OSINFO_LIST=$'debian13, debiantrixie\nubuntu26.04, ubunturesolute'
    cmd_create --no-wait --image ubuntu:26.04 > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/virt-install")" "--osinfo ubuntu26.04"
}

# The id near the top of a long list: found, also while virt-install writes on (pipefail;
# seen with debian13 among 936 ids on a Debian 13 host)
test_an_osinfo_id_early_in_a_long_list_is_found() {
    . "$DEVVM"
    stub_create
    stand_in debian:13
    virt-install() {
        if [ "$*" = "--osinfo list" ]; then echo "debian13, debiantrixie"; seq 200000; return; fi
        echo "$*" > "$TMP/virt-install"
    }
    cmd_create --no-wait > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/virt-install")" "--osinfo debian13"
    assert_not_contains "$(cat "$TMP/out")" "does not know"
}

# Rocky 10 (probe P1): an el guest that needs a restart after cloud-init is restarted once,
# before the snapshot; other families and an el guest without one are not
test_an_el_guest_that_needs_it_is_restarted_before_the_snapshot() {
    . "$DEVVM"
    stub_create
    cmd_wait() { echo wait >> "$TMP/calls"; }
    cmd_snapshot() { echo "snapshot $*" >> "$TMP/calls"; }
    cmd_stop() { echo stop >> "$TMP/calls"; }
    cmd_start() { echo start >> "$TMP/calls"; : > "$TMP/restarted"; }
    # The guest's answer: ANSWER (yes, no, no-tool) to the question, DOCKER the state after
    vm_ssh() {
        echo "ssh $*" >> "$TMP/calls"
        case $* in
            *needs-restarting*) [ -z "${SSH_FAILS:-}" ] || return 255; echo "${ANSWER:-yes}" ;;
            *is-active*) [ -z "${DOCKER_FAILS:-}" ] ;;
        esac
    }
    stand_in rocky:10
    cmd_create --image rocky:10 > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_eq "$(grep -v '^ssh' "$TMP/calls" | paste -sd ' ' -)" "wait stop start snapshot clean"
    assert_contains "$(cat "$TMP/out")" "Restarting repo-main once"
    # Review 1 of "distros", finding 7: no restart without the tool, without an answer, or
    # without the need; each create a VM of its own
    local n=1 case
    for case in ANSWER=no ANSWER=no-tool SSH_FAILS=1; do
        : > "$TMP/calls"
        n=$((n + 1))
        DEVVM_VM_NAME=vm$n DISK=$TMP/pool/vm$n.qcow2
        (export "${case?}"; cmd_create --image rocky:10) > "$TMP/out" 2>&1 || fail "$case: $(cat "$TMP/out")"
        assert_eq "$(grep -v '^ssh' "$TMP/calls" | paste -sd ' ' -)" "wait snapshot clean" "$case"
    done
    assert_contains "$(cat "$TMP/out")" "is not restarted"
    # Docker that does not start after the restart is said as such, and create stops
    : > "$TMP/calls"
    DEVVM_VM_NAME=vm9 DISK=$TMP/pool/vm9.qcow2
    (export DOCKER_FAILS=1; cmd_create --image rocky:10) > "$TMP/out" 2>&1 && fail "create went on: $(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "Docker did not start in vm9"
    assert_not_contains "$(cat "$TMP/calls")" snapshot
    : > "$TMP/calls"
    DEVVM_VM_NAME=third DISK=$TMP/pool/third.qcow2
    stand_in debian:13
    cmd_create > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_eq "$(paste -sd ' ' - < "$TMP/calls")" "wait snapshot clean"
}

# Review 1 of "distros", finding 8: two creates that need the same image download it once;
# the second waits for the first, and a failed download of one does not remove the other's
test_a_download_in_progress_is_waited_for() {
    . "$DEVVM"
    stub_create
    image_entry "https://example.org/x.qcow2#sha256=$HEX&family=debian"
    mkdir -p "$BASE_DIR"
    local fd
    exec {fd}> "$BASE_IMAGE.lock"
    flock "$fd"
    # Without the test's descriptor, which would hold the lock in the child too
    (exec {fd}>&-; image_download) > "$TMP/out" 2>&1 &
    local pid=$!
    sleep 1
    [ ! -e "$TMP/curl" ] || fail "downloaded while another create held the lock: $(cat "$TMP/curl")"
    : > "$BASE_IMAGE"   # the other create's download, done
    exec {fd}>&-
    wait "$pid" || fail "$(cat "$TMP/out")"
    [ ! -e "$TMP/curl" ] || fail "downloaded again: $(cat "$TMP/curl")"
}

# Review 1 of "distros", finding 3: devvm images lists the short names and checks a SPEC,
# making nothing, so that werkstatt create can check its --image before anything else
test_images_lists_the_names_and_checks_a_spec() {
    . "$DEVVM"
    stub_create
    local out
    out=$(cmd_images)
    assert_contains "$out" "debian:13"
    assert_contains "$out" "rocky:9"
    out=$(cmd_images ubuntu:24.04)
    assert_contains "$out" "ubuntu:24.04: family ubuntu, https://cloud-images.ubuntu.com/noble/"
    assert_contains "$(cmd_images "https://example.org/x.qcow2#sha256=$HEX&family=el")" "family el, https://example.org/x.qcow2"
    assert_fails cmd_images ubuntu:24.4
    assert_contains "$(cat "$TMP/out")" "Unknown image ubuntu:24.4"
    assert_fails cmd_images a b
    [ ! -e "$BASE_DIR" ] || fail "made $BASE_DIR"
    [ ! -e "$TMP/curl" ] || fail "downloaded: $(cat "$TMP/curl")"
}

# The command, as werkstatt runs it: outside a repository, without a VM name
test_images_as_a_command_outside_a_repository() {
    id -nG | tr ' ' '\n' | grep -qx libvirt || skip "not in the libvirt group"
    command -v setfacl > /dev/null || skip "no setfacl (package acl), a prerequisite of devvm"
    cd /
    "$DEVVM" images rocky:9 > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/out")" "rocky:9: family el"
    assert_fails "$DEVVM" images rocky:8
    assert_contains "$(cat "$TMP/out")" "Unknown image rocky:8"
}

# prune keeps the image of the current setting and those backing a disk, and deletes others
test_prune_keeps_the_current_image_and_backing_files() {
    . "$DEVVM"
    stand_in debian:13
    local current=$BASE_IMAGE
    : > "$BASE_DIR/sha256-$HEX.qcow2"
    : > "$BASE_DIR/debian-13-genericcloud-amd64-20261026-2643.qcow2"
    : > "$BASE_DIR/unused.qcow2"
    : > "$BASE_DIR/unused.qcow2.lock"
    : > "$TMP/pool/vm.qcow2"
    qemu-img() { echo "{\"full-backing-filename\": \"$BASE_DIR/debian-13-genericcloud-amd64-20261026-2643.qcow2\"}"; }
    date() { echo $(( $(command date +%s) + 8 * 86400 )); }   # the images are 8 days old
    out=$(cmd_prune)
    # Each line with its reason (hallway test of 2026-12-12: only the age had one)
    assert_contains "$out" "keep   $current (the image of DEVVM_IMAGE, debian:13)"
    assert_contains "$out" "keep   $BASE_DIR/debian-13-genericcloud-amd64-20261026-2643.qcow2 (backs a VM disk)"
    assert_contains "$out" "delete $BASE_DIR/sha256-$HEX.qcow2"
    assert_contains "$out" "delete $BASE_DIR/unused.qcow2"
    [ -e "$current" ] || fail "the current image was deleted"
    [ ! -e "$BASE_DIR/unused.qcow2.lock" ] || fail "the lock of a deleted image is left"
}

# A pool shared by devvm checkouts of other versions: another checkout's create may just have
# downloaded an image that no disk uses yet and that this table does not name (2026-12-12, a
# prune deleted such an image). prune keeps images changed in the last 7 days.
test_prune_keeps_recent_images() {
    . "$DEVVM"
    stand_in debian:13
    : > "$BASE_DIR/debian-13-genericcloud-amd64-20261026-2643.qcow2"
    : > "$BASE_DIR/sha256-$HEX.qcow2"
    qemu-img() { :; }
    out=$(cmd_prune)
    assert_contains "$out" "keep   $BASE_DIR/debian-13-genericcloud-amd64-20261026-2643.qcow2 (changed in the last 7 days)"
    assert_contains "$out" "keep   $BASE_DIR/sha256-$HEX.qcow2 (changed in the last 7 days)"
    [ -e "$BASE_DIR/sha256-$HEX.qcow2" ] || fail "a recent image was deleted"
    date() { echo $(( $(command date +%s) + 6 * 86400 )); }
    assert_contains "$(cmd_prune)" "keep   $BASE_DIR/sha256-$HEX.qcow2 (changed in the last 7 days)"
    date() { echo $(( $(command date +%s) + 8 * 86400 )); }
    assert_contains "$(cmd_prune)" "delete $BASE_DIR/sha256-$HEX.qcow2"
}

# create --from --image: the SPEC is checked first and kept with the stored definition,
# whose create uses it
test_create_from_keeps_the_image() {
    . "$DEVVM" -n fromvm
    stub_create
    assert_fails create_from_remote --from https://example.invalid/o/r --image debian:12
    assert_contains "$(cat "$TMP/out")" "debian:13"
    [ ! -e "$TMP/pool/fromvm.definition" ] || fail "a definition was stored"
    mkdir -p "$TMP/pool/fromvm.definition/.devvm"
    printf '%s\n' "remote=https://example.invalid/o/r" "work=https://example.invalid/o/r" "repo=r" "agent=0" \
        "image=ubuntu:24.04" > "$TMP/pool/fromvm.definition/source"
    echo DEVVM_IMAGE=rocky:9 > "$TMP/pool/fromvm.definition/.devvm/config.env"
    . "$DEVVM" -n fromvm
    stub_create
    stand_in ubuntu:24.04
    cmd_wait() { :; }
    vm_ssh() { :; }
    cmd_snapshot() { :; }
    cmd_create > "$TMP/out" 2>&1 || fail "$(cat "$TMP/out")"
    assert_contains "$(cat "$TMP/virt-install")" "--osinfo ubuntu24.04"
}

# tools/image-entry with a curl that serves files from $TMP/served/HOST/PATH
serve() {   # URL CONTENT
    mkdir -p "$(dirname "$TMP/served/${1#https://}")"
    printf '%s\n' "$2" > "$TMP/served/${1#https://}"
}
image_entry_tool() {
    mkdir -p "$TMP/bin"
    cat > "$TMP/bin/curl" <<EOF
#!/bin/bash
o='' u=''
echo "\$*" >> "$TMP/curl-args"
while [ \$# -gt 0 ]; do case \$1 in -o) o=\$2; shift 2 ;; -*) shift ;; *) u=\$1; shift ;; esac; done
cp "$TMP/served/\${u#https://}" "\$o"
EOF
    chmod +x "$TMP/bin/curl"
    PATH=$TMP/bin:$PATH "$ROOT/tools/image-entry" "$@"
}

test_image_entry_prints_the_line_per_family() {
    local d=https://example.org/deb/20261026-2643 sum
    serve "$d/x.qcow2" deb-image
    serve "$d/SHA512SUMS" "$(echo deb-image | sha512sum | cut -d' ' -f1)  x.qcow2"
    sum=$(echo deb-image | sha256sum | cut -d' ' -f1)
    out=$(image_entry_tool debian:13 "$d/x.qcow2" debian debian13 2028-08-09 2> /dev/null)
    assert_eq "$out" "debian:13 url=$d/x.qcow2 sha256=$sum osinfo=debian13 family=debian eol=2028-08-09"
    # A download that does not match SHA512SUMS prints no line
    serve "$d/SHA512SUMS" "$(echo other | sha512sum | cut -d' ' -f1)  x.qcow2"
    out=$(image_entry_tool debian:13 "$d/x.qcow2" debian debian13 2028-08-09 2>&1) && fail "printed: $out"
    assert_contains "$out" "does not match"

    serve https://example.org/noble/20261017/SHA256SUMS "$HEX *noble-server-cloudimg-amd64.img"
    out=$(image_entry_tool ubuntu:24.04 https://example.org/noble/20261017/noble-server-cloudimg-amd64.img ubuntu ubuntu24.04 2029-05-31)
    assert_contains "$out" "ubuntu:24.04 url=https://example.org/noble/20261017/noble-server-cloudimg-amd64.img sha256=$HEX "

    serve https://example.org/r/R-9.qcow2.CHECKSUM "$(printf '# R-9.qcow2: 1 bytes\nSHA256 (R-9.qcow2) = %s' "$HEX")"
    out=$(image_entry_tool rocky:9 https://example.org/r/R-9.qcow2 el rocky9 2027-05-31)
    assert_eq "$out" "rocky:9 url=https://example.org/r/R-9.qcow2 sha256=$HEX osinfo=rocky9 family=el eol=2027-05-31"
    # Every family's downloads: https only, also after a redirect (review 1 of "distros", finding 6)
    local args
    assert_eq "$(wc -l < "$TMP/curl-args")" 6 "downloads"
    while read -r args; do
        assert_contains "$args" "--proto =https --proto-redir =https"
    done < "$TMP/curl-args"
    # The line is one that devvm reads
    . "$DEVVM"
    IMAGES_FILE=$TMP/images
    echo "$out" > "$IMAGES_FILE"
    image_entry rocky:9
    assert_eq "$IMAGE_SHA256" "$HEX"
    # An alias that changes is refused
    out=$(image_entry_tool rocky:9 https://example.org/r/latest.qcow2 el rocky9 2027-05-31 2>&1) && fail "printed: $out"
    assert_contains "$out" "dated build"
}

# The VM's disk is an overlay of the image: one smaller than the image cuts off its
# partitions and the guest finds no root, which devvm saw only as "No IP address" (Rocky 9's
# 10 GiB image under the e2e test's 8 GB, modama-rdm/devvm#28)
test_a_disk_smaller_than_the_image_is_refused() {
    . "$DEVVM"
    BASE_IMAGE=$TMP/base.qcow2
    qemu-img() { echo "image: $BASE_IMAGE"; echo "file format: qcow2"; echo "virtual size: 10 GiB (10737418240 bytes)"; }
    DEVVM_DISK_GB=8
    assert_fails image_disk_check
    assert_contains "$(cat "$TMP/out")" "The guest's image is 10 GB, larger than the disk of 8 GB"
    assert_contains "$(cat "$TMP/out")" "DEVVM_DISK_GB=10"
    DEVVM_DISK_GB=10
    image_disk_check || fail "a disk of the image's size was refused"
    # A size of part of a GB is rounded up
    qemu-img() { echo "virtual size: 10.5 GiB (11274289152 bytes)"; }
    assert_fails image_disk_check
    assert_contains "$(cat "$TMP/out")" "DEVVM_DISK_GB=11"
}

run_tests
