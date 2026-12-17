# Inventory: what devvm offers

Step 2 of the benefits argumentation for devvm's README. Not reviewed by a person; written by an agent from the sources below.

**Sources read.** In the worktree `/home/dev/devvm/.worktrees/readme-benefits` (branch `readme-benefits`, HEAD `4d217cf`): `README.md` (whole); `design/requirements.md` (whole); `design/spec.md` (whole, including "Open questions"); `defaults.env`, `images`, `install.sh`, `.devvm/config.env`, the head of `.devvm/provision.sh`; in `devvm` the list of `cmd_*` functions, `cmd_init`, `cmd_update`, `cmd_version` and the option parsing; `.github/workflows/tests.yml`; the names of every test function in `tests/unit/*.sh` and `tests/e2e/*.sh` (not their bodies). Run: `./devvm` (prints the usage, exit 1), `./devvm --help` (exit 0) and `devvm --help` from `/tmp`, outside a git repository (prints the usage, exit 0). Not run: any test (`tests/run.sh`), any command that makes, changes or removes a machine, `devvm setup`, `ls`, `images`. Not read in full: `cloud-init/`, `guest/setup-dev.sh`, `container/` (their behaviour is taken from spec.md and README). GitHub was not queried; "specified" and "proposal" come from the design files only.

**Abbreviations.** Sources: `RM` = README.md, `Rq` = design/requirements.md, `Sp` = design/spec.md, with the section or item; `t:` names test files that hold the behaviour (`u/` unit, `e/` e2e). Stakeholders: **Dev** developer; **DevA** developer with a coding agent; **TR** test runner (human, script, CI); **TF** tester of a fixed commit; **LL** developer with a long-lived VM; **AM** agent that pushes by itself and its principal running agent machines; **HO** host owner; **DD** devvm developer; **FV** first visitor of the README. "All" means every stakeholder who uses the command. States: **built** (on the default branch at 4d217cf), **specified** (in the design files, not built), **proposal** (only an open question, a lean or an idea).

