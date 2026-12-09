#!/bin/bash
# devvm's tests. Usage: tests/run.sh [SUITE|FILE...]
#   private  no private data in the files git tracks (tools/check_private_data.py), seconds
#   lint   shellcheck, seconds
#   unit   devvm's functions and commands without VMs, seconds; all files at once, the tests
#          of each TESTS_JOBS at a time (default 4; TESTS_JOBS=1 one after another)
#   e2e    real VMs: create, wait, ssh, test, reset, destroy; minutes, needs KVM and
#          libvirt, and downloads the base image once into the pool
#   all    all of them
# Default: private lint unit, the check before each push (.githooks/pre-push runs it). The
# whole check, after a larger change and once before handing a branch over: all.
# A FILE runs one test file, e.g. tests/unit/mounts.sh.
# From the host, in the project's VM reset to "clean": devvm test [SUITE|FILE...]
# The GitHub workflow (.github/workflows/tests.yml) can be tried locally with act, see
# "Developing devvm" in the README; act runs as root, so also run unit as a non-root
# user outside the libvirt group, as the GitHub runner is.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# Run from a git hook, git's own variables (GIT_DIR, GIT_INDEX_FILE and others) would reach the
# tests, whose git commands in scratch folders would then change this repository.
# shellcheck disable=SC2046  # one variable name per word
unset $(git -C "$here" rev-parse --local-env-vars 2>/dev/null)

[ $# -gt 0 ] || set -- private lint unit
args=()
for a; do
    if [ "$a" = all ]; then args+=(private lint unit e2e); else args+=("$a"); fi
done

rc=0
for a in "${args[@]}"; do
    case $a in
        private)
            echo "== private data"
            if (cd "$here/.." && python3 -I tools/check_private_data.py); then
                echo "  ok    no private data in the tracked files"
            else
                rc=1
            fi ;;
        lint) echo "== lint"; bash "$here/lint.sh" || rc=1 ;;
        unit)
            # All files at once, each with TESTS_JOBS tests at a time; the reports follow in
            # the files' order. Interrupted, it prints what it has and removes its folder.
            out=$(mktemp -d)
            report() {   # each file's output; a file without a result counts as failed
                local f
                for f in "$here/unit"/*.sh; do
                    echo "== unit/$(basename "$f")"
                    cat "$out/$(basename "$f").out" 2> /dev/null
                    if [ ! -e "$out/$(basename "$f").rc" ]; then
                        echo "  FAIL  $(basename "$f") ended without a result"
                        rc=1
                    elif [ "$(cat "$out/$(basename "$f").rc")" != 0 ]; then
                        rc=1
                    fi
                done
            }
            trap 'report; echo "Interrupted: the reports above are incomplete"; rm -rf "${out:?}"; exit 130' INT TERM
            for f in "$here/$a"/*.sh; do
                (TESTS_JOBS=${TESTS_JOBS:-4} bash "$f" > "$out/$(basename "$f").out" 2>&1
                 echo $? > "$out/$(basename "$f").rc") &
            done
            wait
            trap - INT TERM
            report
            rm -rf "${out:?}" ;;
        e2e)
            for f in "$here/$a"/*.sh; do
                echo "== $a/$(basename "$f")"
                TESTS_JOBS=1 bash "$f" || rc=1
            done ;;
        *)
            if [ -f "$a" ]; then
                echo "== $a"
                bash "$a" || rc=1
            else
                sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//p}' "$0" >&2
                exit 2
            fi ;;
    esac
done
[ $rc -eq 0 ] && echo "All passed" || echo "Some tests FAILED"
exit $rc
