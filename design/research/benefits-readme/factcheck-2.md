# Fact check of README.md (commit 6652153), checker 2

Written in the agent machine `werkstatt-dev`. Not reviewed by a person.

## For people

The README was read whole and compared with `devvm`, `install.sh`, `defaults.env`,
`images`, `cloud-init/`, `guest/`, `container/`, `tools/`, `tests/`, `.devvm/`,
`.github/`, `design/requirements.md` and `design/spec.md`, and sentence by sentence with
the text it replaces (`4d217cf:README.md`).

15 findings. Two matter most, and both are about the first thing a new user meets, the
question of `create`:

- The README says twice that "anything but `y` makes nothing". The question is
  `[Y/n]`: Enter makes the VM (finding 1).
- The README says `create` shows the size and the shared folders and then asks. It asks
  after the size; the shared folders are printed after the yes (finding 2).

Three more are worth a decision: `setup` on standard input (3), `shellcheck` called
optional (4), and the "Upgrading" section, where the rewording turned instructions into
statements that read as if devvm did the step (5). The rest are small.

Nothing that is still true was lost from the old text. Nothing only planned reads as
built. All links inside the README resolve.

16 passages are listed at the end as true but probably irrelevant to the readers; they
are suggestions.

## For agents

Line numbers of `README.md` are those of commit 6652153; `devvm:N` is the script at
that commit.

### Findings

#### A. Statements the code does not back

**1. The question of `create` is `[Y/n]`, not "anything but `y`".** (new text and old text)

> README 150-152: "... and asks whether to make it; anything but `y` makes nothing."
> README 1178-1180: "... and then whether to make the VM with that size; anything but
> `y` makes nothing."

`create_size` asks `Make NAME with ... ? [Y/n]` and takes an empty answer, `y`, `Y` and
`yes` as yes; any other answer and the end of the input make nothing.

Source: `devvm:1695-1700`; `design/spec.md:140-142` ("Enter or `y` makes it, any other
answer and the end of the input make nothing"); `design/requirements.md:194-198` (F17);
`tests/unit/create.sh:389-393`.

Corrected: "... and asks whether to make it (`[Y/n]`): Enter or `y` makes it, any other
answer makes nothing." The same in line 1180.

**2. `create` asks before it prints the shared folders.** (new text)

> README 146: "devvm create      # shows the VM's size and what it shares, asks, then makes the VM"
> README 150-152: "Before it makes anything, `create` shows the size of the VM (by
> default 8 cores, 16 GiB of memory and an 80 GB disk, each with where its value comes
> from) and each folder the VM shares with the host, and asks whether to make it"

The order in the code is: size, the questions per value, the question `Make ...?`, the
limits, the pool check, the network, the line "Creating ...", and only then
`plan_mounts` and `print_shares`. The shared folders are printed before anything is
made, but after the answer; the question does not cover them. A mount whose source
folder is missing is also refused only after the yes. For a container, the mounts are
planned before the question, but printed after it as well. Line 291 of the README has it
right ("Before it makes anything, right after the VM's size, `create` prints each shared
folder").

Source: `devvm:3717` (`create_size`), `devvm:3728-3729` (`plan_mounts`, `print_shares`);
containers `devvm:3427`, `3466`, `3469`; `design/spec.md:137-147`.

Also in this sentence: the output says `memory: 16384 MB` (`devvm:1707-1714`,
`defaults.env:12`), and README 1175 says "16384 MB"; "16 GiB" is the same amount in
another unit.

Corrected, line 146: `# shows the VM's size and asks, prints what it shares, then makes the VM`.
Lines 150-152: "Before it makes anything, `create` shows the size of the VM (by default
8 cores, 16384 MB of memory and an 80 GB disk, each with where its value comes from) and
asks whether to make it (Enter or `y` makes it, any other answer makes nothing); then it
prints each folder the VM shares with the host."

**3. `setup` on standard input: the end of the input does not take every offered value.** (old text)

> README 1158-1159: "With the answers on standard input (no terminal), an empty line or
> none takes the offered value."

