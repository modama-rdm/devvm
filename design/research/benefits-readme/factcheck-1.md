# Fact check of README.md (commit 6652153), checker 1

Not reviewed by a person. Written by a sub-agent in the agent machine `werkstatt-dev`.

Subject: `README.md` at 6652153, against the code and documents of the worktree
`/home/dev/devvm/.worktrees/readme-benefits` and the replaced text `4d217cf:README.md`.
Line numbers refer to the README at 6652153 unless a file is named.

Summary: 10 findings. 3 are wrong statements: the size question, the order of what
`create` shows, and "each with a comment". 7 are incomplete or overstated. 1 point could
not be checked and looks suspect (the init of Rocky 9 containers). Nothing the old text
told its readers is lost, apart from the drops the brief names.

## Findings

### Wrong

**1. The size question does not default to no** (lines 152 and 1179-1180)

> asks whether to make it; anything but `y` makes nothing.

> and then whether to make the VM with that size; anything but `y` makes nothing.

- What is wrong: the question is `Make NAME with N cores, M MB memory, D GB disk? [Y/n]`.
  Enter, `y`, `Y` and `yes` all make the VM. Any other answer, or the end of the input,
  makes nothing.
- Source: `devvm:1697-1703` (`case $answer in ""|y|Y|yes) ;;`).
  `design/requirements.md:194-200` (F17: "Questions that confirm a step default to yes …
  `[Y/n]`"). `design/spec.md:141` ("Enter or `y` makes it"). Commit 2a7b092 made this
  change before 4d217cf, so the old text was already wrong here.
- Corrected wording: "and asks whether to make it (`[Y/n]`): Enter or `y` makes it, any
  other answer makes nothing."

**2. `create` asks before it shows what the VM shares** (lines 146, 150-152, and 291)

> devvm create      # shows the VM's size and what it shares, asks, then makes the VM

> Before it makes anything, `create` shows the size of the VM (…) and each folder the VM
> shares with the host, and asks whether to make it

- What is wrong: `create` prints the size, asks for each value and asks the final
  `[Y/n]` question. Only then does it plan the mounts and print the shared folders. The
  person answers the question before seeing the shares. The shares still come before
  anything is made: before the download, the disk and `virt-install`.
- Source: `devvm:3719` (`create_size`, which includes the question), then `devvm:3731-3732`
  (`plan_mounts`, `print_shares`). The container path has the same order:
  `devvm:3456-3459`. `design/spec.md:142-143` ("Plan the mounts … and print them right
  after the size").
- Line 291 ("right after the VM's size, `create` prints each shared folder") is true
  only if "the size" includes the question. Readers will take it to mean the size lines.
- Corrected wording, line 146: `devvm create      # shows the VM's size and asks, shows
  what it shares, then makes the VM`. Lines 150-152: "Before it makes anything, `create`
  shows the size of the VM (…) and asks whether to make it; then it lists each folder the
  VM shares with the host." Line 291: "After the size question, and before it makes
  anything, `create` prints each shared folder …". If the intent is that the person sees
  the shares before deciding, that is a change to the code, not to the README.

**3. Not every default in `defaults.env` has a comment** (lines 1137-1138)

> `defaults.env` next to `devvm`: generic defaults (image, sizing, network, packages),
> each with a comment

- What is wrong: `DEVVM_VCPUS`, `DEVVM_RAM_MB` and `DEVVM_DISK_GB` have no comment of
  their own. The comment above them is about `DEVVM_VM_NAME` and the prefix.
  `DEVVM_LIBVIRT_URI` and `DEVVM_NETWORK` have no comment.
- Source: `defaults.env:5-12` and `defaults.env:39-40`. The old text said only "generic
  defaults (image, sizing, network, packages)".
- Corrected wording: "…generic defaults (image, sizing, network, packages), most with a
  comment". Or drop "each with a comment".

### Incomplete or overstated

**4. The opt-in agent forwarding is missing from the introduction** (lines 28-31, and 578)

> The VM gets none of the host's credentials: no SSH keys, no forwarded SSH agent, no
> upstream login; a Claude Code token only on opt-in.

> devvm does not use SSH agent forwarding (`ssh -A`), with or without a shared checkout.

- What is wrong: with `DEVVM_SSH_FORWARD_AGENT=1` in `site.env`, `devvm ssh -A` forwards
  the agent into an ordinary VM, with a warning. Line 594 says so. The introduction names
  the Claude token as the only opt-in, and line 578 states the rule as absolute.
- Source: `devvm:1865` (the check of `DEVVM_SSH_FORWARD_AGENT`), `defaults.env:22-24`,
  `devvm --help` ("-A is refused unless DEVVM_SSH_FORWARD_AGENT=1 is in site.env").
- Corrected wording, line 29: "…no SSH keys, no forwarded SSH agent (unless a
  workstation allows `devvm ssh -A`, see [SSH](#ssh-verified-host-keys-no-agent-forwarding)),
  no upstream login; …". Line 578: "devvm does not forward the SSH agent (`ssh -A`) unless
  the workstation allows it, with or without a shared checkout."

**5. The setuid limitation is missing from the safety claim in the introduction** (line 35)

> The VM keeps the host system safe, not the files it shares.

- What is wrong: under `qemu:///system`, the default, root in a VM with a writable share
  can leave a setuid-root program in the shared checkout. Whoever runs it on the host
  gets root. That affects the host system, not only the shared files. Lines 336-347 say
  so, and `create`, `start` and `reset` warn about it. The introduction lists only `rm -rf`
  and changed files that the host runs later.
- Source: `design/requirements.md:283-288` (N10, "Open for libvirt VMs"),
  `design/requirements.md:360-362`, `devvm:2189-2211`.
- Corrected wording: append to the paragraph: "…such as git hooks, and root in the VM can
  leave a program there that runs as root on the host (see [Shared folders](#shared-folders))."

**6. "Shares nothing" is too strong for a VM without a shared checkout** (lines 40-42)

> a VM without a shared checkout shares nothing and gets commits by `devvm push`

- What is wrong: `DEVVM_SHARE_WORKSPACE=0` leaves out only the checkout. Entries of
  `DEVVM_MOUNTS` are still shared.
- Source: README lines 543-544 ("unless `DEVVM_MOUNTS` lists some"), `defaults.env:62-75`.
- Corrected wording: "a VM without a shared checkout shares no folder unless
  `DEVVM_MOUNTS` names one, and gets commits by `devvm push`; …"

**7. Container machines do not take "the same commands"** (lines 55-56)

> Machines in containers: the same commands with Podman or Docker, where KVM is not
> available or a VM is too heavy.

- What is wrong: snapshots, `reset` and `save` are refused for containers, `test` needs
  `--no-reset`, and `--gpu` works only with containers.
- Source: `devvm --help` (create: "no snapshots, reset or save"),
  `devvm:4223` (`cmd_reset` refuses containers), README lines 988-991.
- Corrected wording: "Machines in containers: most of the same commands, without
  snapshots, with Podman or Docker, where KVM is not available or a VM is too heavy."

**8. `setup-dev` changes the `PATH` only with some parts** (lines 447-450)

> `setup-dev` also puts `~/.local/bin` and `~/bin` on the `PATH` in `~/.bashrc`

- What is wrong: the line goes into `~/.bashrc` only when the part `claude` or `openspec`
  is installed. `--parts git,screenshots` leaves the `PATH` as it was. The statement
  comes from the old text, which predates `--parts`.
- Source: `guest/setup-dev.sh:53` (`if want claude || want openspec; then`).
- Corrected wording: "With the parts `claude` or `openspec`, `setup-dev` also puts
  `~/.local/bin` and `~/bin` on the `PATH` in `~/.bashrc`, …"

**9. The description of CI leaves out jobs** (lines 1324-1325)

> CI (`.github/workflows/tests.yml`) runs lint and unit tests, and the e2e test on a
> runner with KVM, on pull requests, not on pushes

- What is wrong: CI also runs:
  - the private-data check (`tests/run.sh private lint unit`);
  - a job `unit-hosts`, which runs the unit tests as a non-root user in containers of
    Debian 13, Ubuntu 22.04, Ubuntu 26.04, Rocky 9 and Rocky 10;
  - the e2e test with three guests (Debian 13, Ubuntu 24.04, Rocky 9) on `ubuntu-26.04`.

  The workflow can also be started by hand (`workflow_dispatch`). The `unit-hosts` job
  is what backs the new claim on line 67 ("Ubuntu 22.04 … covered only by unit tests in
  a container").
- Source: `.github/workflows/tests.yml:5-7, 27, 32-57, 64-70`.
- Corrected wording: "CI (`.github/workflows/tests.yml`) runs the private-data check,
  lint and unit tests, the unit tests again in containers of each supported host
  distribution, and the e2e test with one guest of each family on a runner with KVM; on
  pull requests (or started by hand), not on pushes, to spare GitHub's runners."

**10. `snapshot -u` also creates a missing snapshot** (line 202)

> `snapshot -u NAME` brings an existing one up to the VM's current state

- What is wrong: `-u` on a name that does not exist creates the snapshot. The text is
  carried over from the old README.
- Source: `devvm --help` ("snapshot -u [SNAP] update SNAP (default: clean) to the VM's
  current state; creates it if missing"). In `cmd_snapshot`, `devvm:3981` onward, an
  existing name without `-u` is refused, and `-u` without an existing name goes on to
  create it.
- Corrected wording: "`snapshot -u NAME` brings one up to the VM's current state, or
  creates it".

## Checked and found correct

- Commands, options and output sketches, compared with `devvm --help` and the code:
  - `ls` and its header `VM BACKEND STATE IP USED SNAPSHOTS` (`devvm:4625`);
  - `create`: `--no-wait`, `--image`, `--backend`, `--gpu`, `--from`, `--commit`,
    `--work`, `--branch`, `--agent`, `--no-agent`, `--trust-unread-definition`;
  - `ssh`, `cp`, `ip`, `status [-v]`, `start`, `stop`, `save`;
  - `snapshot` with `-u`, `-l` and `-d`, `reset [-y] [SNAP]`;
  - `test`: `-y`, `--no-reset`, `--snapshot`, `--`;
  - `destroy [-y]`, `images [SPEC]`, `prune`, `use [VM|--clear]`;
  - `setup-dev`: `--parts`, `--claude-token-file`, `--enrol-*`;
  - `add-work`, `push [--force] [REF]`, `fetch`, `init`, `setup`, `update`, `version`,
    `--version`.
- Help outside a git repository (new on line 182): run from `/tmp`, `devvm --help`,
  `devvm` and `devvm -n foo --help` all exit 0 and print the usage, with
  "Project: none (not in a git repository)". Dropping "a known defect" is correct.
- The default size, new on lines 150-151 and 1175: `defaults.env:10-12` holds 8, 16384 MB
  and 80 GB. The origin labels ("site settings", "the project's definition", "the
  environment", "default") match `devvm:1661-1667`. Without a terminal the values are
  taken and said: `devvm:1670-1676`.
- The `setup` ending, new on lines 122-123: the text is "Next: in a git checkout of your
  project, run: devvm create" (`devvm:587`, `tests/unit/setup.sh:159`). When a step is
  still missing it begins with "Then,". On a host without libvirt it adds `--backend`.
- `install.sh` (lines 111-118) needs no root. It links into `~/.local/bin` and refuses to
  replace a file that is not a symlink.
- License (lines 61 and 1342-1344): `LICENSE` is the MIT License and has been in the
  repository since the first commit. The link `LICENSE` resolves.
- Linux x86_64 (line 61): `design/requirements.md:331`, recorded there as the current
  state, not a requirement.
- Host support (lines 66-68): `design/requirements.md:331-340`, including "Ubuntu 22.04
  as a host only in unit tests in a container, not with VMs". CI's `unit-hosts` matrix
  includes `ubuntu:22.04`.
- The VM user has `sudo` without a password and is in the group `docker`:
  `cloud-init/user-data.tmpl:17-19`, `defaults.env:58-61`.
- Docker in the VM by default: `DEVVM_PACKAGES` contains `@docker` (`defaults.env:52`).
  What `@docker` expands to per family is in `defaults.env:47-50`.
- `/workspaces/<folder name>`: `DEVVM_WORKSPACE_ROOT=/workspaces` (`defaults.env:66-67`).
- SSH options: `ForwardAgent=no`, `ForwardX11=no`, `PermitLocalCommand=no`,
  `StrictHostKeyChecking=yes`, `ControlMaster=no` and `ControlPath=none`
  (`devvm:1417-1423`). `ssh -G` refuses a `ForwardAgent` with a path or variable
  (`devvm:1827-1881`).
- The writable-share warning comes from `create`, `start` and `reset` (`devvm:3737`,
  `4230`, `4425`, `4443`). It is given only on `qemu:///system` (`devvm:2205`).
- "Planned, not built" (lines 346-347) matches `design/requirements.md:286-287` and
  `devvm:2191-2192`: a later fix, not implemented.
- `reset`'s look into the VM:
  - 30 s and 64 KiB (`devvm:4164-4165`);
  - the messages "detached HEAD: N commits on no branch", "N stashes", "not fetched to
    the host", "cannot be compared" and the line "Everything else … is lost as well"
    (`devvm:4162-4218`);
  - no question when nothing is found (`devvm:4232-4236`);
  - the 200-character cut (`devvm:383-385`).
- The snapshot refusal on Ubuntu 24.04 and the commands it names: `devvm:4046-4072`.
- Strings and paths are present in the code:
  - `gc.worktreePruneExpire`, `trusted-definitions`, the `create --from` question and its
    no-`.devvm/` sentence;
  - `.create.lock`, `virt-install.lock`, `boot-scratch`;
  - the labels `devvm.agent=1`, `devvm.machine=1` and `devvm.gpu=all`, shown as
    `GPU: all`;
  - `definitions.git`, `/var/lib/devvm/enrolment`, `--claude-token-stdin`;
  - `claude-oauth-token`, `CLAUDE_CODE_OAUTH_TOKEN`, `OPENSPEC_TELEMETRY=0`;
  - `.devvm-cp.`, `devvm-vm`, `Enrolment:`, `Added:`, `Unsafe:`, `META_URI`;
  - `VHOST_USER_PROTOCOL_F_LOG_SHMFD`, `/var/lib/libvirt/qemu/save`, `linux2024`;
  - `~/.netrc` (`devvm:1238, 1316-1321`), prune's 7 days (`devvm:4659`);
  - `--cpus` and `--memory` (`devvm:3474`), `--userns=keep-id`;
  - the Docker network without ICC (`devvm:3530`), the FORWARD policy warning
    (`devvm:3395-3405`), the `nvidia-ctk` commands (`devvm:3348-3366`).
- `setup-dev`:
  - EPEL and CRB on Rocky, and the Rocky 10 note (`guest/setup-dev.sh:79-99`);
  - `https://claude.ai/install.sh` (`:106`);
  - `kaizen` and `mattpocock-skills` at user scope (`:111-121`);
  - Node.js 22 LTS with checksum into `~/.local` (`:124-140`);
  - the parts line format (`devvm:5556-5573`, `tests/unit/setup_dev_parts.sh:127-197`).
- `images` holds the six short names on lines 1015-1017 and 1196-1197, each with `oci`.
  The example `docker.io/rockylinux/rockylinux:9` matches.
- The `container/Containerfile` package list: openssh-server, sudo, cloud-init, tini or
  catatonit, iproute2, curl, xz. It also installs `ca-certificates` and `lsb-release`,
  which the README does not name; that is harmless.
- `tests/run.sh`: default `private lint unit`, `all`, `TESTS_JOBS`, and running a single
  file. `tests/pty_drive.py` and `tests/e2e/containers.sh` exist.
  `DEVVM_E2E_POOL_DIR` is used in `tests/lib.sh:11`.
- `tools/check_private_data.py` is identical to Werkstatt's copy (`diff -q` against
  `/home/dev/werkstatt/tools/check_private_data.py`). `.githooks/pre-push` runs it, then
  `tests/run.sh`.
- `act -j lint-unit -P ubuntu-24.04=…`: the job `lint-unit` runs on `ubuntu-24.04`.
- `.devvm/` makes the devvm VM a nested-KVM host (`.devvm/config.env`,
  `.devvm/provision.sh`). `DEVVM_TEST_COMMAND=./tests/run.sh` backs
  `devvm test [all|e2e|...]`.
- `devvm init` writes a commented `config.env` (new on line 145).
- The links `design/requirements.md`, `design/spec.md`, `images` and `LICENSE` resolve.
  So do the internal anchors used in the introduction.
- Nothing lost:
  - Every backticked term of the old text is still present. `comm` of the sorted inline
    code spans: none is only in the old text. New ones are `DEVVM_DISK_GB`, `LICENSE`,
    `design/requirements.md`, `design/spec.md` and `devvm setup-dev`.
  - Read side by side, each paragraph of the old text has its counterpart, in the same or
    a new section.
  - Dropped on purpose and correctly: "a known defect" for `--help`, the source note
    "(the owner, 2026-12-03)", and "yet" in "`--gpu` is not offered for VMs yet". The code
    still says "yet" (`devvm:3642`), but no plan in `design/` backs it.
  - Ubuntu 22.04 moved from "supported" to "only unit tests" as the brief notes. The 22.04
    hints on lines 70-72 remain and are consistent with that.

## Could not check

- **Rocky 9 containers may get catatonit, not tini from EPEL** (lines 1025-1026 and
  1036). `container/Containerfile` tries `dnf install -y catatonit` first on every dnf
  image and falls back to EPEL's tini only if that fails. If Rocky 9's repositories offer
  catatonit, Rocky 9 machines get catatonit too. In that case lines 1025-1026, 1036,
  `design/spec.md:965` and the Containerfile comment would all be wrong. Not checked:
  this needs the Rocky 9 image or its repository metadata, and the brief allows no
  network or machine. Suggested check: `podman run --rm docker.io/rockylinux/rockylinux:9
  dnf -q list catatonit`.
- Werkstatt's side: `werkstatt create`, `werkstatt-update --status`, `werkstatt-claude`.
  These are outside this repository.
- Measured behaviour that needs real hosts:
  - QEMU's refusal on Ubuntu 24.04, and Debian 13, Ubuntu 26.04 and Rocky 9 taking live
    snapshots;
  - the Docker 26/29 and Podman 5.4.2 reachability lists (lines 1082-1111). These are
    recorded as trials in `design/requirements.md:350-351` and the cited research, and
    were not re-run;
  - the Rocky 10 nftables and DOCKER-USER advice, and the SELinux pool advice.
- External pages: docs.docker.com, github.com/mattpocock/skills,
  github.com/Fission-AI/OpenSpec, github.com/nektos/act and `catthehacker/ubuntu:act-24.04`
  were not fetched.
- `devvm cp`'s detailed rules (lines 621-717) were checked only for the strings and the
  help text, not traced through `cmd_cp` case by case. `tests/unit/cp.sh` exists.
- The agent-machine mark, the readonly variables and the `DEVVM_LIBVIRT_URI` behaviour
  (lines 830-856) were checked for presence (`META_URI`, the readonly list at
  `devvm:1051`), not traced in full.

## Suggestions: true but maybe irrelevant to the readers

These are not errors. Each passage is true, but may not belong in the README.

- Lines 824-828 (`.create.lock` and `virt-install.lock` staying in the pool): an
  implementation detail, and not specific to agent machines although it is listed there.
- Lines 131-135 (`--version` with the refs `werkstatt-update` took and its `--status`):
  this is Werkstatt's release mechanics. A devvm user needs only "commit, date,
  release or candidate".
- Lines 1181-1182 (`werkstatt create` runs `devvm create` with its own terminal): this
  concerns Werkstatt. A devvm reader does not know that tool.
- Lines 936-938 (`werkstatt-claude` with Werkstatt's enrolment): the same; one site's
  enrolment, named in devvm's README.
- Lines 769-772 ("the session's rules and what counts as 'from upstream' then come from
  it"): Werkstatt's terms, which mean nothing to a reader outside it.
- Lines 845-856 (`META_URI`, "readonly variable" for `config.env` and `commands.sh`):
  internal variable names and guards. They matter to someone auditing devvm, not to a user.
- Lines 300-301 (why `start`, `reset` and `test` refuse: libvirt's virtiofsd and an
  orphaned virtiofsd): the rationale belongs in `design/spec.md`. The refusal itself is
  enough for the reader.
- Lines 609-612 (a `HOME` with another `site.env`, exported shell functions): edge cases
  of an account owner's own doing that few readers will meet.
