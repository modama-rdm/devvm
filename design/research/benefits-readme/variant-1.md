<!--
This variant of README.md. Left out or changed on purpose, against the current text:

- "outside a git repository [devvm --help] fails with 'Not in a git repository, no default VM: pass -n VM'
  (a known defect)": out of date. `devvm --help` prints the usage with exit 0 outside a git repository
  (tests/unit/cli.sh, test_help_outside_a_git_repository; run from /tmp in the inventory). The draft says
  that it works there.
- "Hosts of ... Ubuntu 22.04 ... are supported": changed. design/requirements.md, "Operating conditions":
  Ubuntu 22.04 is a host only in unit tests in a container, not with VMs. The draft says so and keeps the
  package note for 22.04.
- Added, not in the current text: the section "License" (the repository has a LICENSE file, MIT); the
  default size of a VM (8 cores, 16384 MB, 80 GB, from defaults.env); the last line of a complete
  `devvm setup` (design/spec.md "Settings", tests/unit/setup.sh); "Linux x86_64 hosts" (requirements.md,
  "Operating conditions").
- Moved, not dropped: the SSH paragraphs (host keys, agent forwarding) have a section of their own instead
  of standing under "Without a shared checkout"; what `reset` looks at before it reverts stands under
  "Usage" instead of "Development with Claude Code"; "Configuration" and "The guest's image" stand after
  the sections on use; `-n` stands under "Usage".
- Also added: that `install.sh` needs no root (requirements.md F12); links to design/requirements.md and
  design/spec.md under "Developing devvm"; one-line purposes of mechanisms, each from requirements.md or
  the inventory.
- "`--gpu` is not offered for VMs yet": the "yet" is dropped; GPUs for VMs are a proposal, not specified.
- "A later devvm is to run virtiofsd itself" is kept and marked "planned, not built" (requirements.md N10).
- Wording: "you" is kept only in the steps a reader follows (prerequisites, installation, first steps,
  "Try it"); elsewhere the text says "the user" for the person who runs devvm on the host.
-->

# devvm

devvm gives a git checkout a virtual machine of its own (libvirt/KVM): one command makes
it, one resets it, one removes it. It is used like a devcontainer but is a whole machine,
so Docker Compose orchestration, privileged containers, kernel and system settings and
system-wide installs work in it as on a server. Docker runs inside the VM; the user needs
no membership in the host's `docker` group, which is effectively root on the host.

```
cd ~/src/myproject
devvm create      # download and verify the base image, create and boot the VM, wait for
                  # cloud-init and the project's provisioning, snapshot "clean"
devvm ssh         # log in; the shell starts in the checkout, at /workspaces/myproject
devvm test        # reset to "clean", run the project's test command, exit with its status
devvm reset       # back to "clean"; lists unpushed work in the VM first and asks
```

As in a devcontainer, the checkout is shared into the VM read-write, at
`/workspaces/<folder name>`: files are edited in the host's editor and run in the VM, and
a commit made in the VM is a commit in the host repository, with no push or fetch in
between. The VM runs Debian 13 with Docker, or Ubuntu or Rocky. By default there is one
VM per branch or worktree, and a VM lives as long as it is wanted: an afternoon, or
months across many branches.

The VM user has `sudo` without a password and may use Docker, so a coding agent such as
Claude Code installs a system package in the middle of a task without waiting for a
person, and what it breaks is the VM, which `devvm reset` brings back. No host
credentials are passed to the VM, except a Claude Code token if the user opts in, and
devvm's connections switch SSH agent forwarding off whatever `~/.ssh/config` says. The
agent's commits appear in the worktree on the host; the user reviews them there and
pushes upstream from the host, so what reaches upstream has passed their review.