For the pool and the key, yes. At the question about agent machines, an empty line
takes the default, but the end of the input stops `setup` ("the input ended at the
question about agent machines. Nothing was written.").

Source: `devvm:418-427` (`setup_ask ... eof`), `devvm:495-499`; `design/spec.md:36-39`.

Corrected: "... an empty line takes the offered value; so does the end of the input,
except at the question about agent machines, where `setup` stops and writes nothing."

**4. `shellcheck` is not optional for the default run.** (old text)

> README 1290-1292: "`shellcheck` for linting and `python3-yaml` for some unit tests are
> optional (tests that need them are skipped)"

Without `shellcheck`, `tests/lint.sh` prints "shellcheck is not installed" and exits 1,
and `tests/run.sh` (default: `private lint unit`) ends with "Some tests FAILED". Only
the tests that need `python3-yaml` are skipped.

Source: `tests/lint.sh:5`; `tests/run.sh:24`, `39`; `tests/unit/cloud_init.sh:26`, `46`.

Corrected: "`shellcheck` is needed for the lint part (without it, `tests/run.sh` fails
there; `tests/run.sh private unit` runs the rest), and `python3-yaml` for some unit
tests, which are skipped without it."

**5. A test without reset does not refuse a missing shared folder.** (old text)

> README 298-299: "`status` flags it, and `start`, `reset` and `test` refuse until the
> folder is back"

`check_shares` is called by `start` and `reset`. `test` refuses only through its reset;
`test --no-reset` does not check.

Source: `devvm:4229` (reset), `devvm:4424`, `4442` (start), `devvm:5205-5208` (test).

Corrected: "... and `start`, `reset` and `test` (through its reset) refuse ...".

**6. The enrolment's script is checked after the fetch, not before.** (old text)

> README 915-917: "It stops before it fetches or sends anything when one of the first
> three values is missing, when the commit is not a full id, or when the script is not
> an executable file of that commit."

The first two stop before anything is fetched. Whether the script is an executable file
of the commit can only be seen in the commit: it is fetched to the workstation first,
then checked, and nothing is sent into the VM.

Source: `devvm:5253-5262` (before the fetch), `devvm:5327-5340` (fetch, then `ls-tree`).

Corrected: "It stops before it fetches anything when one of the first three values is
missing or the commit is not a full id, and before it sends anything into the VM when
the script is not an executable file of that commit."

**7. Without `--claude-token-file`, `setup-dev` says how to hand a token over only where the shared token's line is set.** (old text)

> README 936: "Without it, `setup-dev` completes the rest and says how to hand a token over"

The line "to give NAME a Claude token: ... setup-dev --claude-token-file FILE" is printed
only when `DEVVM_CLAUDE_TOKEN_FILE` is set. Otherwise devvm says nothing about a token.

Source: `devvm:5235-5238`; `design/spec.md:836-838`.

Corrected: "Without it, `setup-dev` runs the enrolment without a token; where
`DEVVM_CLAUDE_TOKEN_FILE` is set, it says that this token is not used and names
`--claude-token-file`."

**8. `setup-dev` puts `~/.local/bin` on the `PATH` only with the parts `claude` or `openspec`.** (old text)

> README 447-448: "`setup-dev` also puts `~/.local/bin` and `~/bin` on the `PATH` in `~/.bashrc`"
> README 242-243: "it has `~/.local/bin` on the `PATH` only after `setup-dev`"

True for the default parts. With `--parts git` or `--parts screenshots`, the line is not
written.

Source: `guest/setup-dev.sh:53-61` (`if want claude || want openspec`).

Corrected, line 447: "With the parts `claude` or `openspec`, `setup-dev` also puts ...".

**9. `cp` refuses a `~` in the VM's path; it does not take it as it is.** (old text)

> README 647-648: "On the VM's side no shell expands the path: `~` and wildcards are
> taken as they are, so `~/docs` is typed `:docs`"

Wildcards are taken as they are. `:~` and `:~/...` are refused before anything is
copied, with the path to type instead.

Source: `devvm:5133-5143`.

Corrected: "... wildcards are taken as they are, and a path that starts with `~` is
refused with the path to type instead: `~/docs` is typed `:docs` ...".

**10. The GPU example for an agent machine has no `--agent`.** (old text)

