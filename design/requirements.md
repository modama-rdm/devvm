# devvm: requirements

Reconstructed on 2026-11-04 from the git history, the code, the README, GitHub issues
and PRs, the hallway test of 2026-11-03 and the Claude Code sessions of this
repository. Only what these sources show is listed. Sources in brackets: commit
hashes, `#n` for GitHub issues and PRs, `README`, `HT` for the hallway test (its
report, `docs/hallway/`, was deliberately not committed), `S` for a statement of the
owner in a Claude Code session, quoted where it gives a reason. How it is built and why: [spec.md](spec.md).

## Demand

devvm started on 2026-10-27 in the data management system repository ("modama") to run
its `deploy/` services and its Docker-based tests isolated from the host [e11fd57].
Within a week it became a generic tool for any git repository [8d96122], moved into a
repository of its own [65f2b6e], and gained a mode for coding agents [be74a09, #1].

The problem it solves: a devcontainer is not enough when the work needs Docker Compose
orchestration (membership in the `docker` group is effectively root), privileged
containers, kernel and system settings, system-wide installs, or a coding agent that is
free to do all of that, while its mistakes must not hit the host [README].

## Users and use scenarios

| Who | Scenario | Source |
|---|---|---|
| Developer | Works on several branches in parallel, each in a git worktree with a VM of its own; edits on the host, runs services and tests in the VM | README, 1b229a0 |
| Developer with a coding agent | Runs Claude Code in the VM with `sudo` and Docker; reviews its commits in the worktree on the host and pushes upstream from there | README, be74a09, #1 |
| Test runner (human, script, CI) | Runs the project's tests from a known VM state and gets their exit status | 5baa2a1 |
| Tester of a fixed commit | Keeps a long-lived VM that shares nothing with the host and receives commits by push | README, c3df199 |
| Developer with a long-lived VM | Keeps one VM for weeks or months, across a series of branches in the same checkout, and addresses it by a name of its own | user, 2026-11-04 |
| Agent that pushes by itself | Works in a VM made from a Git remote, with no checkout on the workstation; the VM clones its work repository and pushes from inside | uellue-bot/devvm#3 |
| Host owner | Limits the size of the VMs that projects may create | 00393ca |
| devvm developer | Develops and tests devvm inside a devvm VM, with nested VMs ("self-hosting") | 9671719, #1 |

## Functional requirements

- **F1 One VM per checkout.** The VM of a checkout is named after the project and the
  branch, so that every worktree gets its own VM, disk, snapshots and host refs. Other
  VMs are addressed by name. [1b229a0, README] The name is a default, not a lifetime:
  a VM may outlive its branch and be kept under a name of its own, set once per
  checkout (`devvm use`); the documentation must not suggest otherwise (a colleague
  read "disposable" and "one per branch" as short-lived). [user, 2026-11-04] A VM made
  from a remote (`create --from`) has no checkout and so no branch to be named after:
  its name is given with `-n`. [uellue-bot/devvm#3]
- **F2 Shared checkout, like a devcontainer.** The checkout is shared read-write with
  the VM at `/workspaces/<folder>`. Files have the same owner on both sides, and commits
  made in the VM are commits in the host repository. [c3df199]
- **F3 Linked worktrees work in the VM**, including their submodules: `git status` in
  the VM behaves as on the host. [c3df199, #8]
- **F4 Further mounts** in devcontainer `mounts` syntax: host folders (read-write or
  read-only) and folders on the VM's disk ("volumes"). [c3df199] `create` says what it
  shares, each folder writable or read-only, or that it shares none, before it makes
  anything. [uellue-bot/devvm#2; the principal, answer 79 in Werkstatt's
  `openspec/stage-3-answers.md`: "Yes sounds reasonable. KISS"]
- **F5 Unshared mode.** A VM can also share nothing and get commits by `push` from the
  host, which in turn `fetch`es the VM's branches. [8d96122, c3df199] `push --force`
  updates the VM's branch after an amend or rebase. [modama-rdm/devvm#21] A second unshared
  mode: a VM made from a Git remote (`create --from`) with nothing of the workstation's
  checkouts; it clones its work repository itself, and `push` and `fetch` refuse.
  [uellue-bot/devvm#3]
- **F6 Ready to use after `create`**: base image, packages, the project's provisioning,
  and a snapshot "clean" to return to. `create` reports progress and the next steps.
  [b9afb11]
- **F7 Snapshots**: create, update, list, delete, and `reset` to one; after `reset` the
  VM's clock is current. Updating exists because a snapshot can be taken too early
  ("I have now a dev2 since dev was taken too early"); listing shows names, which "would
  be relevant"; `snapshot --help` must not create a snapshot named `--help`; `reset`
  says what is unpushed in the VM (changed files, commits on no remote) and asks before
  it reverts, and asks when it cannot look; `-y` skips the question. [4ba05da, cee2fca,
  S, uellue-bot/devvm#6, measured 2026-12-01]
- **F8 Test runs**: `devvm test` resets to a snapshot, runs the project's test command
  with the given arguments in the checkout, and exits with its status; its reset asks as
  F7's does (`-y` skips the question; `--no-reset` neither looks nor asks).
  [5baa2a1, uellue-bot/devvm#6, measured 2026-12-01]
- **F9 Project configuration** committed with the project: settings, a provisioning
  script and project-specific commands. [8d96122] It is read from the checkout of the
  current folder; for a VM made from a remote, from the copy of the remote's `.devvm/`
  stored for that VM in the pool, and from nowhere else. [uellue-bot/devvm#3]
- **F10 Layered settings**: defaults < site < project < environment, with one exception:
  the site's size limits cannot be raised by a project. The owner: "an important point
  for a site is to set an upper limit for storage, CPU and RAM to not exhaust the host's
  resources. Defaults per site don't really make sense." Rejected: site settings over
  the project's (the earlier order), and clamping silently to the limits. [00393ca, S]
  `devvm setup` settles the site's defaults with the user, also whether VMs are agent
  machines by default and the agent account's login; run again, it offers the values
  there, keeps every line it does not ask about and says which lines it changed.
  [the principal, 2026-12-02: "`devvm setup` would be a good place to settle the
  defaults with the user, no?"; Werkstatt's change d7-devvm-agent-machine, decisions 10
  to 13] When `setup` stops, it says plainly that the setup did not complete, why, that
  nothing was written and what to do; with no SSH key it names `ssh-keygen`.
  [uellue-bot/devvm#18] A pool folder the user cannot write to stops `setup`, and
  `create` before its first write, with what to do, not with a bare "Permission denied"
  at `create`. [uellue-bot/devvm#35, from modama-rdm/devvm#16] A complete `setup` ends
  with the next command, `create` in a checkout, as `install.sh` and `create` end with
  theirs. [uellue-bot/devvm#36, from modama-rdm/devvm#16] `create` shows the size of the VM with where each value comes
  from, lets each be changed and asks to confirm, at a terminal; without one it takes
  and says them. The limits stay. [uellue-bot/devvm#22: the principal, 2026-12-07,
  "ask and confirm, like werkstatt does it now. I liked that."] A second exception:
  further public keys that may log in to a machine (`DEVVM_SSH_EXTRA_PUBKEYS_FILE`, beside
  `DEVVM_SSH_PUBKEY_FILE`) come from `site.env` or the environment only, never from a
  project's `.devvm/` or a remote's stored definition, so that a project cannot open its
  machines, an agent machine above all, to a key of its choice. [modama-rdm/devvm#24,
  sk1p: "I copy (or let Claude copy) my own ssh pubkey, as I want to connect directly
  ... So if I could put my pubkey into the devvm config instead, that would work without
  additional friction."; the principal, 2026-12-15: "171 yes, go ahead"] They are given
  as one file in the `authorized_keys` format, not as a list of paths, so that a path
  may hold spaces. [item 215, the principal, 2026-12-16: "How does that work with paths
  that contain whitespace? Should be given an example to users since not obvious to
  everyone", and "in a file sounds clean and reusable"] The same holds
  for `DEVVM_SSH_PUBKEY_FILE`, the main key, which a project could otherwise swap for
  another key file on the host. [uellue-bot/devvm#41, found in the review of
  modama-rdm/devvm#24; the principal, 2026-12-15: "175 yes file it"]
- **F11 Development setup**: `setup-dev` copies the host's git identity, installs Claude
  Code, and optionally passes a Claude Code token so that new VMs need no login. It also
  installs the kaizen plugin, the owner's "personal collection" of skills, by default,
  and the tools for terminal screenshots its hallway test needs, and the two companions
  kaizen recommends, Matt Pocock's skills and OpenSpec ("let's push it on people a bit
  unless they complain") [owner, 2026-11-06]. The token exists
  because "logging in to claude over and over again was annoying". [be74a09, fab53b7, #1, S]
  Each of these parts can be left out, or chosen alone, with one list in `--parts` or
  `DEVVM_SETUP_DEV_PARTS`; the default stays all parts, none is off by default. This lifts
  the "without an opt-out" of 2026-11-06 for every part, the plugins included: a user
  asked for the git identity alone [modama-rdm/devvm#16, uellue-bot/devvm#39, candidate A
  of its proposal; the principal, 2026-12-15, in the session of the agent machine
  `werkstatt-dev`: "I like optionA, let's run with that!", recorded on uellue-bot/devvm#39
  in the comment "Recorded from the principal's session …" of the same day]. The answers
  to the proposal's questions 1 to 5 are built as the session's leans, not confirmed one
  by one; above all question 4, this lifting of "without an opt-out".
  On an agent machine (F15) `setup-dev` instead runs the enrolment that the site names in
  `site.env`, at a full commit id, through a fixed interface, with no git identity and
  no installs of its own; the Claude token is the machine's own, named on the command,
  on standard input; the shared token's line is not used there (it stopped `setup-dev`
  until the owner, at the first rollout: "They name the token file, we use it, end of
  story." [owner, 2026-12-09]). [uellue-bot/devvm#7; the principal
  in Werkstatt's `openspec/stage-3-answers.md`, answers 1 ("Yes!") and 54; Werkstatt's
  changes d7-6-enrolment-interface and d7-devvm-agent-machine, decisions 1 to 3, 6]
  The enrolment may also be named with options of `setup-dev`, which win over
  `site.env`; the values used are kept per machine, used by a later `setup-dev` without
  options, and shown by `status`, so that `werkstatt create` can name the enrolment
  without editing `site.env`. [Werkstatt's change w1-werkstatt-commands, requirements D1
  and D2; the principal, 2026-12-04: "sounds reasonable, let's try it that way!"]
  At a terminal, a key that needs its passphrase is asked for once by `setup-dev`, not
  refused, with no ssh-agent to start ("I'm running into this issue every time we move
  from development to the host, and I don't want to start SSH agents left and right",
  then "just let the user enter the passphrase"; on the risk of the open connection:
  "That's like breaking into a prison instead of out of it. I think that's acceptable
  for the setup." [the principal, 2026-12-15, Werkstatt's chat items 124, 125])
- **F12 Installation and update** from a git clone, without root, also from one checked out at a tag or commit.
  [c071b47; uellue-bot/devvm#10, trial of 2026-12-01] `devvm --version` says which
  commit runs, its date, and whether it is a release or a candidate, without the
  network. [uellue-bot/devvm#16, field test of 2026-12-07]
- **F13 Lifecycle**: list, status, start, stop (both wait until done), destroy, and
  pruning of unused base images. [4ba05da, 00393ca] Save to disk, so that a VM frees
  its RAM and CPUs and survives a host reboot, and restore; status and ls show the
  state. [user request, 2026-11-04]
- **F14 Copying files**: `devvm cp` copies one file or folder into or out of a VM, with
  the rules of `docker cp`: "follow docker here, as far as practical / applicable"
  [owner, 2026-12-02; uellue-bot/devvm#5]. Without a shared folder there is no other
  quick way, and plain `scp` fails on the host key [uellue-bot/devvm#5]. Out of a VM, a
  folder is merged into an existing one as docker does, and `cp` stops where something
  would be written through a link that already lies in the destination [owner,
  2026-12-02, choice (a) of question d5-a].
- **F15 Agent machines.** `devvm -n VM create --agent --from REMOTE` makes a VM marked,
  for its life, as an agent machine: it shares nothing with the workstation, gets no
  forwarded SSH agent whatever the site allows, none of the person's git identity, and
  `--no-agent` makes an ordinary VM. One line in `site.env` makes `--agent` the default
  of a workstation. An agent machine is made from a remote only. The mark is read before
  any project file and fails closed: a mark that cannot be written leaves no VM, one that
  cannot be read stops the command. `destroy` removes an agent machine's host key.
  [uellue-bot/devvm#7; the principal in Werkstatt's `openspec/stage-3-answers.md`,
  answers 74 ("That sounds like agood idea!") and 76 ("sounds good!"); Werkstatt's change
  d7-devvm-agent-machine, decisions 4, 5, 8 to 8e, 9]
  An agent machine may hold further work repositories: `add-work REMOTE [--branch B]`
  clones one into the running machine as `create --from` clones the first, refusing a
  name the machine holds; `status` lists every checkout, and `setup-dev` passes the
  enrolment one checkout and upstream per repository, the definition's first. Only the
  first repository's `.devvm/` defines the machine. [uellue-bot/devvm#7; the principal's
  review of Werkstatt's pull request 24, 2026-12-04: "Command to add another upstream and
  fork to a VM since that happens quite often"; Werkstatt's change
  w2-several-repositories, D4 and D5, question 6: "sounds about right!"]

- **F16 Machines in containers.** `create --backend podman|docker` (or `DEVVM_BACKEND`)
  makes the machine a container; libvirt stays the default, and the backend is fixed for
  the machine's life. Afterwards the same commands work ("A switch specified in `create`
  for werkstatt and devvm, and after that it works the same"); `ls` lists all machines
  with their backend; a name is unique across the three, and `create` refuses while an
  installed backend does not answer, naming a setting (`DEVVM_CONTAINER_TOOLS`) that
  leaves a container tool out on purpose [the hallway test of 2026-12-12, bug 1; the
  lean of Werkstatt's item 98, not yet the principal's word]. What containers do not offer
  (snapshots, `reset`, `save`, `test` with a reset, Docker inside) is refused with what
  to do instead. An agent machine may be a container, and the documentation says that a
  container shares the host's kernel and that Docker's daemon runs as root. No systemd in
  a container and no added capability, Podman and Docker alike. `create --gpu` gives a
  container the host's NVIDIA GPUs, an agent machine's too (`create --from … --gpu`,
  the principal, 2026-12-14); not yet for VMs. [the principal in Werkstatt's
  decision record, round 136, items 361 to 365 (leans 76, 77, 79), and round 137, items
  366 and 367 ("yes I'd say so"); Werkstatt's change `containers`; uellue-bot/devvm#29]
  `ls` lists every machine on the host, those of other projects and agent machines too;
  `-a` is still taken and changes nothing. [the principal, 2026-12-15: "I've been using
  `devvm ls -a` pretty much exclusively now with agent machines. I think we can just make
  that behavior the default"; Werkstatt's round 141, item 399]
  The longest name sets the width of `ls`'s first column; where this checkout has no
  machine of its default name, `ls` and "No VM" say how to reach a listed one
  (`-n NAME COMMAND`); Docker's report of a copy stays out of `create`'s output unless the
  copy fails. [uellue-bot/devvm#30 ("113 yes", "114 ok I guess?"); modama-rdm/devvm#23;
  the principal, 2026-12-15: "138 yes please go ahead!"]

- **F17 Questions that confirm a step default to yes.** The questions of `setup` and
  `create` that confirm a step the person started take Enter as yes (`[Y/n]`); the end of
  the input is no answer and makes nothing. On a later `setup`, Enter keeps what
  `site.env` says. Questions that guard data or the host (`destroy`, `reset`, trusting a
  remote definition) stay `[y/N]`. [uellue-bot/werkstatt#114, the principal: "Many
  questions during setup should default to y and not n"; Werkstatt's round 141, items 395
  and 398]

## Non-functional requirements

- **N1 The VM protects the host system.** No host credentials go into the VM, except a
  Claude Code token on opt-in, and no SSH agent forwarding: devvm's connections set
  `ForwardAgent=no`, `ForwardX11=no` and `PermitLocalCommand=no` against the user's SSH
  configuration, and `devvm ssh -A` is refused, with one exception: a workstation whose
  `site.env` has `DEVVM_SSH_FORWARD_AGENT=1` allows `-A`, with a warning, except into an
  agent machine (F15), and no git identity goes into an agent machine. Upstream
  pushes happen on the host. [README, be74a09, uellue-bot/devvm#4; owner, 2026-12-02:
  "Make the state off, refused the default, and say how to enable when refused, and
  short reference why that is maybe not the best idea."; "Warning on `-A` would be
  enough IMO."]
- **N2 Verified SSH**, not trust-on-first-use; a re-created VM keeps its identity.
  [README] An agent machine does not: one made again under the same name gets a new
  host key, so that it cannot be taken for the old one. [uellue-bot/devvm#7] A devvm
  command ends independently of other SSH sessions to the VM: its connections neither
  become nor use a shared master of the user's SSH configuration (`ControlMaster auto`),
  only the one `setup-dev` opens itself. [uellue-bot/devvm#38, from modama-rdm/devvm#16:
  `create` waited for cloud-init until a `devvm ssh ... tail -f` ended]
- **N3 Reproducible VMs**: the base image is pinned to a release and checksum-verified.
  [README]
- **N4 No root for daily use**: membership in the `libvirt` group is enough. Under
  `sudo`, files and SSH still belong to the invoking user. [README, code]
- **N5 Predictable CLI** (from the hallway test): one devvm message instead of raw
  libvirt errors; commands refuse arguments they do not take; help on stdout with exit
  0, also outside a git repository [uellue-bot/devvm#27]; the error after a long usage text; a confirmation without a terminal fails and says
  how to skip it (`destroy`, `reset`, `test`); devvm's own words instead of virsh's
  output; a hint repeats `-n NAME` where the user gave it. [HT, 00393ca, a15003f;
  uellue-bot/devvm#10, trial of 2026-12-01] Hints for missing prerequisites come in the
  order to follow them: the install of the packages before the group `libvirt`.
  [uellue-bot/devvm#17, field test of 2026-12-07]
- **N6 Fail early and loudly**: commands on a missing VM fail at once, not after
  timeouts; a network that cannot be started stops `create` with libvirt's message
  before a disk exists [uellue-bot/devvm#10, trial of 2026-12-01]; `start` and `reset` start an
  inactive network as `create` does [modama-rdm/devvm#17; `reset`: the principal,
  2026-12-15, "144 yes"]; a pool the QEMU user cannot
  reach stops `create` before the base image is downloaded [uellue-bot/devvm#27];
  failed provisioning
  makes `create` fail, with the end of the log; a waiting
  command says what it waits for. A missing mount source triggers "an actionable error
  message and abort", whose remedy is to "remove the setting or fix the path", at
  `create` and before libvirt starts or reverts the VM. [4ba05da, b9afb11, S]
- **N7 Few dependencies**: bash, git, libvirt, `virt-install`, `qemu-img`, and
  `virtiofsd` for shares; `setfacl` (the package `acl` of Debian, Ubuntu and Rocky), with
  which devvm gives QEMU's user the sockets of the shares it serves (N10) [the principal
  on uellue-bot/devvm#40, 2026-12-16, on a draft that names it: "LOVE IT! Please build
  like this."]; for `cp` (F14), GNU `tar`, `cp` and `find` on the host and
  `tar` and `cp` in the VM, in the base system of every family of the set; `stdbuf` of GNU coreutils for
  the enrolment's output (uellue-bot/werkstatt#46). The tests are plain bash;
  `shellcheck` and `python3-yaml` are optional. The private-data check of the
  repository's own tests and hook needs `python3`, standard library only (owner,
  2026-12-09). [README; d5] In Rocky guests, Docker CE from Docker's own rpm
  repository (`download.docker.com/linux/rhel`), since Rocky has no Docker package,
  signed with Docker's key as devvm ships it (`cloud-init/docker-ce-rhel.asc`);
  in `setup-dev` on Rocky, EPEL and CRB for xdotool and ImageMagick. Both accepted by
  the owner [round 137 of Werkstatt's record, item 373; Werkstatt's change `distros`,
  decisions 8 and 10]. Optional, each only for its backend (F16): Podman or Docker
  on the host, the NVIDIA Container Toolkit for `--gpu`; in the container image, the
  distribution's `tini` (Rocky 9: from EPEL; Rocky 10: `catatonit` instead),
  `openssh-server`, `sudo`, `cloud-init`, `iproute2`, `curl`, `xz`. [Werkstatt's change
  `containers`, decision 14; flagged in uellue-bot/werkstatt#108]
- **N8 Tested**: lint, unit tests without VMs, and an end-to-end test with real VMs,
  also in CI on a KVM runner. New behaviour comes with tests. A test that skips in CI
  while CI reports success is a defect. The e2e test includes `setup-dev`, accepting the
  network dependency and the longer CI run. [5baa2a1, e71de32, f1ba365, S]
- **N9 Trust model**: a project's `.devvm/` is code that runs on the host and in the VM,
  like a Makefile; use devvm only in repositories you trust. [README] For `create
  --from`, a remote's `.devvm/` runs on the host only after the person said, at a
  terminal, that they trust exactly that content, or passed
  `--trust-unread-definition`; a changed content asks again. The owner: "Maybe instead
  add a 'do you trust this folder / remote' question like Claude does it? and `-y` to
  override?", and on the bot's fork: "Warn, say what is what, but no refusal." A
  checkout's `.devvm/` runs as before. [owner, 2026-12-02 and 2026-12-03, quoted in
  Werkstatt's change d3-create-from-remote]
- **N10 Root in a machine leaves no file of root's on the host.** A file that root in a
  machine writes into a shared folder is not owned by root on the host and is not
  setuid or setgid to root. Rootless Podman maps root of the machine to a subordinate
  id of the user (`--userns=keep-id`). Docker runs root of a container as root of the
  host and cannot map the ids of one container, and Podman run as root (devvm as root)
  is rootful and does the same; there, a writable shared folder is refused at `create`,
  unless Docker maps the ids of all its containers (rootless, or `userns-remap`), and
  `start` warns about a machine made with one earlier. A tool that cannot be asked
  (`docker info` or `podman info` fails) counts as one that does not map, and the
  messages say so.
  **libvirt VMs:** libvirt runs virtiofsd as root under `qemu:///system`, and no
  released libvirt can map the ids of a share for it (virtiofsd refuses `--uid-map` as
  root; libvirt passes no `--translate-uid`), so root in a VM could leave a setuid-root
  program or a device node in a writable shared folder, the default shared checkout
  included. devvm therefore runs one virtiofsd per shared folder itself, as the host
  user, with the guest's ids squashed to the user's (`--translate-uid`), and libvirt
  connects the VM to its socket, which lies in the pool beside the VM's disk [the
  principal on #40, 2026-12-16, 247: "This sounds sensible to keep them together."]:
  files root in the VM writes are the user's, device
  nodes and changes to root's files are refused (spec.md, "Shared folders served as the
  user") [the principal on uellue-bot/devvm#40, 2026-12-16, on the draft from the user's
  side: "LOVE IT! Please build like this."; probes P-13 to P-18 of the research note
  `design/research/shared-folders.md`, branch `share-research`]. Where devvm cannot
  (virtiofsd before 1.13, as on Ubuntu 22.04 and 24.04; devvm run as root), and for a
  VM made before it did until its next start while it is off, `create`,
  `start` and `reset` warn when a VM on `qemu:///system` has a writable shared folder,
  once per command, naming the folders and that `DEVVM_SHARE_WORKSPACE=0` or read-only
  folders avoid it (a session libvirt runs virtiofsd as the user) [the principal on
  uellue-bot/devvm#40, 2026-12-15: "as a fallback we just warn about the setuid
  issue"]. A read-only share
  holds against root in the VM, also after a remount read-write in the VM (virtiofsd
  `--readonly`; e2e test). A request to libvirt to map the ids is to be filed (the
  principal posts it). [probe of 2026-12-15: in a VM of `devvm create --no-agent`, root made
  a copy of `/bin/sh` in the shared checkout that was `-rwsr-xr-x root:root` on the host
  (libvirt 11.3.0, virtiofsd 1.13.2); root in a Docker 26.1.5 container did the same in
  a bind mount, in rootless Podman 5.4.2 the copy was `-rwsr-xr-x 100000:100000`; an
  `<idmap>` made virtiofsd stop with "uid_map can only be used by unprivileged user";
  the principal, 2026-12-15: "Yes let's fix that here"; on containers: "162 probably
  should also be implemented for docker and podman, as far as that is possible?"; on
  the questions that followed: "167 c then b, 168 warn, 169 I'd state it openly.";
  review of the branch, M1: a reviewer's probe with `sudo podman run --userns=keep-id
  --user 0:0 -v DIR:/d` left `-rwsr-xr-x 0 0` on the host]

## Ways of working

From the owner, in the sessions [S]:

- Ask before adding a third-party dependency ("thank you for asking before pulling
  external stuff"); the ER-C instructions say the same.
- Commit when asked. The owner pushes and merges from the host; the development VM has
  no GitHub credentials.
- Try workflow changes locally with `act` before pushing; put such hints "where users
  and agents can find it" (README, `CLAUDE.md`).
- The kaizen plugin's standing instructions for agents apply, merged into `CLAUDE.md`
  ("Working rules"). [owner, 2026-11-06]
- The checks as in Werkstatt ("Apply the same work and pattern to the checks there, like
  we did for werkstatt. SImilar goals."): a fast check before each push, a private-data
  check of every push, the whole suite "after larger changes that reasonably could have
  side effects, and once before handing over", and CI "not on push, but on PR". The
  private-data check is a copy of Werkstatt's until Werkstatt's project check replaces it
  (uellue-bot/werkstatt#86). [owner, 2026-12-09]
- Test with an SSH key that needs a passphrase: the tests' key has one, and the e2e tests
  run `ssh`, `wait` and `setup-dev` without ssh-agent at a pseudo terminal, each within a
  time limit and asking at most once. ("Test always with an SSH key that needs a
  passphrase. Recurring issue from testing to real host where the ssh passphrase prompt
  messes things up", uellue-bot/werkstatt#114; Werkstatt's round 141, item 398)
  [owner, 2026-12-15]

## Operating conditions

- Host: Linux x86_64 (the current state, not a requirement) [owner, 2026-11-04] with KVM and libvirt (`qemu:///system`). Debian 13 and Ubuntu 26.04
  work; live snapshots of a VM with a share fail with Ubuntu 24.04's virtiofsd and QEMU,
  so devvm refuses them there and names the commands to take them while the VM is off
  [6837c1e, fd65f74; hallway test of Werkstatt's change `distros`, 2026-12-12; the owner,
  2026-12-13: "I'd refuse a snapshot and tell the user to shut it down themselves, citing
  the command for that."]. Rocky 9 and 10 work as hosts (SELinux enforcing, the pool under
  `/var/lib/libvirt/images`); on a host with Docker and libvirt's nftables backend
  (Rocky 10), Docker's forward policy drops the guests' traffic until two
  `DOCKER-USER` rules allow it (README) [probe P3 of Werkstatt's change `distros`,
  2026-12-12]. Ubuntu 22.04 as a host only in unit tests in a container, not with VMs.
- Guest: Debian 13 cloud image (amd64) with Docker by default [e11fd57, code]; any
  release of Debian, Ubuntu LTS and Rocky in the distributor's standard support, chosen
  with `--image` or `DEVVM_IMAGE`, a short name of the table `images` or a cloud image's
  URL with its checksum ("support both as a host and as a guest all supported stable
  versions of Debian, Ubuntu and Rocky … an option to insert a parameter or URL to
  specify the guest") [owner, round 136 of Werkstatt's record, item 361; Werkstatt's
  change `distros`]. Probe P1 made a guest of each of the six names with ssh, sudo, a
  share and Docker; Rocky 10 guests lack Xvfb and xdotool [round 137, item 369].
  A container: an image built on the distribution's own container image of the same short
  names (key `oci` of `images`) or an OCI reference, without systemd or Docker (F16).
- Containers: tried with rootless Podman 5.4.2 and Docker 26.1.5 on Debian 13, cgroup v2
  (Werkstatt's research `design/research/containers-gpu-2026-12.md`, probes P-B1 to P-B7).
- About 100 GB of disk per VM in the pool directory. [README]
- Nested VMs work (devvm's own development and its e2e test). [9671719]

## Known limitations, accepted

- With a shared checkout, the VM protects the host system, not the shared files:
  `git clean -fdx` in the VM acts on the host checkout. [README]
- The share supports no POSIX ACLs or `chattr`; volumes cover that. [c3df199]
- Where virtiofsd is older than 1.13 (Ubuntu 22.04, 24.04) or devvm runs as root, root
  in a libvirt VM can leave a setuid-root program or a device node in a writable shared
  folder; `create` and `start` warn (N10). [the principal, 2026-12-15: "167 c then b";
  on uellue-bot/devvm#40: "as a fallback we just warn about the setuid issue"]
- A libvirt VM with a shared folder starts only through devvm (`start`, `reset`,
  `create`): libvirt alone (`virsh start`, autostart) finds no virtiofsd at its socket
  and refuses. [uellue-bot/devvm#40, the draft the principal approved: "devvm start is
  the way"]
- Mounts are fixed when the VM is created. [README]
- `devvm ssh CMD` is plain `ssh` apart from its directory: no login shell, arguments
  re-parsed; arguments that begin with an option are first checked with `ssh -G`, and
  refused if they switch on agent or X11 forwarding (N1). [HT, README, uellue-bot/devvm#4] It runs in the workspace, where a login starts: a first user
  ran `devvm ssh ./test.sh` and got "No such file or directory". [owner, 2026-11-07,
  hallway test 2026-11-07]
- Branch names that differ only in non-alphanumeric characters (`a/b`, `a-b`) map to
  the same VM name; no detection. [HT; owner, 2026-11-04]

## Open questions

See the end of [spec.md](spec.md).