What the VM does not protect is said where it applies. A shared checkout is the host's
files: `rm -rf` in the VM acts on them, and code in the VM can change files that the host
runs later, such as git hooks (see [Shared folders](#shared-folders)). For work that must
not reach the host that way:

- a VM [without a shared checkout](#without-a-shared-checkout-push-and-fetch) shares
  nothing and gets commits by `devvm push`; `devvm fetch` brings its branches back, and
  the user decides on the host what goes upstream;
- an [agent machine](#agent-machines), made from a Git remote, holds nothing of the
  user's: no folder of the workstation, no forwarded SSH agent, no git identity, and no
  Claude token but the one named for it.

Further:

- [Long-lived VMs](#long-lived-vms): `devvm use` keeps a checkout's VM across branches,
  with its installed tools, containers, volumes and Claude Code login.
- [Test runs](#test-runs): `devvm test` starts from the same snapshot every time and
  exits with the test command's status, for scripts and CI.
- [Development with Claude Code](#development-with-claude-code): `devvm setup-dev`
  installs Claude Code and its tools in the VM.
- [Machines in containers](#machines-in-containers): the same commands with Podman or
  Docker, where KVM is not available or a VM is too heavy.
- [Project configuration](#project-configuration): settings, provisioning and commands
  of a project in its `.devvm/` folder, committed with it.

`devvm` acts on the git repository of the current directory, the *project*. It runs on
Linux x86_64 hosts and is released under the MIT licence (see [License](#license)).

## Prerequisites

- KVM, libvirt, `virt-install` and `qemu-img` on the host, and `virtiofsd` for shared
  folders. Hosts of Debian 13, Ubuntu 24.04 and 26.04 and Rocky 9 and 10 are supported.
  Ubuntu 22.04 as a host is run only in unit tests in a container, not with VMs.
  - Debian and Ubuntu: `sudo apt install qemu-system-x86 qemu-utils libvirt-daemon-system virtinst virtiofsd`
    (`qemu-img` is in `qemu-utils`, which `qemu-system-x86` only recommends; Ubuntu
    22.04 has no `virtiofsd` package, its QEMU brings the old one: leave it out there).
    On Ubuntu 24.04 (22.04 not tried), QEMU cannot take a live snapshot of a VM with a
    shared folder: `snapshot` refuses and names the commands to take it while the VM is
    off, and `create` leaves the VM without "clean" and says so.
  - Rocky: `sudo dnf install qemu-kvm qemu-img libvirt virt-install virtiofsd`, then
    `sudo systemctl start virtqemud.socket virtnetworkd.socket virtstoraged.socket`
    (the install enables them for the next boot only). With SELinux enforcing, keep
    the pool under `/var/lib/libvirt/images`; elsewhere `devvm setup` prints the
    `semanage` and `restorecon` lines that label it.
  - A host that also runs Docker, with libvirt's nftables backend (Rocky 10): Docker
    sets the forward policy to drop, and the VMs reach nothing beyond the host
    (cloud-init then fails at its packages). Allow the traffic of libvirt's bridge
    once per boot:
    `sudo iptables -I DOCKER-USER -i virbr0 -j ACCEPT` and
    `sudo iptables -I DOCKER-USER -o virbr0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT`
    (Docker's documentation, docs.docker.com/engine/network/firewall-iptables/,
    "Allow forwarding between host interfaces", read 2026-12-12).
- Membership in the `libvirt` group, so that `devvm` needs no `sudo`:
  `sudo usermod -aG libvirt $USER`, then log in again. Running `devvm` with `sudo` works
  as well; files and SSH then still belong to the invoking user.
- About 100 GB of free disk space per VM, in a folder that `devvm setup` asks for (the
  pool, see [Configuration](#configuration)).
- For machines in containers instead (optional, see
  [Machines in containers](#machines-in-containers)): rootless Podman
  (`apt install podman`, with entries for your user in `/etc/subuid` and `/etc/subgid`),
  or Docker (`apt install docker.io`, and membership in the group `docker`, which is as
  good as root on the host). On a host with only Podman or Docker, libvirt is not needed:
  `devvm ls` says that it did not ask libvirt, and only `create --backend libvirt`
  names what is missing. For `create --gpu`: the NVIDIA Container Toolkit.

What is missing is named by devvm itself. `devvm setup` and every command that uses
libvirt check the packages and the group and print what is missing in the order to fix
it: the install first (the group `libvirt` exists only after it), then the group, then
`devvm setup` when it has not run yet. `setup` stops before its questions while the
packages are missing, unless Podman or Docker is installed (it then offers the pool
`~/.local/state/devvm`). Where libvirt is installed but not running, they name the
command that starts it.

## Installation

devvm runs from a git clone; `install.sh` links the `devvm` command into
`~/.local/bin`, without root:

```
git clone https://github.com/modama-rdm/devvm ~/.local/share/devvm
~/.local/share/devvm/install.sh
devvm setup
```

`devvm setup` asks for the folder for images and disks and for the SSH key that may log
in, and writes them to `~/.config/devvm/site.env` (details under
[Configuration](#configuration)). A complete setup ends with the next command: "Next: in
a git checkout of your project, run: devvm create".

On Ubuntu and Debian, `~/.profile` puts `~/.local/bin` on the PATH of login shells
only, and only if the folder existed at login: log in again after the first install.
A command over ssh (`ssh HOST devvm …`) reads no `~/.profile`; call
`~/.local/bin/devvm` there.

`devvm update` pulls the latest version into the clone (`git pull --ff-only`), and
`devvm version` shows the installed one. `devvm --version` prints the commit devvm runs
from, that commit's date, and whether it is a release (the tip of `stable` of `origin`
or an ancestor of it) or a candidate, from the clone's own refs and without the network:
the release `werkstatt-update` took last, else `origin/stable` as the clone last fetched
it (`werkstatt-update --status` asks GitHub). For a fixed version, check out a tag in the
clone. `devvm` finds its own files (`defaults.env`, `cloud-init/`, `guest/`) next to
itself, also through the symlink; it acts on the repository of the current directory,
not on its own clone.

## First steps

In a git checkout of your project:

```
devvm create      # shows the VM's size and what it shares, asks, then makes the VM
devvm ssh         # log in; the shell starts in the checkout
devvm ls          # every machine on this host; * marks the one of this checkout
devvm destroy     # remove VM, disk and snapshots; asks first
```

Before it makes anything, `create` shows the size of the VM (cores, memory and disk,
each with where its value comes from) and each folder the VM shares with the host, and
asks whether to make it; anything but `y` makes nothing.

In the VM, `sudo` and `docker` work without a password. Files written in
`/workspaces/<folder name>` are the files of the checkout on the host, with the same
owner. When the VM is in a state not worth keeping, `devvm reset` returns it to the
snapshot "clean" that `create` took.

For a project's own packages, provisioning and test command, run `devvm init` and see
[Project configuration](#project-configuration); for a coding agent in the VM, see
[Development with Claude Code](#development-with-claude-code).

## Usage

```
devvm ls          # every machine on this host; * marks the one of this checkout
devvm create      # download and verify the base image, create and boot the VM, wait for
                  # cloud-init and the project's provisioning, snapshot "clean"
devvm ssh         # log in
devvm reset       # revert to "clean"; lists unpushed work in the VM first and asks, -y in scripts
devvm destroy     # remove VM, disk and snapshots; asks first, -y in scripts
```

**create.** `create` reports what it waits for and prints the next steps, for
interactive work and for test runs. `create --no-wait` returns once the VM is booting;
then `devvm wait` and `devvm snapshot` complete it. If the SSH key has a passphrase and
is not loaded in ssh-agent, `wait` asks for it once; `ssh-add` avoids the prompts of
later commands.

**Help and addressing.** `devvm` without arguments lists all commands, including those
of the project. `devvm --help` prints the commands, also outside a git repository, and
`devvm -n VM --help` works anywhere. Commands that take no arguments refuse them, and
commands on a VM that does not exist say so. To address a VM other than the one of this
checkout, its name is given with `-n`: `devvm -n myproject-test status`.

**Network.** The VM sits on libvirt's NAT network. Ports are reachable from the host at
the VM's address (`devvm ip`), or via SSH port forwarding
(`devvm ssh -L 8080:localhost:8080`).

**start, stop, save, status.** `start` boots a stopped VM and waits until SSH answers;
`stop` shuts it down and waits until it is off. `save` writes the VM's state (memory and
devices) to disk and stops it, which frees its RAM and CPUs and survives a host reboot;
`start` restores it, with running processes, and sets the guest clock. The saved state
takes up to the VM's RAM size in libvirt's directory on the host
(`/var/lib/libvirt/qemu/save`); `reset` discards it. `start` also continues a paused VM
(`virsh suspend`, or libvirt pausing it, for instance on a full disk). The words are
libvirt's: its `suspend` pauses in RAM. `status` shows state, IP, size, workspace and
snapshots (`-v` adds libvirt's details).

**Snapshots.** `devvm snapshot NAME` creates one (default name "clean"; an existing
name is refused), `snapshot -u NAME` brings an existing one up to the VM's current
state, `snapshot -l` lists them with their creation time, `snapshot -d NAME...` deletes
them. `devvm ls` shows the snapshot names per VM. Where QEMU cannot take a live snapshot
of a VM with a shared folder (Ubuntu 24.04, see "Prerequisites"), `snapshot` refuses,
with the commands to take it while the VM is off (`stop`, `snapshot NAME`, `start`);
`create` then leaves the VM without "clean" and says so.

**reset.** `reset` reverts the VM to "clean", or to the snapshot named
(`devvm reset dev`). It reverts the VM's disk, including volumes, but not shared
folders: they are the host's files. It also sets the VM's clock, which otherwise resumes
at the time of the snapshot. A snapshot taken while the VM was off holds no running
state: `reset` to it boots the VM and waits until SSH answers, as `start` does.

So that a reset does not silently discard work that exists only in the VM, `reset`
first looks into the running VM at every git repository directly in the VM user's home
folder (and their linked worktrees). It lists changed or untracked files and commits
that no remote-tracking ref contains (as the VM last saw its remotes; devvm does not
fetch there), and asks. A repository without a remote, such as the checkout that `push`
fills, is compared with the host repository: branches the host does not have are listed
as "not fetched to the host" (`devvm fetch` brings them), and outside a host repository
as "cannot be compared". A detached HEAD with commits on no branch ("detached HEAD: N
commits on no branch") and stashes ("N stashes") are listed as well. If the VM is shut
off, saved or paused, or git fails in a repository, `reset` says so and asks as well.
The VM has 30 seconds and 64 KiB to answer; if it does not, that is "cannot look" and
`reset` asks. Nothing found: no question. Without a terminal the question fails, so
scripts say `devvm reset -y`. Names from the VM are shown as printable ASCII, every
other character (an umlaut, say) as `?`, runs of spaces squeezed and each line cut at
200 characters.

Not looked at: files outside any repository, and the shared checkout, which is the
host's. So if no repository has unpushed work, such files are lost without a question;
when the list is not empty, the question says that everything else changed in the VM
since the snapshot is lost as well.

## Shared folders

By default (`DEVVM_SHARE_WORKSPACE=1`), `create` shares the checkout of the current
directory with the VM, read-write, at `DEVVM_WORKSPACE_ROOT/<folder name>`
(`/workspaces/...`), so that the host's editor and the VM's services work on the same
files. `devvm ssh` starts there, and so does `devvm ssh CMD`, unless the arguments begin
with an ssh option (`devvm ssh -L ...`). `devvm ssh CMD` is no login shell, so it has
`~/.local/bin` on the `PATH` only after `setup-dev` (in an ordinary VM; for an agent
machine see "Agent machines"). The VM user has the uid and gid of the host user, so
files keep their owner on both sides; files that containers create as root or other
users keep those owners on the host, as with Docker on the host. Commits made in the VM
are commits in the host repository, and `push`/`fetch` are not needed.

### Linked worktrees and submodules

git in the VM behaves as on the host also in a linked worktree (`git worktree add`).
There the `.git` file names a folder in the main repository's git directory by its
absolute path on the host, for example `gitdir: /home/me/src/project/.git/worktrees/wt`.
So that git in the VM finds it, `create` also shares the main repository's git directory
with the VM, under the same absolute path: `/home/me/src/project/.git` in the VM too.

The worktree's submodules name that directory by a relative path instead: for a
worktree `wt` next to `project` with a submodule `lib`, `lib/.git` says
`gitdir: ../../project/.git/worktrees/wt/modules/lib`, which in the VM starts from
`/workspaces/wt/lib`. So `create` also puts a symlink where that relative path leads in
the VM (`/workspaces/project/.git` for a worktree next to the main checkout), pointing
to the shared directory; it creates nothing where something exists already. git in the
VM is set up not to prune the other worktrees of the repository, whose folders it does
not see (`gc.worktreePruneExpire=never`); `git worktree prune` is to be avoided in the
VM.

### Further mounts and volumes

Further mounts are given in `DEVVM_MOUNTS`, in the syntax of devcontainer's `mounts`,
separated by whitespace or newlines:

```
DEVVM_MOUNTS='
source=${localEnv:HOME}/datasets,target=/data,readonly
source=build,target=build,type=volume
'
```

- `type=bind` (default): a host folder, shared with virtiofs; `readonly` is enforced
  by the host. A relative source is relative to the checkout.
- `type=volume`: a folder on the VM's disk, named by `source`, mounted at the target.
  Over subfolders of the workspace, volumes keep build output, caches and container
  data in the VM: faster, not mixed with the host's builds, and with full file system
  semantics.
- A volume over a subfolder of the workspace needs its mount point in the workspace:
  with a shared checkout, `create` leaves an empty folder of that name in the checkout
  on the host.
- A relative target is relative to the workspace in the VM. `${localWorkspaceFolder}`,
  `${localWorkspaceFolderBasename}`, `${containerWorkspaceFolder}` and
  `${localEnv:VAR}` are substituted; single quotes are needed in `config.env`.

Before it makes anything, right after the VM's size, `create` prints each shared folder
with its path in the VM and whether the VM may write to it ("writable" or "read-only"),
or that the VM shares no folder with the host.

Mounts are set up when the VM is created; to change them, the VM is re-created. `create`
refuses a mount whose source folder does not exist and says where `DEVVM_MOUNTS` is set.
A shared folder removed on the host later (a mount source, or the checkout itself) stays
mounted in a running VM, but empty and not writable; `status` flags it, and `start`,
`reset` and `test` refuse until the folder is back or the VM is re-created without it.
libvirt could not start the VM's virtiofsd without the folder, and a failed `reset`
could leave the VM off with an orphaned virtiofsd that blocks every later start.

The share does not support POSIX ACLs (`setfacl`) or `chattr`: libvirt starts virtiofsd
without `--posix-acl`, and AppArmor does not allow another binary. What needs them
belongs on a volume. The guest memory is shared with virtiofsd, which libvirt sets up
(`memoryBacking` memfd); live snapshots and `reset` work as without shares, given a
recent virtiofsd and QEMU: with older ones (Ubuntu 24.04's) QEMU refuses a live snapshot
of a VM with a share ("vhost-user backend lacks VHOST_USER_PROTOCOL_F_LOG_SHMFD"), and
devvm refuses it, with the commands to take it while the VM is off (see "Usage").
Debian 13, Ubuntu 26.04 and Rocky 9 take them live.

### What a shared folder lets through

With shared folders, the VM protects the host system, not the shared files: a
`git clean -fdx` or `rm -rf` in the VM acts on the host checkout. A commit before an
agent starts, or a worktree of its own for the agent, keeps the loss within what git
restores.

The shared checkout is writable, so the VM can also change files that the host runs
later, as the user who runs them:

- `.devvm/config.env` and `.devvm/commands.sh`, which `devvm` loads on the host at every
  call;
- git hooks and git settings that name a command (`core.hooksPath`, `core.fsmonitor`,
  `core.sshCommand`), in the shared git directory, which run at the next git command on
  the host;
- whatever the project runs from its own tree on the host: a Makefile, a virtual
  environment, an editable install, a test configuration.

Code that runs in the VM, an agent that was misled or a bad dependency, can thus reach
the host through the checkout. For such work there is the VM without a shared checkout
(`DEVVM_SHARE_WORKSPACE=0`, see "Without a shared checkout: push and fetch"); otherwise,
what changed in these files is to be read before anything runs on the host.

**Known limitation: root in a VM can leave a program in a writable shared folder that
runs as root on the host.** libvirt runs virtiofsd, which serves the shared folders, as
root, and cannot yet map the VM's ids to the host user's. So root in the VM (any process
with `sudo`) can create a file owned by root there, a setuid one too: whoever runs it on
the host, or a git hook that runs it, gets root. `create`, `start` and `reset` warn when
a VM has a writable shared folder, the shared checkout included. Two ways avoid it:
a VM without the shared checkout (`DEVVM_SHARE_WORKSPACE=0`) whose other folders are
shared `readonly` (root in the VM cannot write them, not even after remounting them),
or `--backend podman` as an ordinary user (rootless), which maps root of the machine to
one of the user's subordinate ids. Under `qemu:///session`, virtiofsd runs as the user,
and devvm does not warn. A later devvm is to run virtiofsd itself, as the user, which
closes this; that is planned, not built.

## VM names: one per branch or worktree by default

A VM lives until it is destroyed: for an afternoon, or for months across many branches.
What devvm makes easy is creating, resetting and removing them, so that a separate VM
for an experiment or a parallel branch costs little. Only the default name follows the
branch; how long a VM lives is up to its user.

The VM name defaults to `<DEVVM_VM_PREFIX><branch>` of the current checkout (characters
other than letters and digits become `-`, so `feature/x` gives `myproject-feature-x`; on
a detached HEAD `-n` is needed). `DEVVM_VM_PREFIX` defaults to the repository name and a
`-`. Everything is keyed on that name: the disk and snapshots, the SSH host key file,
the `<name>/*` refs that `fetch` creates on the host. So two pieces of work in parallel
each get a worktree, and `devvm` is run from there; each VM shares its worktree:

```
git worktree add -b feature-a ../myproject-feature-a origin/master
cd ../myproject-feature-a
devvm create                                   # VM myproject-feature-a
```

The VMs have different addresses on the NAT network, so the published ports of their
services do not collide. `devvm -n VM ...` addresses any other VM; `devvm use VM` sets
the VM of a checkout (next section), and `DEVVM_VM_NAME=VM` in the environment that of
a shell or script. `devvm destroy` removes a VM that is no longer needed; the base image
is shared and stays.

### Long-lived VMs

A VM with a shared checkout is tied to the checkout's folder, not to a branch: after a
`git switch` in that folder, the VM sees the files of the new branch, and its
installed tools, containers, volumes and Claude Code login stay. What changes is the
default name: on the new branch, `devvm` looks for a VM named after it, says that there
is none, and offers to create one or to keep the existing one with `devvm use`:

```
git switch -c feature-b             # in the checkout whose VM is myproject-feature-a
devvm use myproject-feature-a       # this checkout keeps that VM, on any branch
devvm status                        # VM: myproject-feature-a (set with devvm use)
```

A VM meant to live long from the start gets a name that is not a branch:
`devvm use myproject-dev`, then `devvm create`. `devvm use` without a name shows the
checkout's VM, `devvm use --clear` returns to the one named after the branch. The name
is kept in the checkout's git directory (`.git/devvm-vm`, in a linked worktree
`.git/worktrees/<name>/devvm-vm`): per worktree, never committed, and removed with the
worktree. `-n` and `DEVVM_VM_NAME` in the environment take precedence over it. Not in
`.devvm/config.env`: that file belongs to the project, and every checkout would share
the VM.

For a VM that lives long:

- `devvm snapshot -u clean` (or another name) records a state worth returning to, for
  instance after installing tools; `reset` returns to it.
- `devvm save` frees its RAM and CPUs between sessions, with its running processes
  kept for the next `start`; `stop` shuts it down.
- What `create` sets up stays as it was then: packages, `provision.sh`, mounts and
  size. Later changes to those in `.devvm/` reach the VM by hand or through a new VM;
  the project's commands and `DEVVM_TEST_COMMAND` apply on every call.

## Development with Claude Code

```
git worktree add -b my-feature ../myproject-my-feature
cd ../myproject-my-feature
devvm create
devvm setup-dev                   # git name/email from the host, installs Claude Code
devvm snapshot dev                # optional: a baseline with Claude Code
devvm ssh                         # starts in the workspace; then: claude
```

The first start of `claude` in the VM asks for a login; that login is stored in the VM
only. Claude's commits appear in the worktree on the host right away; they are reviewed
there and pushed upstream from the host, which holds the credentials for it.

The VM user may use Docker and `sudo` without a password, so Claude can build and run
things freely inside the VM. `devvm reset dev` (or `devvm reset` for the clean snapshot,
without Claude Code) returns the VM to a known state if something goes wrong; the shared
worktree keeps its state, which git can restore. Before it reverts, `reset` lists work
in the VM that is not pushed and asks (see "Usage").

### What setup-dev installs

`setup-dev` installs `xvfb`, `xterm`, `xdotool` and `imagemagick` (on Rocky from EPEL
and CRB, which it enables; Rocky 10 has no Xvfb and no xdotool, and `setup-dev` says
so), which let an agent drive a terminal and judge it by screenshots (the `hallway-test`
skill of the kaizen plugin), and Claude Code with the official installer
(`https://claude.ai/install.sh`) into `~/.local/bin`, then the `kaizen` plugin (skills
for requirements, walk-throughs, hallway tests and debriefs) from the `uellue/skills`
marketplace, at user scope. It also installs the two companions kaizen recommends:
[Matt Pocock's skills](https://github.com/mattpocock/skills) (`mattpocock-skills`, at
user scope; its `code-review` skill shares the name of Claude Code's built-in
`/code-review`, and is called as `/mattpocock-skills:code-review`) and
[OpenSpec](https://github.com/Fission-AI/OpenSpec) (`openspec`, from npm), with
Node.js 22 LTS from nodejs.org (checksum verified) in `~/.local`, since the
distributions' is too old. OpenSpec's telemetry is turned off with
`OPENSPEC_TELEMETRY=0` in `~/.bashrc`. `setup-dev` does not run `openspec init` in the
project.

`setup-dev` also puts `~/.local/bin` and `~/bin` on the `PATH` in `~/.bashrc`, so that
shells started after it find these tools, including `devvm ssh CMD` and shells from a
login made before `setup-dev` created `~/.local/bin` (Debian adds it only at login, if
it exists then). A shell that is already open keeps its `PATH`; a new one has it. On an
agent machine, `setup-dev` runs the site's enrolment instead, which decides the `PATH`
there.

By default `setup-dev` installs all of this. To install only some of it, the parts are
named with `--parts`, or in `DEVVM_SETUP_DEV_PARTS` (in `site.env`, a project's
`.devvm/config.env` or the environment; `--parts` is read after it). The parts:

| Part | What it installs |
|---|---|
| `git` | `user.name` and `user.email` from the host's git config |
| `screenshots` | `xvfb`, `xterm`, `xdotool`, `imagemagick` |
| `claude` | Claude Code, and the token of `DEVVM_CLAUDE_TOKEN_FILE` (below) |
| `kaizen` | the `kaizen` plugin; needs `claude` |
| `mattpocock` | Matt Pocock's skills; needs `claude` |
| `openspec` | Node.js and OpenSpec |

A list is comma-separated and read from left to right: `-NAME` leaves a part out, `+NAME`
adds one, and a name without a sign means only the parts named; `default` and `all` name
the whole set.

```
devvm setup-dev --parts git              # only the git identity
devvm setup-dev --parts -screenshots     # everything but the screenshot tools
devvm setup-dev --parts -claude          # without Claude Code, kaizen and Matt Pocock's skills
echo 'DEVVM_SETUP_DEV_PARTS="$DEVVM_SETUP_DEV_PARTS,-openspec"' >> .devvm/config.env
```

Before it installs anything, `setup-dev` prints what it installs, what it leaves out and
where the choice came from, e.g. `setup-dev installs: git, screenshots, openspec (not:
claude, kaizen, mattpocock; from --parts -claude)`. Leaving out `claude` leaves out the
two plugins too, and naming a plugin installs `claude` with it; `setup-dev` says either.
A list that names a plugin and leaves out `claude` (`--parts kaizen,-claude`) stops before
anything is installed. An unknown name stops too, and the message lists the parts. On an
agent machine, `--parts` is refused and `DEVVM_SETUP_DEV_PARTS` is not used: there
`setup-dev` runs the site's enrolment.

### A Claude token instead of a login per VM

`setup-dev` can pass a token, so that a new VM needs no login. The token is created on
the host with `claude setup-token` (it needs a Claude subscription and is valid for a
long time), saved in a file only its owner can read, and named in
`~/.config/devvm/site.env`:

```
claude setup-token                        # prints the token
(umask 077; cat > ~/.config/devvm/claude-token)   # paste it, then Ctrl-D
echo "DEVVM_CLAUDE_TOKEN_FILE=$HOME/.config/devvm/claude-token" >> ~/.config/devvm/site.env
```

`setup-dev` sends the token over SSH's stdin, stores it in the VM as
`~/.config/devvm/claude-oauth-token` and exports it as `CLAUDE_CODE_OAUTH_TOKEN` from
`~/.bashrc`. Everything that runs as the VM user, including Claude itself and what it
starts, can read the token and use the Claude account with it, also while the VM holds
it in snapshots; it cannot use the host's SSH keys or upstream repositories. A token
made for devvm alone can be revoked separately. The host's own Claude login is not
copied: host and VM would then share one session.

## Test runs

`devvm test` runs the project's tests in its VM, from the clean snapshot, so that every
run starts from the same state. The command is configured once, in `.devvm/config.env`:

```
DEVVM_TEST_COMMAND="uv run pytest"
```

```
devvm test                        # reset to "clean" (asks first if the VM holds unpushed
                                  # work, see "reset"), run the tests in the checkout
devvm test -y ...                 # without the question; -y after -- goes to the tests
devvm test -k slow tests/unit     # arguments are passed on, quoted as given
devvm test --no-reset ...         # without the reset, for quick iterations
devvm test --snapshot dev ...     # from another snapshot
devvm test --no-reset -- --x      # after --, devvm's own options go to the tests
```

`devvm test` exits with the command's status, for use in scripts and CI.
`DEVVM_TEST_COMMAND` is a shell command; it runs in the checkout in the VM, in a login
shell, so the `PATH` is that of an interactive `devvm ssh` (e.g. with `~/.local/bin`
from provisioning), unlike `devvm ssh CMD` before `setup-dev`.

With a shared checkout, the tests see the working tree of the host, uncommitted changes
included. In a VM created with `DEVVM_SHARE_WORKSPACE=0`, `devvm test` first pushes the
branch checked out on the host (as `devvm push`) and runs the tests in
`~/<DEVVM_VM_REPO>`. It always pushes there, also with `--no-reset`, so that the tests
run the code as it is on the host; a rejected push stops the run.

A project that defines its own `project_cmd_test` in `.devvm/commands.sh` keeps it:
`devvm test` then calls that function with all arguments instead.

## Without a shared checkout: push and fetch

A VM created with `DEVVM_SHARE_WORKSPACE=0` shares no folders with the host (unless
`DEVVM_MOUNTS` lists some), for instance a test VM on a fixed commit, or a VM for code
that must not write to the host's checkout. The host repository pushes to and fetches
from the checkout `~/<DEVVM_VM_REPO>` in the VM over SSH (`DEVVM_VM_REPO` defaults to
the repository name):

```
devvm push                        # the branch checked out here -> same branch in the VM
devvm push origin/master          # after git fetch: upstream master -> branch master
devvm push --force                # after an amend or rebase here: overwrite the VM's branch
devvm fetch                       # VM branches -> <vm-name>/* on the host
git push origin myproject-feature-a/my-feature:my-feature   # on the host, then open the MR
```

Commits travel through the host repository, and the VM holds no upstream credentials:
what goes upstream is pushed from the host, by its user.

The first push creates the checkout on that branch and initialises the submodules from
their URLs. Later pushes of other branches only create them; they are checked out in the
VM as usual. Pushing to the branch that is checked out in the VM updates its working
tree if that is clean, and is refused otherwise; a push that is not a fast-forward is
refused as well, and devvm then names `devvm fetch`: fetch the VM's commits, merge or
rebase, push again. `push --force` overwrites the VM's branch instead, as
`git push --force` does; commits that were only there stay in the reflog of the VM's
checkout (`git reflog BRANCH` in the VM). `fetch` before the first push says that the VM
has no checkout yet.

## SSH: verified host keys, no agent forwarding

SSH to the VM is verified, not trust-on-first-use: `create` generates an ed25519 host
key in `DEVVM_POOL_DIR` and hands it to cloud-init, and all connections check against it
(`StrictHostKeyChecking=yes`). The key is kept when a VM is destroyed, so a VM
re-created under the same name has the same identity; deleting
`DEVVM_POOL_DIR/<vm>.hostkey*` rotates it.

devvm does not use SSH agent forwarding (`ssh -A`), with or without a shared checkout.
While a forwarded session is open, every process of the VM user can use the agent
socket, including a Claude Code session in another terminal, and with it push anywhere
the user's key may push. Pushing upstream from the host keeps the decision about what
reaches upstream with the user.

devvm enforces this for its own connections. Every connection it makes (`ssh`, `wait`,
`push`, `fetch` and the rest) sets `ForwardAgent=no`, `ForwardX11=no` and
`PermitLocalCommand=no` first, so a `ForwardAgent yes` in `~/.ssh/config` does not reach
a VM. Every connection also sets `ControlMaster=no` and `ControlPath=none`: connection
sharing in the user's configuration is not used for the VMs, so a
`devvm ssh ... tail -f` in another terminal cannot hold up `create`. A `ForwardAgent`
with a socket path or a variable name there (`ForwardAgent $SSH_AUTH_SOCK`) would win
over devvm's option, so devvm asks `ssh -G` before each connection and refuses it,
naming the line; the line is to be changed to `no` or limited to other hosts.

`devvm ssh -X`, `-Y` and `-A` are refused. To allow `-A` on a workstation, the line
`DEVVM_SSH_FORWARD_AGENT=1` goes into `~/.config/devvm/site.env` (a project's
`config.env` or the environment do not count). `devvm ssh -A` then forwards, with a
warning; a plain `devvm ssh` still does not, and an agent machine (below) never gets
one.

What this does not cover:

- Port forwardings (`-L`, `-R`, and such lines in `~/.ssh/config`) are left as they
  are: a `RemoteForward` there still gives a VM a way to a port of the workstation, and
  forwarding a Unix socket (`devvm ssh -R /tmp/a.sock:$SSH_AUTH_SOCK`) does what `-A`
  does and is not refused, so the refusal of `-A` is no more than that.
- devvm guards its own connections only: the user's own `ssh` to the VM's address takes
  whatever their configuration says, and that is accepted (the owner, 2026-12-03).
- `-K` (GSSAPI delegation) is not covered either.
- The line in `site.env` is read from the file of the user's account; a `HOME` set to a
  folder with another `site.env`, or an exported shell function in the user's own
  environment that changes what `ssh` does, is the user's own doing and is accepted.
- A plain assignment of the line in a project's `commands.sh` stops devvm, but
  `commands.sh` is code that devvm runs and can do anything else, such as define its own
  `ssh`.

Try it: `devvm ssh -A true` is refused, and with `ForwardAgent yes` for all hosts in
your `~/.ssh/config` and an agent running, `devvm ssh 'echo ${SSH_AUTH_SOCK:-none}'`
prints `none`.

## Copying files

`devvm cp` copies one file or folder out of a VM or into it, as `docker cp` does, over
the same verified SSH connection as every other command. It is the way for files to and
from a VM that shares no folder:

```
devvm cp :report.md ./report.md        # out of this checkout's VM, from ~/report.md there
devvm cp ./paper.pdf :docs             # into the VM: ~/docs/paper.pdf, if docs is a folder
devvm cp :results/. ./results          # the folder's contents, merged into ./results
devvm cp myproject-main:/tmp/log .     # another VM, by name (the same as -n NAME)
```

The rules are docker's: a file to a path that does not exist is written under that
name, onto a file replaces it, into a folder lands in it under its own name; a folder
to a path that does not exist is created there, into a folder lands in it under its own
name, and `FOLDER/.` copies its contents. A destination ending in `/` must be a folder,
unless a folder is copied. Parent folders are not created. Folders go with everything in
them, modes are kept (except setuid and setgid bits, and under the umask of the side
that receives the copy; out of a VM, a folder that exists already keeps its own mode),
and a link is copied as a link. A local path that contains a colon is written with `./`
or as an absolute path.

`cp` takes no options: there is no `-r` or `-a`, because folders are always copied with
everything in them, as they are; a local path that starts with `-` is written `./-x`.
Copying from one VM to another is not offered: the way is out to the workstation, then
in. On the VM's side no shell expands the path: `~` and wildcards are taken as they are,
so `~/docs` is typed `:docs`, and a folder, or `FOLDER/.`, is copied instead of `*.md`.

What differs from `docker cp`:

| docker cp | devvm cp |
|---|---|
| `CONTAINER:PATH` | `VM:PATH`, or `:PATH` for the VM devvm acts on (this checkout's, or `-n`'s) |
| a path in the container is relative to `/` | a relative path in the VM is relative to the VM user's home folder (not to the workspace, where `devvm ssh` starts) |
| the container may be stopped | the VM must be running; one that is off, saved or paused is refused |
| copies out of the container belong to the user, into it to root | out of the VM to the user, into it to the VM user |
| `-a`, `-L`, `-q`, `-` (a tar stream) | not offered; for a stream: `devvm ssh 'tar -C DIR -cf - .' > x.tar` |
| a link in the destination: follows it if it is the destination itself, refuses to put a folder in its place, replaces it by a file | into a VM, as docker: the VM's links are followed or replaced; out of a VM: stops at each of them, see below |

A relative path in the VM starts at the VM user's home folder, not at the workspace:
after `devvm ssh 'cd out && ls'`, the same folder is `:out`, and a file in the workspace
is `:/workspaces/<folder name>/file`.

### Links

Into a VM, a link already at the destination is the VM's own and is treated as docker
treats it: a destination that is a link to a folder is followed (`devvm cp ./a.txt :d`
writes into the folder `d` leads to), a file takes the place of a link of the same name
(the link is replaced, not written through), and a folder that would take the place of a
link stops `cp` with cp's message. A file in the destination that is read-only or a hard
link is replaced as well, not written into.

Links whose target lies outside are treated as docker treats them, in both directions: a
relative link that leads out of the folder the copy goes into (`../../elsewhere`, also
as the copied entry itself) stops `cp`, which names it and writes nothing; an absolute
link (`/etc/passwd`), and a relative one that leads out of the copied folder but stays in
the folder it goes into, is copied as a link, never followed, and `cp` names it in its
output. Such a link can replace a file of the user's of the same name.

### Out of a VM: checked before anything is written

Out of a VM, what arrives is written by the VM, so `cp` is careful with it. It unpacks
the copy into a new empty folder (`.devvm-cp.XXXXXX`, next to what it writes, removed
afterwards) as the user, never as root, and checks it before anything is written to the
destination. It stops, names the entry and writes nothing

- if the VM sent something other than what was asked for,
- if something in it is not a file, a folder or a link (a FIFO, a device),
- if something in it cannot be read (its mode lacks `r`, or `x` for a folder),
- if a file meets a folder of the same name in the destination or the other way round,
- or if a place it would write to is a link that already lies in the destination: an
  earlier copy out of the VM can have left a link such as `./x/d -> ../elsewhere`, and
  the next `devvm cp :out/. ./x` would otherwise write through it.

A link from the VM replaces a link of the same name and is not followed. A destination
that is itself a link stops `cp` too, however it is typed (`x/d`, `x/d/`, `x/d/.`); the
folder it leads to is typed instead if that one is meant. The parts of the destination
before its last are the user's and are followed, links included: with `x/d` a link,
`devvm cp :out/. x/d/sub` writes where `x/d` leads, also when an earlier copy out of the
VM left that link. So a folder that an earlier copy filled is worth a look before a path
through it is typed. Names from the VM are printed with printable ASCII only.

Try it: `devvm ssh 'mkdir ~/out && ln -s ../elsewhere ~/out/d'`, then
`devvm cp :out ./x` copies the link. Then
`devvm ssh 'rm ~/out/d && mkdir ~/out/d && touch ~/out/d/f'`, and `devvm cp :out/. ./x`
stops and names `./x/d`.

What `cp` does not check: what the copied files are. A copy out of a VM is data the VM
wrote; where it is put and what opens or runs it there (a script, a git hook in `.git/`,
a `.devvm/` folder) matters. A copy out of a VM does not belong into a folder that VM
shares (`DEVVM_MOUNTS`, the shared checkout): the VM can change it between the check and
the copy. `cp` sets no limit on size or time: only the free space of the disk bounds a
copy, and a VM can send as much as that disk takes, twice for a while (the new folder
and the destination). A file from a VM can also claim any size: a stream of 10 KB can
leave a sparse file of 1 TB apparent size, which takes little space until something
reads or copies it in full.

## A VM from a remote

`create --from` makes a VM from a Git remote, without a checkout on this workstation.
The VM gets its name with `-n`, and clones its work repository itself:

```
devvm -n sandbox-1 create --from https://github.com/me/project
devvm -n sandbox-2 create --from https://github.com/me/project --commit v1.2 \
    --work https://github.com/someone/project-fork --branch topic
```

- `--from REMOTE` names where the VM's definition comes from: the `.devvm/` folder of
  the remote's default branch, or of `--commit REV` (a commit id, branch or tag).
- `--work REMOTE` and `--branch BRANCH` name what the VM clones, after its provisioning
  and before the snapshot `clean`; without `--work`, the remote of `--from`, and without
  `--branch`, its default branch. The checkout is in the VM user's home folder, named
  after the last part of the work remote without `.git`: for the second example above
  `/home/dev/project-fork` (`dev` is the default `DEVVM_VM_USER`). `status` names it.
  `--branch` chooses the work branch only; the definition comes from `--commit`.
  devvm gives them to no git command on this workstation. The clone runs without
  credentials; a private work remote fails there, and `create` then says
  that the VM is ready without a checkout and prints the clone command to run in the VM
  once it has credentials.
- A remote is `https://HOST/PATH`, `ssh://[USER@]HOST/PATH`, `USER@HOST:PATH` or an
  absolute path, in letters, digits and `. _ ~ + / -`; devvm refuses other forms. A
  path works for `--from` only: the VM cannot reach a folder of this workstation, so
  `--from PATH` needs `--work` with an address the VM can reach, or `create` stops
  before it makes anything.

**The question.** A definition is shell code: `config.env` and `commands.sh` run on
this workstation, `provision.sh` in the VM. So that it is read before it runs, the first
time `create --from` shows the remote, its owner, the commit and the files of its
`.devvm/` with their sizes, with the command that prints them, and asks:

```
Trust this definition and run it on this workstation? [y/N]
```

Anything but `y` makes nothing. The answer is remembered in
`~/.config/devvm/trusted-definitions` for that remote and that content of `.devvm/`:
a later commit with the same `.devvm/` asks nothing, a changed one shows the
difference to the one that was trusted and asks again, and the same content from another
remote asks too. Without a terminal, `create --from` stops before it makes anything
and names the two ways on: the same command in a terminal, or
`--trust-unread-definition`, which trusts whatever the definition holds without
showing it and remembers it as "unread". `-y` never answers the question. A commit
without a `.devvm/` has nothing to trust: `create --from` asks nothing, needs no
terminal, prints "The commit has no .devvm/: the VM gets devvm's defaults and this site's
settings." and goes on.

The question names the remote's owner as far as its address shows. When the owner is
the agent account that `DEVVM_AGENT_ACCOUNT=<login>` in `site.env` names, it also says
that agents write that repository's branches, and that the session's rules and what
counts as "from upstream" then come from it. No remote is refused for its owner.

**What the VM keeps.** The trusted `.devvm/` is stored for the VM in
`DEVVM_POOL_DIR/<vm>.definition/`, with a file `source` that names the remote, commit,
work remote and branch (a commit without `.devvm/` gives an empty definition: the
defaults and the site's settings). Every later command that addresses the VM by `-n`,
`DEVVM_VM_NAME` in the environment or `devvm use` reads its settings and commands from
there, never from the current folder; a checkout whose settings or branch name such a
VM is told to address it with `-n`. `status` shows the remote and the commit, and
`destroy` removes the stored definition. A VM keeps the definition it was made with:
a changed `.devvm/` takes a new VM.

Such a VM shares nothing: `push` and `fetch` refuse, since it clones and pushes by
itself, and `test` runs only with `--no-reset` (after a reset, no push from here
would bring its checkout up to date). A mount source relative to a checkout is an
error.

What the question does not protect against: a definition trusted without reading it
(`--trust-unread-definition`, or a quick `y`), and whoever can write the answers file or
the pool. The `.devvm/` of a checkout runs unasked, as before.

## Agent machines

An agent machine is a VM in which a coding agent works with `sudo`, and which holds
nothing of its user's: no folder of the workstation, no forwarded SSH agent, no git
identity and no Claude token but the one named for it, so that an agent that is misled
has nothing of the user's to act with. The machine clones its work repository itself.
It is made from a remote, never from a checkout:

```
devvm -n agent-1 create --agent --from https://github.com/me/project
```

`create --agent` without `--from` stops before it makes anything; so does `create` with
both `--agent` and `--no-agent`. `DEVVM_AGENT_DEFAULT=1` in `site.env` (`devvm setup`
asks for it) makes `--agent` the default of `create --from`, and `create` without
`--from` then stops and names `--no-agent`, which makes an ordinary VM. Only `site.env`
counts for this line, not a project's `config.env` or the environment.

For an agent machine:

- `create` shares no folder, whatever `DEVVM_SHARE_WORKSPACE` says, and stops on a
  `type=bind` entry of `DEVVM_MOUNTS`, naming it (volumes are fine); it prints that the
  VM shares no folder with the host because it is an agent machine.
- `create` copies no git identity into the VM.
- `devvm ssh -A` is refused, also where `DEVVM_SSH_FORWARD_AGENT=1` allows it for other
  VMs.
- No command reads the current folder's `.devvm/`: only the definition stored for the
  VM (see "A VM from a remote"). A checkout whose settings or branch name an agent machine
  is told to address it with `-n`.
- `destroy` also removes the VM's host key, so that a machine made again under the same
  name gets a new one; `create` never takes a host key left by an earlier VM of that
  name. The file `DEVVM_POOL_DIR/<vm>.create.lock` stays in the pool after `destroy`; it
  is harmless: a running `create` of that name holds it, which is why `destroy` does not
  remove it. Likewise `DEVVM_POOL_DIR/virt-install.lock`: creates run at once, but
  their `virt-install` steps one after the other, since two at once fail in libvirt's
  pool `boot-scratch`.

### The mark

What an agent machine is, is decided once: `create` writes a mark into the VM's libvirt
metadata on this workstation, where nothing in the VM reaches it, before the snapshot
`clean`, so `reset` keeps it. Every later command reads the mark first, before any
project file, and goes by it whatever `site.env`, the current folder or the environment
say then; no option changes it. If the mark cannot be written, `create` removes the VM,
its disk and its host key, and says that no VM was left behind; this also happens when
`create` is interrupted before the mark is written. A VM made as an agent machine that
still runs without the mark (`create` was killed, or could not remove it) is not used as
an ordinary VM: `status` says so, `destroy` removes it, and every other command stops. If
libvirt cannot say whether a VM is marked, the command stops instead of treating it as an
ordinary VM; if libvirt does not answer at all when the command starts, its VMs are not
seen for the whole command, which then stops with "No VM".

What holds against a project's files: a plain assignment in the stored definition or a
checkout's `.devvm/` (`config.env`, `commands.sh`) cannot change the mark, its
namespace (`META_URI`), or a line that counts from `site.env` alone
(`DEVVM_SSH_FORWARD_AGENT`, `DEVVM_AGENT_*`, `DEVVM_ENROL_*`, the shared token's line);
devvm stops with bash's "readonly variable" error instead, or, for the mark in
`config.env`, does not use the value. `DEVVM_LIBVIRT_URI` in `config.env` does choose
the libvirt: devvm reads the mark in that libvirt, refuses a VM that is marked there
but not in the libvirt of `site.env` (or the reverse), and acts on that libvirt alone;
`commands.sh` cannot change it. What does not hold: such a file is shell code that runs
in devvm on this workstation and can do anything there, for example define its own
`virsh`; the guard for the stored definition is the question of `create --from` about
its content.

### An agent machine in a container

An agent machine can be a container (`create --agent --backend podman --from ...`, or
`docker`; see [Machines in containers](#machines-in-containers)). Its mark is the label
`devvm.agent=1`, set when the container is made; a container's labels cannot be changed
afterwards. It shares no folder, as a VM does not. What a container does not give: it
shares the host's kernel, so a flaw in the kernel reachable from inside is a way out to
the host, which a VM's own kernel would stop. With Docker, the daemon that makes and runs
the container is root on the host: whoever can talk to it (the group `docker`) can
become root. A VM is the choice for an agent whose mistakes must not reach the host; a
container where KVM is not available or a VM is too heavy.

### setup-dev on an agent machine

On an agent machine, `setup-dev` runs the site's enrolment in it instead of devvm's own
installs: devvm copies no git identity, installs nothing itself and prints no hint about
Claude; the enrolment's own last lines say what comes next. A site names its enrolment
in `~/.config/devvm/site.env` or on the command line of `setup-dev`, and only there (the
environment and a project's `config.env` do not count, and `setup-dev` says that it
ignored such a line):

```
DEVVM_ENROL_REMOTE=https://github.com/me/site-enrolment   # a Git remote
DEVVM_ENROL_COMMIT=<40 hexadecimal digits>                 # the full commit id, no branch or tag
DEVVM_ENROL_SCRIPT=bin/enrol                               # an executable file in that commit
DEVVM_ENROL_PARAMS=/home/me/.config/devvm/enrol-params     # optional: a file of name=value lines, no secret
```

or

```
devvm -n agent-1 setup-dev --enrol-remote https://github.com/me/site-enrolment \
    --enrol-commit <40 hexadecimal digits> --enrol-script bin/enrol \
    --enrol-params /home/me/.config/devvm/enrol-params
```

Each option wins over its line; `--enrol-params ''` names no parameter file. `setup-dev`
keeps the four values it used with the machine's stored definition, and a later
`setup-dev` of that machine takes, per value, the option, else the kept value, else the
line of `site.env`; so `devvm -n agent-1 setup-dev` after a reset runs the same
enrolment again. `devvm -n agent-1 status` shows them on the line `Enrolment:`.

`setup-dev` fetches exactly that commit on this workstation (into the pool's
`definitions.git`), runs nothing of it here, and unpacks its tree in the VM at
`/var/lib/devvm/enrolment/<commit>/`, owned by root and not writable by the VM's user;
the parameter file goes unread to `/var/lib/devvm/enrolment/params`. Then it runs, as
the VM's user, in that folder:

```
./bin/enrol --vm NAME --commit ID --checkout ~/REPOSITORY --upstream REMOTE [--params FILE] [--claude-token-stdin]
```

`--checkout` is where `create --from` clones the work repository in the VM (also when
that clone failed), `--upstream` the remote given with `--from`. A machine with further
repositories (`add-work`, below) gets one more `--checkout ~/NAME --upstream REMOTE` pair
per repository, after the first, in the order they were added. The enrolment's output
is shown as printable ASCII, and its exit status is `setup-dev`'s. `setup-dev` may run
again, at the same or another commit; the tree is then replaced. It stops before it
fetches or sends anything when one of the first three values is missing, when the commit
is not a full id, or when the script is not an executable file of that commit.

The passphrase of a key that is not loaded in ssh-agent is asked for once, at the start
of `setup-dev`; the run's later connections reuse that connection (ssh's ControlMaster),
which `setup-dev` closes when it ends. While it runs, other processes of the same user
could use that connection too. Without a terminal (in a script), the key is loaded with
`ssh-add` first.

### The Claude token of an agent machine

The Claude token is per machine and named on the command. It is made on this
workstation, logged in to the Claude account the machine is to use, with
`claude setup-token` (it needs a Claude subscription and is valid for a long time), and
kept in a file only its owner can read:

```
devvm -n agent-1 setup-dev --claude-token-file ~/tokens/agent-1     # mode 600
```

Without it, `setup-dev` completes the rest and says how to hand a token over; with
Werkstatt's enrolment, `werkstatt-claude` in the machine then starts no session and names
`devvm -n agent-1 setup-dev --claude-token-file FILE`.

The token goes to the enrolment on standard input, never as an argument
(`--claude-token-stdin` tells it so); without the option the enrolment is run without
it, and standard input is empty. A token file that others can read is refused
(`chmod 600`). The file stays on this workstation, and `setup-dev` says so: removing it
is the user's. `DEVVM_CLAUDE_TOKEN_FILE`, the token shared by every VM, is not used in
an agent machine; a file is named with `--claude-token-file`, which may be that same
file. `--claude-token-file` is for agent machines only.

### Several repositories in one agent machine

The repository named with `--from` defines the machine (its `.devvm/` is the one stored
and asked about). Further work repositories are cloned into the running machine with
`add-work`:

```
devvm -n agent-1 add-work https://github.com/me/lib [--branch BRANCH]
devvm -n agent-1 setup-dev
```

`add-work` takes the same forms of remote as `--from` and clones in the VM, as the VM's
user and without credentials, into `~/<name>`, the remote's last part without `.git`; a
name the machine already holds (the first repository's, or one added before; letters
compared without case) is refused before anything is cloned. Nothing of the added
repository's `.devvm/` is read or run. Each added repository is kept as a line `added=`
of the definition's file `source`; `status` lists it on a line `Added:`. A clone that
failed is kept as not cloned, and `add-work` with the same remote tries it again.
`setup-dev` is run afterwards, so that the enrolment knows the new checkout.

## Machines in containers

`devvm create --backend podman` or `--backend docker` (or `DEVVM_BACKEND` in `site.env`,
the project's `config.env` or the environment) makes the machine a container instead of
a VM, for a host without KVM or where a VM is too heavy. The backend is fixed when the
machine is made: every later command finds it from the machine itself. Afterwards the
machine is used as a VM is: `ssh`, `cp`, `push`, `fetch`, `wait`, `setup-dev`,
`add-work`, `use`, `start`, `stop`, `destroy`, and `test --no-reset`. `devvm ls` lists
the VMs and containers in one table, with the column `BACKEND`:

```
  VM                           BACKEND  STATE      IP                 USED  SNAPSHOTS
* myproject-main               podman   running    127.0.0.1:40613       -  -
  myproject-other              libvirt  shut off   -                 4.1G  clean
```

A name is unique across libvirt, Podman and Docker: `create` refuses a name that one of
them holds, and devvm stops where two of them hold one (`ls` marks such a name).
devvm acts only on containers it made (the label `devvm.machine=1`).

What is not offered for containers, and what devvm says instead: snapshots, `reset` and
`save` are refused with the advice to make a VM (`--backend libvirt`); `test` without
`--no-reset` is refused and names `test --no-reset`; `stop` frees the memory and CPUs
and keeps the files.

**What a container widens:** it shares the host's kernel; with Docker, the daemon runs as
root, and membership in the group `docker` is as good as root on the host. Whoever can
route to Docker's bridges reaches a container's ports there: devvm publishes none and puts
each Docker machine on a network of its own (below), but a port published by hand with
Docker is open that way whatever address it is bound to.

### A tool that does not answer

When libvirt, Podman or Docker is installed but does not answer (Docker's daemon stopped,
or the user is not in the group `docker`), devvm leaves it out for that command: its
machines are not listed or found, and `ls` and "No VM" say why (for libvirt installed but
not running, with the command that starts it; `ls` then fails after listing the others).
`create` then refuses, as it cannot check that the name is free there, and says how to
make the tool answer. While libvirt does not answer, a machine it does not show may be an
agent machine: `devvm -n NAME` then reads no `.devvm/` of the current folder, and no
project command runs. On a host where one of the tools is not used, it is left out on
purpose in `site.env`, e.g. `DEVVM_CONTAINER_TOOLS=podman` (the default is
`podman docker`; also from the environment, not from a project's `config.env`): devvm
then neither asks it nor lists its machines.

### How a container machine is built

- **The image** is chosen with `--image` or `DEVVM_IMAGE`, as for a VM: a short name of
  the table `images` (`debian:13`, `ubuntu:22.04`, `ubuntu:24.04`, `ubuntu:26.04`,
  `rocky:9`, `rocky:10`) names the distribution's own container image (key `oci`, e.g.
  `docker.io/rockylinux/rockylinux:9`), or an OCI image reference of a Debian, Ubuntu or
  Rocky image (`--image docker.io/library/debian:13`) is used as it is; a cloud image's
  URL is for VMs only. devvm builds the machine's image on it with
  `container/Containerfile` (openssh-server, sudo, cloud-init, tini, iproute2, curl, xz;
  cloud-init set to leave the network and the package sources to the image),
  once per version of that file and base, as `localhost/devvm-<name>:<hash>` (e.g.
  `localhost/devvm-rocky-9:<hash>`, or `localhost/devvm-oci:<hash>` for a reference), with
  the backend's own tool. On Rocky 9, tini comes from EPEL, which the image then has
  enabled; Rocky 10 has no tini, and catatonit from its AppStream takes its place. `prune`
  removes devvm's images that no container uses, but for the image of the current
  `DEVVM_IMAGE`, which it keeps as it keeps the current base image of VMs. The base is
  taken by its tag, not a checksum, and the image stays as built: like a VM's base image,
  it does not get the distribution's later updates by itself. To take them, devvm's image
  and the base are removed once no machine uses them; the next `create` pulls and builds
  anew. With Podman: `podman rmi localhost/devvm-debian-13:<hash>
  docker.io/library/debian:13`. With Docker, the build keeps no base image (only its
  build cache) and looks the tag up in the registry at every build, so
  `docker rmi localhost/devvm-debian-13:<hash>` is enough.
- **No systemd.** `tini` (catatonit on Rocky 10) is the first process and runs
  `container/devvm-start`: on the first start it runs cloud-init's stages, then `sshd` in
  the foreground; on later starts only `sshd`. The machine needs no added capability or
  privilege, with Podman and Docker alike. Services that need systemd do not run in it;
  neither does Docker: `create` leaves `@docker` and Docker's package names out of
  `DEVVM_PACKAGES` and says so.
- **Provisioning** is cloud-init's, from the same user-data as for a VM: the user with
  the host user's uid and gid, the packages, the host key, the project's `provision.sh`.
  It is copied into the container before its first start and removed from it once the
  host key is installed. `devvm wait` waits for it as for a VM.
- **ssh stays the way in.** Host key checks and the refusal of agent forwarding are
  those of a VM. With Podman, the container's sshd is published on `127.0.0.1` with a
  port Podman picks (`devvm ip` prints `127.0.0.1:PORT`). With Docker, nothing is
  published: Docker would open a published port to every network that routes to its
  bridge (the LAN, if a host there routes to it, and libvirt's VMs), whatever address the
  port is bound to. Instead each Docker machine gets a network of its own,
  `devvm-<machine>`, without traffic between containers, and devvm connects to the
  container's address there (`devvm ip` prints `ADDRESS:22`, an address of that network).
- **Shared folders** are bind mounts, and volumes (`type=volume` in `DEVVM_MOUNTS`) are
  the tool's named volumes, `<machine>-<volume>`, removed by `destroy`. With rootless
  Podman, the host user's uid is the same number inside (`--userns=keep-id`); Docker has
  no user namespace, so the user devvm makes inside has the host user's uid. Either way
  the files the host user and the machine's user write belong to the host user on both
  sides. A file written as root in the machine (with sudo) belongs to a uid of the host
  user's subordinate range under rootless Podman. No virtiofsd is needed.
- **Docker, and Podman run as root, share folders read-only.** Docker runs root of a
  container as root of the host and cannot map the ids of one container, so root in
  the machine could create files owned by root in a writable shared folder, setuid
  ones too, which run as root on the host. Podman run as root (devvm run as root) is
  rootful and does the same. `create` therefore refuses a writable shared folder there,
  before anything is made. The ways on: a machine without the shared checkout
  (`DEVVM_SHARE_WORKSPACE=0`; then `devvm push`, `fetch` and `cp`), entries of
  `DEVVM_MOUNTS` marked `readonly`, or rootless Podman (devvm as an ordinary user). A
  Docker that maps the ids of all its containers (rootless Docker, or `userns-remap` in
  its `daemon.json`) gets writable folders. Where `docker info` or `podman info` fails,
  devvm cannot tell and refuses too, saying so. For a machine made with a writable
  folder by an earlier devvm, `start` warns and `status` flags it (`Unsafe:`): what is
  needed is copied out, then the machine destroyed and re-created. Docker makes folders
  mounted inside a read-only folder read-only only as a best effort, and only on
  Linux 5.12 or later (Docker's docs, "Bind mounts"): such folders are not to be relied
  on.
- **Size:** `DEVVM_VCPUS` and `DEVVM_RAM_MB` become `--cpus` and `--memory`; there is no
  disk size, a container's files live in the tool's storage.

### What reaches a container machine, and what it reaches

Who else reaches every port of a Docker machine on its network (tried with Docker
26.1.5, as Debian 13 ships it, and 29.10.2 from Docker's repository, with libvirt 11.3):

- the host itself, and therefore rootless Podman's containers, whose connections leave
  as the host's;
- with Docker 26, libvirt's VMs on a NAT network (libvirt accepts what they send before
  the forwarding policy applies); Docker 29 blocks them;
- hosts of the LAN that route to this host, unless the host's FORWARD policy is DROP.
  Docker sets that policy when it enables forwarding, unless its option
  `ip-forward-no-drop` is set (Docker's page "Packet filtering and firewalls"), and
  another tool on the host may change it; `sudo iptables -S FORWARD` shows it (first
  line `-P FORWARD DROP`). `create --backend docker` warns when the policy is not DROP,
  and says how to check when it cannot read it without root;
- not other Docker containers, on their networks or on its own.

In the other direction, a Docker machine reaches the ports of libvirt's VMs (tried with
Docker 26.1.5: Docker accepts what leaves its bridges before libvirt's rules apply).
Each Docker network takes a range of Docker's default address pools
(`docker network inspect devvm-<machine>` shows it): with many machines, none should
overlap a network that is needed (a VPN, a libvirt network); `default-address-pools` in
Docker's `daemon.json` sets the ranges.

What a rootless Podman machine reaches: its connections leave as the host's (Podman's
network helper pasta), so it reaches what the host reaches, and the host itself at
`169.254.1.2` (`host.containers.internal` in its `/etc/hosts`): every service of the host
that listens on all interfaces or on the address of one of its networks (libvirt's
bridge, for example), but not one that listens on `127.0.0.1` only. It also reaches
the ports of Docker machines (above) and of libvirt's VMs, as the host does. Inside, the
host's LAN address is the machine's own. (Tried with Podman 5.4.2 on Debian 13,
2026-12-12.) See [Agent machines](#agent-machines) for what this means for an agent's
machine.

### GPU

`create --backend docker --gpu` or `--backend podman --gpu` gives the container
all of the host's NVIDIA GPUs (Docker: `--gpus all`; Podman: the CDI device
`nvidia.com/gpu=all`). The host needs the NVIDIA Container Toolkit, and once, as root,
`nvidia-ctk runtime configure --runtime=docker` and a restart of Docker (which stops
running containers), or for Podman `nvidia-ctk cdi generate
--output=/var/run/cdi/nvidia.yaml`; `create` checks this first and names the command
that is missing. The machine gets no CUDA: the toolkit brings the host driver's
libraries and `nvidia-smi`; a project takes CUDA from its own packages (pip wheels, for
example). `status` shows `GPU: all`. `--gpu` is not offered for VMs.

An agent machine gets the GPU the same way: `devvm -n NAME create --from REMOTE --backend
podman --gpu` (or `docker`). The machine keeps it in its stored definition. An agent with
the GPU reaches the NVIDIA driver's device files and the host driver's libraries, so a
flaw in the driver is within its reach, and the GPU and its memory are shared with
everything else on the host that uses them.

## Configuration

Settings are shell variables named `DEVVM_*`, the same in the files and in the
environment. They are read in this order, later ones win:

1. `defaults.env` next to `devvm`: generic defaults (image, sizing, network,
   packages), each with a comment
2. `~/.config/devvm/site.env` of the invoking user, for all projects, written by
   `devvm setup` (below)
3. `.devvm/config.env` of the project, if present
4. the environment, per command: `DEVVM_RAM_MB=32768 devvm create`. Under `sudo`, they
   are passed after `sudo`: `sudo DEVVM_RAM_MB=32768 devvm create`.

A project can thus override the site's settings, and a command the project's.

### The site's settings and devvm setup

`site.env` holds `DEVVM_POOL_DIR` for images and disks, `DEVVM_SSH_PUBKEY_FILE`, the key
that may log in (devvm uses the private key beside it, the same path without `.pub`; if
that is missing, the key must be in `~/.ssh` or in ssh-agent), and the site's limits
(below). `devvm setup` creates it once; it also asks whether VMs are agent machines by
default (`DEVVM_AGENT_DEFAULT`) and, if so, the login of the account they work as
(`DEVVM_AGENT_ACCOUNT`; see "Agent machines").

Run again, `setup` changes these answers: it offers the values in the file, keeps every
other line as it is, writes once at the end and says which lines changed, or that
nothing did. With the answers on standard input (no terminal), an empty line or none
takes the offered value. A path that is typed must be absolute, without `'`, whitespace
or control characters; setup writes the values in single quotes, and refuses a link at
`site.env` (it writes only a file of its own). Setup needs a public key: without one in
`~/.ssh`, it says so before it asks for the key; `ssh-keygen -t ed25519` makes one, and
`devvm setup` is run again. When setup stops early (no key, an answer it cannot take, a
pool folder it cannot create or write to), it says that the setup did not complete, why,
that nothing was written, and what to do.

`DEVVM_POOL_DIR` needs about 100 GB of free space per VM, must be writable by the user
and traversable by the `libvirt-qemu` user, which includes every folder above it: under
a home folder of mode 0700, `chmod o+x` on that folder is needed, or a pool outside the
home folder (`setup` names the first folder that others cannot search, and `create`
stops there before it downloads anything). `setup` creates the pool or says how.

### The size of a VM and the site's limits

The defaults are 8 cores, 16384 MB of memory and 80 GB of disk (`DEVVM_VCPUS`,
`DEVVM_RAM_MB`, `DEVVM_DISK_GB` in `defaults.env`). `create` shows the size of the VM it
will make: cores, memory and disk, each with where its value comes from (site settings,
the project's definition, the environment, or the default). At a terminal it asks for
each value (Enter keeps it, a value above a limit is asked again) and then whether to
make the VM with that size; anything but `y` makes nothing. Without a terminal it takes
the values as shown and says so. `werkstatt create` runs `devvm create` with its own
terminal, so the question comes once, from devvm.

The exception to the order above are the site's limits: `DEVVM_MAX_VCPUS`,
`DEVVM_MAX_RAM_MB` and `DEVVM_MAX_DISK_GB` in `site.env` (or the environment) cap the
size of a VM, to keep the host from running out of resources. `create` refuses a larger
VM and says which limit it exceeds; a project's `config.env` cannot raise them. By
default there is no limit.

### The guest's image

The VMs run Debian 13 unless another guest is named: `devvm create --image ubuntu:24.04`
for one VM, or `DEVVM_IMAGE=rocky:9` in the project's `config.env` or in `site.env`.
`--image` wins over `DEVVM_IMAGE`. A SPEC is one of:

- a short name of the table [`images`](images): `debian:13`, `ubuntu:22.04`,
  `ubuntu:24.04`, `ubuntu:26.04`, `rocky:9`, `rocky:10`. Each is pinned to a dated build
  of the distribution's cloud image and its sha256, so that test runs are reproducible;
- any cloud image (qcow2) by URL, with its checksum and family after `#`:
  `https://…qcow2#sha256=HEX&family=debian|ubuntu|el[&osinfo=ID]`. The family decides the
  package names and the package tool in the VM; `osinfo` is virt-install's id
  (default `linux2024`). A server that needs a login gets it from `~/.netrc`; a URL
  with a user or password in it is refused, since it would show in messages and settings.

`devvm images` lists the short names; `devvm images SPEC` checks a SPEC as create would
and says what it names, without making or downloading anything.

A download whose sha256 differs is not used. Base images are stored in
`DEVVM_POOL_DIR/base/` by their checksum, so two names of the same file share it. Where
the host's virt-install does not know the image's osinfo id, create uses `linux2024` and
says so. `devvm prune` deletes downloaded images that no VM uses any more, that the
current setting does not name and that were not downloaded or used in the last 7 days
(another checkout's devvm, of another version, may share the pool). The variables
`DEVVM_IMAGE_RELEASE`, `DEVVM_IMAGE_BASE_URL`, `DEVVM_IMAGE_VARIANT` and
`DEVVM_OS_VARIANT` of earlier versions are no longer read; create stops while one is
set. A new entry of the table, or a newer build: `tools/image-entry` prints its line.

## Project configuration

A project configures devvm in a `.devvm/` folder at its root, committed with the
project, so that every checkout of it gets the same VM. `devvm init` creates a starting
`config.env`. All files are optional:

- **`config.env`**: settings that override `defaults.env`, typically
  ```
  DEVVM_VM_PREFIX=myproject-
  DEVVM_PACKAGES="$DEVVM_PACKAGES build-essential python3-venv"
  DEVVM_RAM_MB=8192
  DEVVM_TEST_COMMAND="uv run pytest"
  ```
  `DEVVM_PACKAGES` names the guest's own packages; its default is
  `git curl ca-certificates @docker`, where `@docker` stands for the family's Docker
  (`docker.io` with Compose and buildx on Debian and Ubuntu, Docker CE from Docker's
  repository on Rocky). A project that supports several families sets its packages
  next to its `DEVVM_IMAGE`.
- **`provision.sh`**: runs once in a new VM, as the VM user (with passwordless `sudo`),
  after the packages are installed, from cloud-init. `devvm create` reports a failure,
  with the end of the cloud-init log. Toolchains such as `uv` or `rustup` are installed
  here. It is copied into the VM when the VM is created; changes apply to new VMs.
- **`commands.sh`**: project-specific commands, for what `devvm test` (see
  [Test runs](#test-runs)) does not cover. It is sourced by `devvm`; each
  function `project_cmd_<name>` becomes `devvm <name>` (a `-` in the command is a `_`
  in the function name), and lines appended to `PROJECT_USAGE` show up in the usage
  text. Built-in commands take precedence, except over `project_cmd_test`. The functions
  can use devvm's helpers and variables:

  | Name | |
  |---|---|
  | `vm_run SCRIPT [ARGS...]` | run a local script in the VM (passed as an argument, stdin stays free) |
  | `vm_ssh [ARGS...]` | ssh to the VM |
  | `vm_workspace` | the shared checkout's path in the VM; empty for a VM with `DEVVM_SHARE_WORKSPACE=0` |
  | `vm_git ARGS...` | git in the host repository with SSH set up for the VM |
  | `cmd_push [REF]`, `cmd_fetch` | as the commands |
  | `current_branch` | the branch checked out on the host, fails on a detached HEAD |
  | `as_user CMD...` | run as the invoking user, also under `sudo` |
  | `REPO_ROOT`, `PROJECT_DIR` | the host repository and its `.devvm/` |
  | `DEVVM_VM_NAME`, `DEVVM_VM_USER`, `DEVVM_VM_REPO` | the VM, its user and the checkout in its home |

  Scripts that run inside the VM are kept next to it, e.g. in `.devvm/guest/`, and run
  with `vm_run "$PROJECT_DIR/guest/script.sh" ARGS...`.

`config.env`, `commands.sh` and `provision.sh` are code that runs on the host or in the
VM, like a Makefile: `devvm` is for repositories their user trusts. The `.devvm/` of a
checkout runs unasked; only a remote's definition is asked about (see "A VM from a
remote").

## Upgrading from the version in the data management system repository

devvm started in the data management system ("modama") repository. Since then:

- All settings are named `DEVVM_<old name>`, e.g. `DEVVM_RAM_MB`, in the files as in
  the environment, and so are the variables available to project commands
  (`DEVVM_VM_NAME`, `DEVVM_VM_REPO`, ...). They are renamed in `.devvm/config.env` and
  `.devvm/commands.sh`.
- The site settings are in `~/.config/devvm/site.env` (formerly
  `~/.config/modama-devvm/site.env`); `devvm setup` creates it, with the same pool
  directory and key as before. Existing VMs, their pool and host keys keep working.

New VMs share the checkout by default. VMs created before that share nothing and keep
working with `push` and `fetch`; `DEVVM_SHARE_WORKSPACE=0` creates more of that kind.

The command is `devvm` from this repository (installed with `install.sh`) instead of
`devvm/devvm.sh` in the project.

## Developing devvm

What devvm must do and why it is built as it is, each item with its source:
[`design/requirements.md`](design/requirements.md) and [`design/spec.md`](design/spec.md).

devvm's own tests are in `tests/`, plain bash; `python3` (standard library only) runs the
private-data check, and `shellcheck` for linting and `python3-yaml` for some unit tests
are optional (tests that need them are skipped):

```
tests/run.sh                  # private data, lint and unit tests; no VM; about 20 s
tests/run.sh e2e              # real VMs: create, ssh, test, reset, destroy; minutes
tests/run.sh all              # everything: after a larger change, before a hand-over
tests/run.sh tests/unit/mounts.sh
```

The unit tests run in parallel: all files at once, four tests of each at a time
(`TESTS_JOBS=1 tests/run.sh unit` runs them one after another). The private-data check
(`tools/check_private_data.py`, a copy of Werkstatt's) refuses tokens, private keys,
private IPv4 addresses and the lines of a local denylist `.git/info/denylist` (one Python
regular expression per line, never committed) in the tracked files; it names the place
and the kind, never the value. `git config core.hooksPath .githooks` switches on the
pre-push hook: before every push it runs the same check on the commits the push would
publish, then `tests/run.sh`. A person who decided that a finding may go public pushes
with `git push --no-verify`.

The unit tests source `devvm`, which then defines its functions and settings without
running a command, in a throw-away HOME and repository, and replace libvirt and SSH by
stubs. The end-to-end tests need KVM and libvirt; they create a small VM of a throw-away
project, with a fresh key, in `DEVVM_POOL_DIR` (or `DEVVM_E2E_POOL_DIR`), and
remove it afterwards. The key needs a passphrase, as a person's does: one step runs
`ssh`, `wait` and `setup-dev` without ssh-agent at a pseudo terminal
(`tests/pty_drive.py`), which types it when ssh asks. A trial of devvm by hand uses
such a key too, not loaded in ssh-agent. `tests/e2e/containers.sh` makes a Podman and a
Docker machine and an agent machine with Podman, and needs rootless Podman and Docker
(the group `docker`); the first run builds the image, which needs the network. The unit
tests treat Podman and Docker as not installed unless a test stubs them, so they never
reach the host's.

CI (`.github/workflows/tests.yml`) runs lint and unit tests, and the e2e test on a
runner with KVM, on pull requests, not on pushes, to spare GitHub's runners. The
workflow can be tried before a push with [act](https://github.com/nektos/act) (needs
Docker; install a release binary and check its checksum):

```
act -j lint-unit -P ubuntu-24.04=catthehacker/ubuntu:act-24.04
```

Two limits. `act` runs as root, and devvm skips its libvirt-group check for root, but the
GitHub runner is an ordinary user outside that group: to see what it sees, the unit
tests are run as such a user, e.g. `sudo -u nobody -H bash -c 'unset SUDO_USER SUDO_UID
SUDO_GID; cd REPO && tests/run.sh unit'`. And the `e2e` job needs KVM and libvirt, so it
is run with `tests/run.sh e2e` in a devvm host (below), not in `act`.

devvm is developed in its own VM: `.devvm/` makes the VM a devvm host with nested KVM.
`devvm create` in this repository, then `devvm test [all|e2e|...]` runs the tests there.

## License

MIT; see [`LICENSE`](LICENSE).