> README 1126-1127: "An agent machine gets the GPU the same way: `devvm -n NAME create
> --from REMOTE --backend podman --gpu` (or `docker`)."

Without `--agent`, this makes an agent machine only where `DEVVM_AGENT_DEFAULT=1` is in
`site.env`; elsewhere it makes an ordinary VM from a remote. The other examples of the
section spell `--agent` (README 802, 860).

Source: `devvm:2740-2745`.

Corrected: "`devvm -n NAME create --agent --from REMOTE --backend podman --gpu`".

#### B. Meaning changed by the rewording

**11. "Upgrading": instructions became statements that read as if devvm did the step.**

> README 1273-1274: "They are renamed in `.devvm/config.env` and `.devvm/commands.sh`."
> (old: "Rename them in ...")
> README 1275-1277: "`devvm setup` creates it, with the same pool directory and key as
> before." (old: "run `devvm setup` to create it, with the same pool directory and key
> as before.")

devvm renames nothing in a project's files, and `setup` reads nothing from
`~/.config/modama-devvm/`: it offers `/var/lib/libvirt/images/devvm` and the first
`~/.ssh/id_*.pub`, and the person types the old pool and key.

Source: `devvm:443-476` (no read of another file; the defaults offered); no occurrence
of `modama-devvm` in `devvm`.

Corrected: "They have to be renamed in `.devvm/config.env` and `.devvm/commands.sh`."
and "`devvm setup` creates it; the pool directory and the key are typed as they were
before."

The same pattern, weaker: README 561-562, "Later pushes of other branches only create
them; they are checked out in the VM as usual." (old: "check them out in the VM as
usual"). devvm does not check them out (`devvm:4718-4760`). Corrected: "... a
`git switch` in the VM checks one out, as usual."

#### C. New statements that say more than the code does

**12. An agent installing a package "without waiting for a person".**

> README 26-28: "The VM user has `sudo` without a password and may use Docker, so a
> coding agent such as Claude Code installs a system package in the middle of a task
> without waiting for a person"

What devvm sets up is `sudo` without a password and the group `docker`
(`cloud-init/user-data.tmpl:17-19`). Whether Claude Code runs a command without asking
is Claude Code's own permission setting, which `guest/setup-dev.sh` does not touch (no
settings file, no option).

Corrected: "... so a coding agent such as Claude Code can install a system package in
the middle of a task without a password or a person with root rights".

**13. "no forwarded SSH agent" has an opt-in too.**

> README 29-30: "The VM gets none of the host's credentials: no SSH keys, no forwarded
> SSH agent, no upstream login; a Claude Code token only on opt-in."

`devvm ssh -A` forwards the agent where `DEVVM_SSH_FORWARD_AGENT=1` is in `site.env`
(`devvm:1869-1883`; README 594-597 says so itself). The intro names one opt-in and
leaves out the other.

Corrected: "... no upstream login; a Claude Code token, or a forwarded agent for one
`devvm ssh -A`, only on opt-in."

#### D. References

**14. A reference to a section that does not say it.** (old text)

> README 1110-1112: "See [Agent machines](#agent-machines) for what this means for an
> agent's machine."

The section "Agent machines" (793-967) says nothing about what a rootless Podman machine
reaches on the network; "An agent machine in a container" (858-868) names the shared
kernel and Docker's daemon only. Either the sentence goes, or that subsection gets a
sentence, for example: "A rootless Podman agent machine reaches what the host reaches,
its services on all interfaces included (see 'What reaches a container machine, and what
it reaches')."

**15. `see "reset"` names no heading.** (old text)

> README 518-519: "(asks first if the VM holds unpushed work, see "reset")"

There is no section "reset"; the text is the paragraph **reset.** under "Usage", which
the other references name (README 309, 427: `see "Usage"`). Corrected: `see "Usage"`.

### Checked and found correct

Commands, options and output strings, each against the code:

- Intro and "First steps": `create`, `ssh` (starts in `/workspaces/<folder>`;
  `devvm:1791-1806`, `2314`), `reset` (lists and asks only when something is found),
  `destroy` (asks, `-y`), `init` (`devvm:698-722`), sudo without password and the group
  `docker` (`cloud-init/user-data.tmpl`), uid and gid of the host user
  (`devvm:1101-1104`; a uid below 1000 becomes 1000), MIT (`LICENSE`), x86_64
  (`design/requirements.md:331`: "the current state, not a requirement"; `images`: amd64
  builds only).
- "Prerequisites": the install lines (`devvm:65-75`), the order of the hints
  (`devvm:146-166`), `setup` without libvirt but with Podman or Docker and its pool
  `~/.local/state/devvm` (`devvm:455-466`), the SELinux lines (`devvm:104-110`), the
  start command for libvirt (`devvm:135-142`), sudo and the invoking user
  (`devvm:15-24`), Ubuntu 22.04 as the requirements state it
  (`design/requirements.md:340`; `.github/workflows/tests.yml`, job `unit-hosts`).
- "Installation": `install.sh` (no root, `~/.local/bin`), `update`, `version`,
  `--version` (`devvm:780-829`), the last line of `setup` (`devvm:568-585`: "Next:" where
  nothing else is to do, "Then," after a hint; `--backend TOOL` appended on a host
  without libvirt; left out with `DEVVM_NEXT_HINTS=0`).
- "Usage": `ls` with its columns, `--no-wait`, `wait`, `--help` outside a repository
  (run: exit 0, "Project: none (not in a git repository)"), `-n`, `ip`, `start`, `stop`,
  `save`, `status [-v]`, `snapshot` with `-u`, `-l`, `-d`, the refusal of a live
  snapshot with its three commands (`devvm:4052-4072`), `reset` with clock, offline
  snapshot, saved state, the list of unpushed work and each of its phrases, 30 s and
  64 KiB, printable ASCII and 200 characters (`devvm:4100-4258`).
- "Shared folders": `DEVVM_SHARE_WORKSPACE`, `DEVVM_WORKSPACE_ROOT`, worktrees and
  submodules (`devvm:1986-2005`, `2295-2313`), `gc.worktreePruneExpire`, the syntax and
  variables of `DEVVM_MOUNTS`, the printed shares, the refusal of a missing source, the
  warning about writable shares at `create`, `start` and `reset` and its absence under
  `qemu:///session` (`devvm:2194-2231`), "Planned, not built" for virtiofsd as the host
  user (`design/requirements.md:273-290`, `362`; no such code).