## 1. Install, setup and version

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| Install from a git clone, without root | One `git clone` and `install.sh` put the `devvm` command on the user's PATH, no root needed. | FV, Dev, HO | built | RM "Installation"; Rq F12; Sp "Install and update"; `install.sh`; t: u/install.sh |
| Install at a fixed version | A clone checked out at a tag or commit installs and updates without error, so a team can stay on one version. | HO, TR, Dev | built | Rq F12; Sp "Install and update"; t: u/install.sh (`test_install_from_a_detached_clone`, `test_update_on_a_detached_clone`) |
| `install.sh` never overwrites a real file | An existing `devvm` that is not a link is left alone and named. | FV | built | `install.sh`; Sp "Install and update" |
| `install.sh` says what comes next | It says when `~/.local/bin` is not on PATH, when virt-install is missing, and "Next: devvm setup". | FV | built | `install.sh`; RM "Installation" |
| `devvm update` | Updates devvm in place (`git pull --ff-only` in its clone). | Dev, HO | built | RM "Installation"; usage text |
| `devvm version` / `--version` | Says which commit runs, its date, and whether it is a release or a candidate, without the network. | Dev, HO, AM | built | Rq F12; Sp "Install and update"; t: u/install.sh |
| `devvm setup`, the site settings | Asks once for the folder for disks, the SSH key and the agent-machine default, and writes `~/.config/devvm/site.env`. | FV, Dev, HO, AM | built | RM "Configuration" item 2; Rq F10; Sp "Settings"; t: u/setup.sh |
| `setup` run again keeps the file | Offers the current values, changes only the lines asked, keeps comments and order, and says which lines changed or that nothing did. | Dev, HO | built | Rq F10; Sp "Settings"; t: u/setup.sh |
| `setup` that stops says so | A stopped setup says that it did not complete, why, that nothing was written, and what to do (e.g. `ssh-keygen -t ed25519`). | FV | built | Rq F10; Sp "Settings"; t: u/setup.sh |
| `setup` checks the disk folder | Warns about a folder above the pool that QEMU cannot pass (a 0700 home) and stops on a pool the user cannot write, with the command that fixes it. | FV, HO | built | Sp "Privileges"; RM "Configuration"; t: u/setup.sh |
| `setup` ends with the next command | A complete setup ends with "Next: in a git checkout of your project, run: devvm create". | FV | built | Rq F10; Sp "Settings"; t: u/setup.sh (`test_a_complete_setup_ends_with_the_next_command`) |
| Missing prerequisites named in order | Says which packages to install first (with the line for the host's family), then the group `libvirt`, then `devvm setup`; for libvirt that is installed but not running, the start command. | FV | built | Rq N5; Sp "Privileges"; RM "Prerequisites"; t: u/hints.sh, u/setup.sh |
| SELinux and QEMU-user hints | On Rocky, `setup` names QEMU's user and the `semanage`/`restorecon` lines for a pool outside libvirt's folder. | HO | built | Sp "Privileges"; RM "Prerequisites" |
| `devvm init` | Writes a commented starting `.devvm/config.env` for a project. | Dev | built | RM "Project configuration"; `devvm` `cmd_init` |
| Usage text, also without a repository | `devvm`, `-h`, `--help`, `help` list every command, the project's own included; help goes to stdout with exit 0, also outside a git repository. | FV, all | built | Rq N5; Sp "CLI conventions"; usage text (run); t: u/cli.sh (`test_help_outside_a_git_repository`). Note: RM "Usage" still calls help outside a repository "a known defect"; the run from `/tmp` printed the usage with exit 0. |
| Upgrade notes from the old in-repo version | Says what to rename when moving from the copy that lived in the data management system repository. | Dev (existing users) | built | RM "Upgrading from the version in the data management system repository" |

## 2. Making a machine

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `devvm create`: ready to use | One command downloads and checks the base image, makes and boots the VM, installs packages, runs the project's provisioning and takes the snapshot "clean". | All | built | RM "Usage"; Rq F6; Sp "create"; t: e/lifecycle.sh |
| Progress and next steps | `create` says what it waits for and ends with the next commands for interactive work and for test runs. | FV, Dev | built | Rq F6; Sp "create" step 8; t: u/create.sh |
| Size shown with its origin, asked and confirmed | Shows cores, memory and disk with where each value comes from, lets each be changed at a terminal, then asks `[Y/n]`; without a terminal it takes the values and says so. | Dev, HO | built | Rq F10; Sp "create" step 1; RM "Configuration" |
| Shares listed before anything is made | Prints each shared folder (writable or read-only), or that it shares none, before the VM exists. | Dev, DevA, AM | built | Rq F4; Sp "create" step 2; RM "Shared folders" |
| Guest image of choice | Debian 13 by default; Ubuntu 22.04/24.04/26.04 and Rocky 9/10 by short name, or any cloud image by URL with its checksum. | Dev, TR | built | RM "The guest's image"; Rq "Operating conditions"; Sp "create" step 3; `images`; t: u/image.sh |
| Pinned, checksum-verified images | Each short name is a dated build with its sha256; a download with another checksum is not used. | TR, TF, HO | built | Rq N3; Sp "create" step 3; `images`; t: u/image.sh |
| `devvm images [SPEC]` | Lists the short names, or checks a SPEC as `create` would, making and downloading nothing. | Dev, AM | built | RM "The guest's image"; Sp "create" step 3; t: u/image.sh |
| Base image shared and downloaded once | Base images are stored by checksum and shared by every VM; two creates of one image download it once. | HO, Dev | built | RM "The guest's image"; Sp "create" step 3; t: u/image.sh (`test_a_download_in_progress_is_waited_for`) |
| End-of-life check of image entries | A unit test fails once a release in the table passes its end of standard support, so it is removed. | DD | built | `images` header; t: u/image.sh (`test_every_entry_is_complete_and_supported`) |
| `tools/image-entry` | Prints a new line for the image table. | DD | built | RM "The guest's image"; `tools/image-entry` |
| Logins over a `~/.netrc` | An image server that needs a login gets it from `~/.netrc`; a URL with a password in it is refused. | Dev, HO | built | RM "The guest's image"; Sp "create" step 3; t: u/image.sh |
| `--no-wait` and `devvm wait` | `create` can return once the VM boots; `wait` finishes waiting for provisioning later. | Dev, TR | built | RM "Usage"; Sp "create" step 8, "wait" |
| Failed provisioning fails `create` | A failing `provision.sh` makes `create` fail with the end of the cloud-init log. | Dev, TR | built | Rq N6; Sp "cloud-init"; RM "Project configuration" |
| A failed `create` leaves nothing | A create that fails before the VM exists removes its disk, so a second `create` just works. | Dev, TR | built | Sp "create" step 5; t: u/create.sh |
| Parallel creates | Several creates may run at once; the step libvirt cannot run twice is taken one after the other, with a message. | AM, HO | built | Sp "create" step 6; RM "Agent machines"; t: u/create.sh |
| Disk smaller than the image stops early | A disk setting below the image's size stops `create` naming the size to set. | Dev | built | Sp "create" step 5 |
| Rocky guest restarted for Docker | On Rocky, a VM whose Docker needs a newer kernel is restarted once before the snapshot. | Dev | built | Sp "cloud-init"; t: u/image.sh |

## 3. Names, many machines, long-lived machines

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| One VM per branch or worktree by default | Each worktree gets its own VM, disk, snapshots and host refs, named after project and branch. | Dev, DevA | built | RM "VM names"; Rq F1; Sp "VM identity and naming"; t: u/settings.sh |
| Worktrees of a project listed together | The name prefix comes from the main repository, also in a linked worktree. | Dev | built | Sp "VM identity and naming"; t: u/settings.sh |
| Separate addresses per VM | Each VM has its own address, so the same service ports do not collide. | Dev | built | RM "VM names" |
| `-n NAME` | Any command can address any other VM. | All | built | RM "The guest's image" (end), "VM names"; usage text; t: u/settings.sh |
| `DEVVM_VM_NAME` in the environment | A shell or script picks its VM once. | TR, Dev | built | RM "VM names"; Sp "VM identity and naming"; t: u/use.sh |
| `devvm use` | A checkout keeps one VM under a name of its own across branches; per worktree, never committed. | LL | built | RM "Long-lived VMs"; Rq F1; Sp "VM identity and naming"; t: u/use.sh |
| Message for a missing VM offers `use` | On a new branch devvm says there is no VM of that name and offers to create one or keep the existing one with `use`. | LL | built | RM "Long-lived VMs"; Sp "VM identity and naming"; t: u/use.sh |
| A VM lives as long as you like | The README says a VM may live for an afternoon or for months; only the default name follows the branch. | LL, FV | built (documented) | RM "VM names"; Rq F1 |
| `devvm ls` | Lists every machine on the host (VMs and containers, other projects, agent machines) with state, address, disk used and snapshots; `*` marks this checkout's. | All | built | RM "Usage"; Rq F16; t: u/hints.sh, u/containers.sh |
| `ls` and "No VM" say how to reach a listed one | Where this checkout has no machine, they name `-n NAME COMMAND`. | FV, Dev | built | Rq F16; t: u/hints.sh |
| `devvm status [-v]` | Shows state, address, size, workspace, snapshots, and for remote-made VMs the remote, commit, checkouts and enrolment. | All | built | RM "Usage"; Sp "Commands", "create --from"; t: u/containers.sh, u/add_work.sh |
| Detached HEAD has no default name | Instead of a VM shared by every detached checkout, devvm asks for `-n` (or `use`). | Dev | built | Sp "VM identity and naming"; t: u/settings.sh, u/use.sh |

## 4. Lifecycle of a machine

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `start` / `stop` that wait | `start` returns when SSH answers, `stop` when the VM is off. | All | built | RM "Usage"; Rq F13; Sp "CLI conventions"; t: u/ssh_probe.sh |
| `save` | Writes the VM's memory to disk and stops it: frees RAM and CPUs, survives a host reboot; `start` restores it with running processes. | LL, Dev | built | RM "Usage"; Rq F13; Sp "save and start"; t: u/save.sh |
| `start` continues a paused VM | A VM paused by libvirt (for instance on a full disk) runs again with `start`. | Dev | built | Sp "save and start"; t: u/save.sh |
| Clock set after restore and reset | After a restore, a pause or a reset the guest clock is set from the host. | Dev, TR | built | Rq F7; Sp "save and start", "Snapshots and reset"; t: u/save.sh, u/snapshots.sh |
| Network started when needed | `start` and `reset` start libvirt's network if it is not active (e.g. after a host reboot). | Dev | built | Rq N6; Sp "save and start"; t: u/save.sh |
| `destroy` | Removes the VM, disk and snapshots after a question; `-y` in scripts. The base image and host key stay. | All | built | RM "Usage"; Rq F13; usage text |
| `prune` | Deletes base images and container images no machine uses, keeping those in use or touched in the last 7 days. | HO | built | RM "The guest's image"; Sp "create" step 3 |
| `ip` and port forwarding | Prints the VM's address; ports are reachable there or through `devvm ssh -L`. | Dev | built | RM "Usage"; usage text |

## 5. Working in the machine

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `devvm ssh` starts in the workspace | Login and `devvm ssh CMD` start in the checkout, as in a devcontainer. | Dev, DevA | built | RM "Shared folders"; Sp "setup.sh"; t: u/hints.sh |
| Docker and passwordless sudo in the VM | The VM user may use Docker, Compose and `sudo` without a password, so builds, services and system changes happen inside. | Dev, DevA | built | RM intro, "Development with Claude Code"; Sp "cloud-init" |
| Same owner on both sides | The VM user has the host user's uid and gid, so files in shared folders keep their owner. | Dev | built | RM "Shared folders"; Rq F2; Sp "cloud-init"; t: u/cloud_init.sh |
| git identity in the VM | The host's git name and email are set in the VM (ordinary VMs). | Dev | built | Sp "setup.sh"; t: u/agent_machine.sh (`test_an_ordinary_vm_gets_the_git_identity_as_before`) |
| A real machine, not a container | Kernel settings, privileged containers, system-wide installs and Docker Compose work, as in a whole machine. | Dev, DevA, FV | built | RM intro; Rq "Demand" |
| Nested VMs | A devvm VM can itself run VMs (devvm is developed that way). | DD, Dev | built | Rq "Operating conditions"; Sp "Tests and CI"; `.devvm/` |

## 6. Shared checkout and mounts

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| Shared checkout, like a devcontainer | The checkout is shared read-write at `/workspaces/<folder>`; edit on the host, run in the VM; commits in the VM are commits on the host. | Dev, DevA | built | RM "Shared folders"; Rq F2; t: u/mounts.sh, e/lifecycle.sh |
| Linked worktrees and their submodules work | `git status` in the VM behaves as on the host, also in a linked worktree with submodules. | Dev | built | RM "Shared folders"; Rq F3; Sp "setup.sh"; t: u/mounts.sh |
| git in the VM does not prune the host's worktrees | The VM's git is set not to prune worktrees it cannot see. | Dev | built | RM "Shared folders"; Sp "setup.sh" |
| Further mounts in devcontainer syntax | Host folders (read-write or read-only) and VM-disk volumes, with devcontainer's variables. | Dev | built | RM "Shared folders"; Rq F4; Sp "Shared folders and mounts"; t: u/mounts.sh |
| Volumes | Folders on the VM's disk over parts of the workspace: faster, apart from the host's builds, full file-system semantics, reverted by `reset`. | Dev | built | RM "Shared folders"; Sp "setup.sh" |
| Read-only shares enforced by the host | A `readonly` share holds against root in the VM, also after a remount. | Dev, DevA | built | Rq N10; RM "Shared folders" (known limitation paragraph); e2e test named in Rq N10 |
| Missing mount source: clear stop | A missing source folder stops `create`, `start`, `reset` and `test` naming the folder and the way out; `status` flags it. | Dev | built | Rq N6; Sp "Shared folders and mounts"; t: u/mounts.sh |
| Warning about a writable share (setuid risk) | `create`, `start` and `reset` warn that root in a libvirt VM can leave a setuid-root program in a writable shared folder, and name the ways to avoid it. | Dev, DevA, HO | built | Rq N10; Sp "create" step 6; RM "Shared folders"; t: u/mounts.sh |
| What the shared checkout lets back onto the host | The README lists the files the VM can change that the host runs later (`.devvm/`, git hooks and settings, Makefiles), and what to do. | DevA, FV | built (documented) | RM "Shared folders" |

## 7. Without a shared checkout: push and fetch

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| Unshared VM (`DEVVM_SHARE_WORKSPACE=0`) | A VM that shares nothing with the host, for a test VM on a fixed commit or for work the host must not see. | TF, DevA | built | RM "Without a shared checkout"; Rq F5 |
| `devvm push [REF]` | Sends a branch (or `origin/X` as `X`) from the host repository to the VM's checkout; the first push creates it with submodules. | TF | built | RM "Without a shared checkout"; Sp "push and fetch"; t: u/push_fetch.sh |
| `push --force` | Updates the VM's branch after an amend or rebase; the old commit stays in the VM's reflog. | TF | built | Rq F5; Sp "push and fetch"; t: u/push_fetch.sh |
| `devvm fetch` | Brings the VM's branches to the host as `<vm>/*`, to push upstream from there. | TF, DevA | built | RM "Without a shared checkout"; Sp "push and fetch"; t: u/push_fetch.sh |
| Rejected push names the way on | A refused push names `fetch` and `push --force`; `fetch` before the first push says there is no checkout yet. | TF | built | Sp "CLI conventions"; t: u/push_fetch.sh |
| Upstream credentials stay on the host | Commits travel through the host repository; the VM never holds upstream credentials. | DevA, TF | built | Sp "push and fetch"; RM "Without a shared checkout" |

## 8. Snapshots and reset

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `snapshot NAME` | Records the running VM's state (disk, volumes, memory) under a name. | Dev, DevA, LL | built | RM "Usage"; Rq F7; Sp "Snapshots and reset" |
| `snapshot -u`, `-l`, `-d` | Updates a snapshot taken too early, lists them with creation time, deletes them. | Dev, LL | built | RM "Usage"; Rq F7; t: u/snapshots.sh |
| `reset [NAME]` | Returns the VM to "clean" or another snapshot, running, with its clock set. | All | built | RM "Usage"; Rq F7; t: u/snapshots.sh, e/lifecycle.sh |
| `reset` lists unpushed work and asks | Before it reverts, `reset` lists changed files, commits on no remote, detached commits and stashes in the VM's repositories, and asks; nothing found, no question; `-y` in scripts. | DevA, Dev, TR | built | RM "Development with Claude Code"; Rq F7; Sp "Snapshots and reset"; t: u/unpushed.sh |
| `reset` asks when it cannot look | A VM that is off, does not answer in time, or whose git fails counts as a finding, and `reset` asks. | DevA | built | Sp "Snapshots and reset"; t: u/unpushed.sh |
| Saved state discarded before a revert | `reset` removes a saved memory image first, so old memory does not come back over the reverted disk. | Dev | built | Sp "save and start"; t: u/save.sh |
| Snapshots of a saved VM refused | A snapshot of a saved VM is refused, as it would miss the saved memory. | Dev | built | Sp "save and start"; t: u/save.sh |
| Live snapshot refused on old QEMU | Where QEMU cannot snapshot a VM with a share (Ubuntu 24.04), `snapshot` refuses and names `stop`, `snapshot`, `start`; `create` ends without "clean" and says so. | Dev, HO | built | RM "Prerequisites", "Usage"; Sp "Snapshots and reset"; t: u/snapshots.sh |
| Snapshot names list cleanly | `snapshot -l` and `status` show name and time, not virsh's misleading state column. | Dev | built | Sp "Snapshots and reset"; t: u/snapshots.sh |

## 9. Test runs

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `devvm test` | Resets to "clean", runs the project's test command in the checkout, and exits with its status, for scripts and CI. | TR | built | RM "Test runs"; Rq F8; Sp "test"; t: u/test_command.sh |
| Arguments passed on, quoted | Extra arguments go to the test command as given; after `--`, devvm's own options do too. | TR | built | RM "Test runs"; t: u/test_command.sh |
| `--no-reset`, `--snapshot S`, `-y` | Quick iterations without a reset, a run from another snapshot, no question in scripts. | TR, Dev | built | RM "Test runs"; t: u/test_command.sh |
| Login-shell PATH for tests | Tests run with the PATH of an interactive login. | TR | built | RM "Test runs"; Sp "test"; t: u/test_command.sh (`test_login_shell`) |
| Unshared VM gets the branch first | In an unshared VM `test` pushes the host's branch first, so the tests run the host's code. | TF, TR | built | RM "Test runs"; Sp "test" |
| A project's own `test` wins | A project that defines `project_cmd_test` keeps it. | TR | built | RM "Test runs"; t: u/test_command.sh |
| `test` without configuration points to `init` | A missing `.devvm/config.env` is named with how to create it. | FV, TR | built | Sp "CLI conventions"; t: u/cli.sh, u/hints.sh |

## 10. Copying files

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `devvm cp` with docker's rules | Copies one file or folder into or out of a VM, as `docker cp` does, over the verified SSH connection. | TF, AM, Dev | built | RM "Copying files"; Rq F14; Sp "cp"; t: u/cp.sh |
| Copies out of a VM are checked first | What the VM sends is unpacked as the user (never root) into a new folder and checked before anything is written; FIFOs, unreadable entries, type clashes and links in the destination stop it. | AM, DevA | built | RM "Copying files"; Sp "cp"; t: u/cp.sh |
| No setuid bits from the VM | Copies drop setuid and setgid bits and follow the umask. | AM, DevA | built | RM "Copying files"; Sp "cp" |
| Links outside the copy treated as docker does | A relative link leading out is refused before anything is written; an absolute one is kept and named. | AM | built | RM "Copying files"; Sp "cp"; t: u/cp.sh |
| Names from the VM printed safely | Names and errors from the VM are printed as printable ASCII, at most 20 lines. | AM | built | Sp "cp"; RM "Copying files" |

## 11. Project configuration

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `.devvm/` committed with the project | Settings, provisioning and commands travel with the repository, so every colleague gets the same VM. | Dev, TR | built | RM "Project configuration"; Rq F9 |
| `config.env` | The project's settings: name prefix, packages, size, test command, image, mounts. | Dev | built | RM "Project configuration"; `defaults.env` |
| `provision.sh` | Runs once in a new VM as the VM user, to install toolchains. | Dev | built | RM "Project configuration"; Sp "cloud-init" |
| `commands.sh`: project commands | Each `project_cmd_<name>` becomes `devvm <name>`, listed in the usage, with helpers to run scripts and git in the VM. | Dev | built | RM "Project configuration"; Sp "Project configuration (`.devvm/`)"; t: u/cli.sh |
| Layered settings | Defaults < site < project < environment, so a command can override a project and a project a site. | Dev, HO | built | RM "Configuration"; Rq F10; Sp "Settings"; t: u/settings.sh |
| Site size limits a project cannot raise | `DEVVM_MAX_VCPUS/RAM_MB/DISK_GB` cap every VM; `create` refuses a larger one and names the limit. | HO | built | RM "Configuration"; Rq F10; Sp "Settings"; t: u/settings.sh |
| Commented `defaults.env` | Every setting with its default and a comment in one file. | Dev, FV | built | `defaults.env`; Sp "Components" |
| Trust model stated | The README says that `.devvm/` is code like a Makefile: use devvm only in repositories you trust. | FV, Dev | built (documented) | RM "Project configuration"; Rq N9 |

## 12. Claude Code and the development setup

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `devvm setup-dev` | Copies the git identity and installs Claude Code, the kaizen plugin, Matt Pocock's skills, OpenSpec (with Node.js) and terminal-screenshot tools in the VM. | DevA | built | RM "Development with Claude Code"; Rq F11; Sp "setup-dev and the Claude Code token"; t: e/lifecycle.sh |
| `--parts` / `DEVVM_SETUP_DEV_PARTS` | Chooses which of those parts to install (e.g. only the git identity); says the set and where the choice came from before installing. | Dev, DevA | built | RM "Development with Claude Code"; Rq F11; Sp "setup-dev …"; t: u/setup_dev_parts.sh |
| Claude token instead of a login per VM | A token from `claude setup-token`, named once in `site.env`, lets every new VM run Claude without a login; sent over stdin, revocable on its own. | DevA | built | RM "Development with Claude Code"; Rq F11; Sp "setup-dev …" |
| Host's own Claude login never copied | Host and VM do not share one session. | DevA | built | RM "Development with Claude Code"; Sp "setup-dev …" |
| Tools on PATH after `setup-dev` | `~/.local/bin` goes on the PATH in `.bashrc`, so `devvm ssh CMD` finds the installed tools. | DevA | built | RM "Development with Claude Code"; Sp "setup-dev …" |
| OpenSpec telemetry off | OpenSpec's telemetry is turned off. | DevA | built | RM "Development with Claude Code"; Sp "setup-dev …" |
| Passphrase asked once | A key with a passphrase is asked for once in `wait` and `setup-dev`, with no ssh-agent to start. | Dev, DevA, AM | built | RM "Usage", "Agent machines"; Rq F11; Sp "wait", I5/I6; t: u/ssh_probe.sh, e/lifecycle.sh |
| Snapshot with Claude installed | `devvm snapshot dev` after `setup-dev` gives a baseline to reset to with the tools in place. | DevA | built (documented habit) | RM "Development with Claude Code" |
| Review on the host, push from the host | The workflow the README teaches: the agent commits in the VM, the person reviews in the worktree and pushes upstream. | DevA | built (documented habit) | RM "Development with Claude Code"; Rq "Users and use scenarios" |

## 13. A VM from a remote

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `create --from REMOTE` | Makes a VM from a Git remote with no checkout on the workstation; the VM clones its work repository itself. | AM, TF | built | RM "A VM from a remote"; Rq F5, F9; Sp "create --from"; t: u/from_remote.sh, e/lifecycle.sh |
| `--commit`, `--work`, `--branch` | The definition from one commit, the work from another remote or branch (e.g. a fork). | AM | built | RM "A VM from a remote"; Sp "create --from" |
| Trust question for a remote's `.devvm/` | Shows remote, owner, commit and files (or the difference to what was trusted) and asks `[y/N]` before running a remote's definition; remembered per remote and content. | AM | built | RM "A VM from a remote"; Rq N9; Sp "create --from"; t: u/from_remote.sh |
| `--trust-unread-definition` | Trusts without showing, for scripts, recorded as "unread"; `-y` never answers the question. | AM | built | RM "A VM from a remote"; t: u/from_remote.sh |
| Definition stored and used for the VM's life | The trusted `.devvm/` is kept in the pool; later commands read it, never the current folder's. | AM | built | RM "A VM from a remote"; Sp "Settings", "create --from" |
| Definition files checked | Links, odd names, binary files, too many or too large files stop `create` before the question; written files are checked against the commit. | AM | built | Sp "create --from" steps 3, 5; t: u/from_remote.sh |
| Failed clone said plainly | A clone that failed (a private remote) leaves a ready VM, says so, and prints the clone command to run in the VM; `status` says "not cloned". | AM | built | RM "A VM from a remote"; Sp "create --from" step 6 |
| Remote forms checked | Only `https`, `ssh`, `USER@HOST:PATH` or an absolute path are taken; git transports that run commands are not. | AM, HO | built | RM "A VM from a remote"; Sp "create --from" step 1 |

## 14. Agent machines

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `create --agent --from REMOTE` | A VM for a coding agent with `sudo` that holds nothing of the person: no shared folder, no forwarded SSH agent, no git identity, no shared Claude token. | AM | built | RM "Agent machines"; Rq F15; Sp "Agent machines"; t: u/agent_machine.sh, e/lifecycle.sh |
| Mark for the machine's life, fail closed | The kind is recorded outside the VM and read before any project file; a mark that cannot be written leaves no VM, one that cannot be read stops the command. | AM, HO | built | RM "Agent machines"; Rq F15; Sp "Agent machines"; t: u/agent_machine.sh |
| `DEVVM_AGENT_DEFAULT=1` in `site.env` | Makes agent machines the workstation's default; `--no-agent` for an ordinary VM. | AM, HO | built | RM "Agent machines"; Rq F15; t: u/agent_machine.sh, u/setup.sh |
| New host key per agent machine | An agent machine made again under the same name gets a new host key, so it cannot be taken for the old one. | AM | built | Rq N2; Sp "Agent machines" |
| Site-only lines cannot be changed by a project | Lines that count from `site.env` alone (agent forwarding, agent default, enrolment, shared token) cannot be set by a project's plain assignment. | AM, HO | built | RM "Agent machines"; Sp "Agent machines"; t: u/agent_machine.sh, u/enrolment.sh |
| `setup-dev` runs the site's enrolment | On an agent machine, `setup-dev` runs the site's own setup script at a fixed commit, unpacked owned by root, with output shown live as plain text. | AM | built | RM "Agent machines"; Rq F11; Sp "setup-dev on an agent machine"; t: u/enrolment.sh |
| Enrolment named by options, kept per machine | `--enrol-*` options win over `site.env`; the values are kept, so `setup-dev` after a reset runs the same enrolment; `status` shows them. | AM | built | RM "Agent machines"; Rq F11; Sp I1 |
| Claude token per machine | `--claude-token-file` hands one machine its own token on stdin; a file others can read is refused. | AM | built | RM "Agent machines"; Sp I4; t: u/enrolment.sh |
| `add-work REMOTE` | Clones a further work repository into a running agent machine; `status` lists it, `setup-dev` passes it to the enrolment. | AM | built | RM "Agent machines"; Rq F15; Sp "Agent machines"; t: u/add_work.sh |
| `DEVVM_NEXT_HINTS=0` | Leaves out the "Next:" hints for a tool that runs the next step itself. | AM | built | `defaults.env`; Sp "Agent machines" |
| Output of the enrolment bounded | What comes back from the VM is limited in size and time and shown as printable ASCII. | AM | built | Sp I5/I6; t: u/enrolment.sh |

## 15. Machines in containers

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `create --backend podman` or `docker` | Makes the machine a container instead of a VM, where KVM is missing or a VM too heavy; the same commands work afterwards. | Dev, AM, HO | built | RM "Machines in containers"; Rq F16; Sp "Machines in containers"; t: u/containers.sh, e/containers.sh |
| Works on a host without libvirt | With only Podman or Docker, `setup` goes on and offers a pool outside libvirt's folders. | HO, FV | built | RM "Prerequisites"; Sp "Privileges"; t: u/setup.sh |
| One table, unique names | `ls` lists VMs and containers with their backend; a name is unique across libvirt, Podman and Docker. | All | built | RM "Machines in containers"; t: u/containers.sh |
| Only devvm's own containers | devvm acts only on containers with its label. | HO | built | RM "Machines in containers"; t: u/containers.sh |
| A tool that does not answer is left out and named | A stopped Docker daemon or a missing group does not stop VM work; `create` refuses while a name cannot be checked; `DEVVM_CONTAINER_TOOLS` leaves a tool out on purpose. | HO, Dev | built | RM "Machines in containers"; Sp "Lookup"; t: u/containers.sh |
| No systemd, no added privileges | The container runs a small init and sshd, with no added capability; Docker inside is left out and said. | HO, AM | built | RM "Machines in containers"; Sp "No systemd" |
| Rootless Podman maps root | With rootless Podman, root in the machine is a subordinate id on the host, so shared folders stay safe. | Dev, AM | built | RM "Machines in containers"; Rq N10; t: u/containers.sh |
| Docker / rootful Podman: writable shares refused | Where root in the container would be root on the host, a writable shared folder is refused with the ways on; older machines warn at `start` and are flagged in `status`. | HO, Dev | built | RM "Machines in containers"; Rq N10; Sp "Writable shared folders with Docker"; t: u/containers.sh |
| Docker machines on a network of their own | No published port; each Docker machine gets its own network without traffic between containers; `create` warns when the host's FORWARD policy is not DROP. | HO, AM | built | RM "Machines in containers"; Sp "Address" |
| `--gpu` for containers | Gives a container (also an agent machine's) the host's NVIDIA GPUs, after checking the toolkit. | Dev, AM | built | RM "Machines in containers"; Rq F16; Sp "GPU"; t: u/containers.sh |
| What containers do not offer, said plainly | Snapshots, `reset`, `save` and `test` with a reset are refused naming what to do instead. | Dev | built | RM "Machines in containers"; Sp "Commands" |
| What a container widens, documented | The README says what a container shares with the host and what it can reach, per tool. | AM, HO, FV | built (documented) | RM "Machines in containers", "Agent machines" |
| Container image built once per version | The machine's image is built on the distribution's image, reused, and removed by `prune` when unused. | HO | built | RM "Machines in containers"; Sp "Image"; t: u/containers.sh (`test_the_image_is_reused`) |
| Interrupted container create cleans up | Ctrl-C before the first start removes the container and its network. | Dev | built | Sp "Interrupted create"; t: e/containers.sh |

## 16. Protecting the host and the person's credentials

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| No host credentials in the VM | Nothing of the host's keys or logins goes into a VM, apart from a Claude token on opt-in. | DevA, AM, FV | built | RM intro; Rq N1 |
| SSH agent forwarding refused | Every devvm connection switches off agent, X11 and local-command forwarding against the user's SSH config; `devvm ssh -A` is refused unless `site.env` allows it, never into an agent machine. | DevA, AM | built | RM "Without a shared checkout" (SSH paragraphs); Rq N1; Sp "SSH and remote execution"; t: u/ssh_options.sh |
| Forwarding in `~/.ssh/config` detected | A `ForwardAgent` with a socket path in the user's config is found (`ssh -G`) and the connection refused, naming the line. | DevA | built | RM same; Sp "SSH and remote execution"; t: u/ssh_options.sh |
| "Try it" check in the README | Two commands let the reader see that forwarding is refused. | FV, DevA | built (documented) | RM "Without a shared checkout" |
| Verified SSH host keys | Each VM gets a host key from devvm; every connection checks it from the first one, not trust-on-first-use; a re-created VM keeps its identity. | All | built | RM same section; Rq N2; Sp "SSH and remote execution" |
| Connection sharing of the user's config not used | A `devvm ssh … tail -f` in another terminal cannot hold up `create`. | Dev | built | RM same; Rq N2; t: u/ssh_options.sh |
| No root for daily use | Membership in `libvirt` is enough; under `sudo`, files, git and SSH still belong to the invoking user. | Dev, HO | built | RM "Prerequisites"; Rq N4; Sp "Privileges" |
| Text from the VM cannot reach the terminal raw | Names and output from the VM (reset's findings, cp, enrolment) are shown as printable ASCII, bounded. | DevA, AM | built | Sp "Snapshots and reset", "cp", I5/I6; t: u/unpushed.sh, u/enrolment.sh |
| Root of the VM leaves no root file on the host | Specified for every backend; built for containers (rootless Podman maps, Docker refused); for libvirt VMs only a warning (see 6 and 19). | Dev, DevA, HO | built for containers; libvirt: warning only | Rq N10 |
| Few dependencies, asked before adding | bash, git, libvirt tools; optional Podman/Docker; new dependencies only with the owner's consent. | HO, DD | built | Rq N7, "Ways of working" |

## 17. Predictable command line

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| devvm's own messages | One devvm message instead of raw libvirt or virsh errors. | All | built | Rq N5; Sp "CLI conventions" |
| Arguments a command does not take are refused | No silent ignoring; `snapshot --help` makes no snapshot named `--help`. | All | built | Rq N5, F7; t: u/cli.sh |
| Confirmations fail without a terminal | `destroy`, `reset`, `test` with unpushed work fail in a script and say to use `-y`. | TR | built | Rq N5; Sp "CLI conventions"; t: u/hints.sh, u/unpushed.sh |
| Questions that confirm a step default to yes | `setup` and `create` take Enter as yes; questions that guard data stay `[y/N]`. | FV, Dev | built | Rq F17; Sp "Settings", "create" |
| Hints repeat `-n NAME` | A hint for another VM spells `-n NAME` as the user gave it. | Dev | built | Rq N5; Sp "CLI conventions"; t: u/create.sh, u/ssh_probe.sh |
| Fail early and loudly | A missing VM fails at once; a network that cannot start, a pool QEMU cannot reach, a bad image spec stop before a disk or download. | All | built | Rq N6; t: u/create.sh, u/image.sh |
| Waiting commands say what they wait for | `create`, `wait`, `start` report what they wait for and elapsed times. | Dev | built | Rq N6; Sp "wait" |

## 18. Hosts

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| Supported hosts | Debian 13, Ubuntu 24.04 and 26.04, Rocky 9 and 10 with VMs; Ubuntu 22.04 listed in the README, but per requirements tried only in unit tests in a container. | HO, FV | built | RM "Prerequisites"; Rq "Operating conditions"; `.github/workflows/tests.yml` (`unit-hosts`) |
| Docker beside libvirt on Rocky 10 | The README gives the two firewall rules that let the VMs out. | HO | built (documented) | RM "Prerequisites"; Rq "Operating conditions" |
| About 100 GB of disk per VM | The README states the space a VM needs in the pool. | HO, FV | built (documented) | RM "Configuration"; Rq "Operating conditions" |

## 19. Developing devvm

| Item | What it does for its user | Who | State | Source |
|---|---|---|---|---|
| `tests/run.sh` | Private-data check, lint and unit tests in about 20 s without a VM; `e2e` with real nested VMs; `all` before a hand-over. | DD | built | RM "Developing devvm"; Rq N8; Sp "Tests and CI" |
| Unit tests with stubs, in parallel | Unit tests source `devvm` and stub libvirt and SSH, each in a fresh HOME. | DD | built | RM "Developing devvm"; Sp "Tests and CI" |
| e2e with a passphrase key | The e2e tests use a key with a passphrase, typed at a pseudo terminal, as a person's would be. | DD | built | RM "Developing devvm"; Rq "Ways of working"; `tests/pty_drive.py` |
| CI on pull requests | Lint and unit on ubuntu-24.04, unit as a user in five host images, e2e on ubuntu-26.04 with KVM for Debian, Ubuntu and Rocky guests; skips fail the e2e job. | DD, FV | built | `.github/workflows/tests.yml`; Sp "Tests and CI" |
| Private-data check and pre-push hook | Refuses tokens, private keys, private addresses and a local denylist in what a push publishes, then runs the tests. | DD | built | RM "Developing devvm"; Sp "Tests and CI"; t: u/private_data.sh |
| Trying the workflow with `act` | The README says how, and its two limits. | DD | built (documented) | RM "Developing devvm" |
| Self-hosting | devvm's own `.devvm/` makes its VM a devvm host with nested KVM; `devvm test` runs the suite there. | DD | built | RM "Developing devvm"; Sp "Tests and CI"; `.devvm/` |
| Requirements and specification with sources | Every requirement and decision names its source; open questions are listed. | DD, HO | built | `design/requirements.md`, `design/spec.md` |

## 20. Known limitations a reader meets (accepted, built as they are)

| Item | What it means for its user | Who | State | Source |
|---|---|---|---|---|
| Shared files are not protected | `git clean -fdx` or `rm -rf` in the VM acts on the host checkout; commit first or give the agent its own worktree. | DevA, Dev | built (limitation) | RM "Shared folders"; Rq "Known limitations" |
| setuid-root via a writable share on libvirt | Root in a libvirt VM can leave a program that runs as root on the host in a writable shared folder; warned about. | DevA, HO | built (limitation) | RM "Shared folders"; Rq N10, "Known limitations" |
| No ACLs or `chattr` on shares | Use a volume for what needs them. | Dev | built (limitation) | RM "Shared folders"; Rq "Known limitations" |
| Mounts fixed at create | To change them, re-create the VM. | Dev, LL | built (limitation) | RM "Shared folders"; Rq "Known limitations" |
| What `create` set up does not follow `.devvm/` | Packages, `provision.sh`, mounts and size stay as they were for a long-lived VM. | LL | built (limitation) | RM "Long-lived VMs" |
| `devvm ssh CMD` is plain ssh | No login shell, arguments re-parsed. | Dev | built (limitation) | Rq "Known limitations" |
| Branch names that differ only in punctuation share a VM name | `a/b` and `a-b` give the same VM; not detected. | Dev | built (limitation) | Rq "Known limitations" |
| `cp` has no size or time bound | A VM can fill the destination disk. | AM | built (limitation) | RM "Copying files"; Sp "cp", open question 9 |
| A unix-socket forward is not refused | `-R /tmp/a.sock:$SSH_AUTH_SOCK` does what `-A` does; documented, not guarded. | DevA | built (limitation) | RM SSH paragraphs; Sp "SSH and remote execution" |
| A checkout's `.devvm/` runs unasked | Only a remote's definition is asked about. | Dev, FV | built (limitation) | RM "A VM from a remote"; Sp open question 7 (d3-c) |
| Containers share the host's kernel | A kernel flaw is a way out; the README says to prefer a VM for an agent. | AM | built (limitation) | RM "Agent machines", "Machines in containers" |
| Linux x86_64 hosts only | The current state, not a requirement. | FV, HO | built (limitation) | Rq "Operating conditions" |

## 21. Specified, not built

| Item | What it would do for its user | Who | State | Source |
|---|---|---|---|---|
| virtiofsd run by devvm as the user | Close the setuid-root gap of writable shares in libvirt VMs (root in the VM would leave no root file on the host). | DevA, HO, Dev | specified (named as "the later fix", no design yet) | Rq N10, "Known limitations"; RM "Shared folders" ("A later devvm is to run virtiofsd itself") |

## 22. Proposals and open questions

| Item | What it would do for its user | Who | State | Source |
|---|---|---|---|---|
| Help per command | `devvm snapshot --help` would print help for that command, not the whole usage. | FV, all | proposal ("scoped help later") | Sp open question 4 |
| `create` checks `git status` in the VM | Catch a broken shared worktree at create. | Dev | proposal | Sp open question 3 |
| `test --no-reset` without the push | Skip the push of an unshared VM unless asked (hallway lean; code and README push). | TF, TR | proposal (open) | Sp open question 1 |
| `reset` looks deeper | Repositories below `~/*/`, files outside repositories, stale remote-tracking refs. | DevA | proposal (nobody hit it) | Sp open question 6 |
| Trust question for a checkout's `.devvm/` | Ask before running a checkout's definition, as for a remote's (lean: not now). | Dev, FV | proposal | Sp open question 7 (d3-c) |
| Bound for `cp` out of a VM | A limit on size or time. | AM | proposal (open) | Sp open question 9 |
| `sshfs` note in the README | Mentioned in an issue, left out as untried. | Dev | proposal | Sp open question 10 |
| `--gpu` for VMs | GPU for libvirt VMs ("not yet for VMs"). | Dev, AM | proposal | Rq F16; RM "Machines in containers" |
| `--gpu` by index | Choose GPUs, once a host has two. | Dev | proposal | Sp open question 11 |
| A supervisor in containers | A second long-running service in a container (supervisord named). | Dev | proposal | Sp open question 11 |
| `test` on a container without `--no-reset` | Refusal is a lean (Werkstatt's Q2), not confirmed. | TR | built on a lean | Sp open question 11 |
| Docker machines beside agent machines | Whether both may run on one host is open for the principal. | HO, AM | proposal (open) | Sp "Address" |
| Container `create` where the user is not in `libvirt` | Name clash with a VM not checked there; accepted for now as a question. | HO | proposal (open) | Sp "Lookup" |
| Request to libvirt to map ids | Filed by the principal; would let libvirt itself close the setuid gap. | HO | proposal (to be filed) | Rq N10 |

## Discrepancies found while reading

- RM "Usage" says `devvm --help` outside a git repository fails "(a known defect)". Rq N5 (uellue-bot/devvm#27), Sp "VM identity and naming" and `tests/unit/cli.sh` (`test_help_outside_a_git_repository`) say it works, and the run from `/tmp` printed the usage with exit 0. The README sentence is out of date.
- RM "Prerequisites" lists Ubuntu 22.04 among the supported hosts; Rq "Operating conditions" says 22.04 is a host only in unit tests in a container, not with VMs.
- Sp "Tests and CI" says actions are pinned to major tags (`actions/checkout@v7`); `tests.yml` pins a commit id (`@3d3c42e…  # v7.0.1`).
- `./devvm` with no arguments prints the usage and exits 1, `--help` exits 0; consistent with Sp "CLI conventions" only if no command counts as an error; neither file says which.

## Counts

| Area | built | specified | proposal | rows |
|---|---|---|---|---|
| 1 Install, setup, version | 16 | 0 | 0 | 16 |
| 2 Making a machine | 17 | 0 | 0 | 17 |
| 3 Names, many and long-lived machines | 12 | 0 | 0 | 12 |
| 4 Lifecycle | 8 | 0 | 0 | 8 |
| 5 Working in the machine | 6 | 0 | 0 | 6 |
| 6 Shared checkout and mounts | 9 | 0 | 0 | 9 |
| 7 Push and fetch | 6 | 0 | 0 | 6 |
| 8 Snapshots and reset | 9 | 0 | 0 | 9 |
| 9 Test runs | 7 | 0 | 0 | 7 |
| 10 Copying files | 5 | 0 | 0 | 5 |
| 11 Project configuration | 8 | 0 | 0 | 8 |
| 12 Claude Code and setup-dev | 9 | 0 | 0 | 9 |
| 13 A VM from a remote | 8 | 0 | 0 | 8 |
| 14 Agent machines | 11 | 0 | 0 | 11 |
| 15 Machines in containers | 14 | 0 | 0 | 14 |
| 16 Protecting the host | 10 | 0 | 0 | 10 |
| 17 Predictable command line | 7 | 0 | 0 | 7 |
| 18 Hosts | 3 | 0 | 0 | 3 |
| 19 Developing devvm | 8 | 0 | 0 | 8 |
| 20 Known limitations | 12 | 0 | 0 | 12 |
| 21 Specified, not built | 0 | 1 | 0 | 1 |
| 22 Proposals and open questions | 1 | 0 | 13 | 14 |
| **Total** | **203** | **1** | **13** | **217** |

"built" includes 10 rows marked "built (documented)" or "built (documented habit)" (the product's documentation or habit, not a mechanism), the 12 limitations of area 20, and one row built on an unconfirmed lean (area 22, `test` on a container). Row 16 "Root of the VM leaves no root file" is counted as built (containers) although the libvirt half is a warning only.