- "VM names", "Long-lived VMs": the default name, the order `-n`, environment, `use`,
  settings, branch (`devvm:1073-1098`), `.git/devvm-vm`, `use`, `use --clear`, the
  message on a new branch (`devvm:1607-1617`).
- "Development with Claude Code": the parts, their order and rules, the line
  `setup-dev installs: ...` in the form of the example, the refusals, Node.js 22 LTS with
  its checksum, `OPENSPEC_TELEMETRY=0`, the token on stdin, its file and the export
  (`devvm:5471-5642`, `guest/setup-dev.sh`).
- "Test runs": every option, the login shell, the push for a VM without a shared
  checkout also with `--no-reset`, `project_cmd_test` (`devvm:5168-5222`).
- "Without a shared checkout": `push`, `push REF`, `--force`, `fetch`, the refs
  `<vm>/*`, the first push and its submodules, the hints after a rejected push
  (`devvm:4706-4783`).
- "SSH": the host key, `StrictHostKeyChecking=yes`, the five options, `ssh -G` and the
  refusal of `ForwardAgent` with a path, `-A`, `-X`, `-Y`, `DEVVM_SSH_FORWARD_AGENT`
  from `site.env` alone (`devvm:1410-1425`, `1835-1886`, `1014-1023`).
- "Copying files": the forms of the arguments, docker's rules, no options, two VMs,
  the new folder `.devvm-cp.XXXXXX`, each of the five stops, the links kept and refused,
  the "Try it" example (`devvm:4785-5160`).
- "A VM from a remote", "Agent machines": every option of `create --from`, the forms of
  a remote, the question and its exact words, `trusted-definitions`,
  `--trust-unread-definition`, `-y`, the line for a commit without `.devvm/`, the owner
  and the agent account, the stored definition, the mark and what happens without it,
  the lock files, `add-work`, the enrolment's four values and their order of precedence,
  the call of the script, `/var/lib/devvm/enrolment/`, the token file's mode
  (`devvm:2504-3130`, `5228-5380`).
- "Machines in containers": the backends, the label `devvm.machine=1`, the refusals of
  snapshot, reset, save and test, `DEVVM_CONTAINER_TOOLS`, the image tags, the packages
  of `container/Containerfile`, tini and catatonit, `devvm-start`, Podman's port on
  `127.0.0.1`, Docker's network `devvm-<machine>` without traffic between containers,
  `--userns=keep-id`, the refusal of writable folders where ids are not mapped,
  `Unsafe:` in `status`, `--cpus` and `--memory`, `--gpu` and its two prerequisite
  commands, `GPU: all` (`devvm:231-376`, `2142-2231`, `3134-3606`).
- "Configuration", "Project configuration": the order of the settings, the limits, the
  defaults of `defaults.env`, the image SPEC and its checks, `images`, `prune` and its
  7 days, the old variables that stop `create`, `DEVVM_PACKAGES` and `@docker`,
  `provision.sh`, `commands.sh` and each helper of the table.
- "Developing devvm": `tests/run.sh` and its arguments, `TESTS_JOBS`, the pre-push hook,
  the workflow's jobs and its trigger (pull requests and a manual run), the `act` line's
  job name, `.devvm/` of this repository.
- Links: all 18 links to anchors resolve to a heading; `images`, `design/requirements.md`,
  `design/spec.md` and `LICENSE` exist.
- The known open points of the brief: `--help` outside a repository works
  (`devvm:1091`); Ubuntu 22.04 matches the requirements; the default size matches
  `defaults.env:11-13`; `LICENSE` is the MIT licence.

Old text against new: every sentence of the old text is in the new one, word for word
or reworded, except the "known defect" of `--help`, Ubuntu 22.04 as a supported host,
the note "(the owner, 2026-12-03)" in the SSH section, and "yet" in "`--gpu` is not
offered for VMs yet" (the message of `create --gpu` still says "yet", `devvm:3642`).

### Not checked

- What other programs do: Docker's and Podman's network behaviour and the versions
  "tried with" (README 1082-1112), Docker's documentation as cited (86-87, 1073-1076,
  1090-1091), virtiofsd without `--posix-acl` and AppArmor (303-304), QEMU's message
  (308), "Debian 13, Ubuntu 26.04 and Rocky 9 take them live" (310; the requirements
  name Debian 13 and Ubuntu 26.04 only), `~/.profile` on Debian and Ubuntu (125-128).
- Claude Code: that the first start asks for a login and stores it in the VM only
  (419-420), `claude setup-token` and its validity (489-491), the name clash of
  `code-review` (438-440).
- Werkstatt: `werkstatt-update` (134-135), `werkstatt create` (1181-1182),
  `werkstatt-claude` (937-938). The spec repeats the first two (`design/spec.md:145-146`,
  `1140-1142`); devvm's code does not show them.
- External links were not fetched; the `act` image name was not checked.
- Nothing was run but `./devvm --help` (in the worktree and in `/`); no VM, no test.
- "A shared folder removed on the host later ... stays mounted in a running VM, but
  empty and not writable" (297-298): from the spec (`design/spec.md:452`), not from code.

### True, but probably irrelevant to the readers (suggestions)

- 131-135, `--version` and the refs of `werkstatt-update`: only a Werkstatt user knows
  the command; "release or candidate, from the clone's refs" would do.
- 1181-1182, "`werkstatt create` runs `devvm create` with its own terminal": says
  nothing to a reader of devvm.
- 937-938, `werkstatt-claude`: describes another project's enrolment.
- 824-828, the lock files `create.lock` and `virt-install.lock` and libvirt's pool
  `boot-scratch`: an implementation note, and under "For an agent machine" although both
  locks hold for every `create`.
- 300-301, why libvirt could not start virtiofsd and what a failed `reset` left: the
  reason for a refusal the sentence before already states.
- 303-310, `--posix-acl`, AppArmor, `memoryBacking` memfd, the QEMU message: the reader
  needs "no ACLs or `chattr` on the share, use a volume" and the snapshot limit, which
  "Prerequisites" and "Usage" already give.
- 227-229, printable ASCII, `?`, squeezed spaces and 200 characters in the list of
  `reset`: a detail of the output's form.
- 587-589, why connection sharing is off (`devvm ssh ... tail -f` and `create`): the
  history of a fix.
- 609-615, another `HOME`, an exported shell function, an own `ssh` in `commands.sh`:
  cases a reader who can do them knows.
- 713-717, a sparse file of 1 TB: an edge case behind "cp sets no limit on size".
- 1020-1035, how the container image is built, tini from EPEL, catatonit, and the two
  `rmi` lines: for the maintainer; "built once, removed by `prune`, rebuilt after
  `rmi`" would do.
- 1097-1102, Docker's default address pools: a general property of Docker networks.
- 1214-1216, the variables of earlier versions that are no longer read: belongs to
  "Upgrading", and `create` names them itself.
- 1267-1283, "Upgrading from the version in the data management system repository":
  concerns only those who used devvm in that repository.
- 86-87, 1083, 1110-1111, "read 2026-12-12", "tried with Docker 26.1.5 ...": the
  provenance of a statement, which the spec keeps.
- 1311-1322, how the unit tests stub libvirt and how the e2e tests type a passphrase:
  the comments at the top of `tests/lib.sh` and `tests/e2e/lifecycle.sh` say it where it
  is needed.
