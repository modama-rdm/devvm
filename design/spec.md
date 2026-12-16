# devvm: specification

What devvm does and why it does it that way, as of 2026-11-04. Reconstructed from the same sources as [requirements.md](requirements.md),
with the same brackets. User-facing details (all options, examples) are in the
[README](../README.md); this file is the contract and the reasons.

## Components

| File | Role |
|---|---|
| `devvm` | The whole tool: one bash script, `set -euo pipefail`. Sourced instead of run, it defines its functions and settings without running a command (for the unit tests). |
| `defaults.env` | Generic defaults of all `DEVVM_*` settings, commented. |
| `cloud-init/*.tmpl` | user-data and meta-data with `@PLACEHOLDERS@`; devvm appends the parts that come from settings. |
| `guest/setup-dev.sh` | Runs in the VM for `setup-dev`. |
| `install.sh` | Links `devvm` into `~/.local/bin` from a clone. |
| `.devvm/` | devvm's own project configuration: its VM is a devvm host (nested KVM). |
| `tests/` | `run.sh`, `lint.sh`, `lib.sh`, `unit/*.sh`, `e2e/lifecycle.sh`. |

devvm finds its own files next to the resolved script (also through a symlink on
`PATH`), and acts on the git repository of the current directory, the *project*.
[8d96122, c071b47] Except for a VM made with `create --from`: its project is the
definition stored for it in the pool, and no file of the current folder's `.devvm/` is
read (section "create --from"). [uellue-bot/devvm#3]

## Settings

Shell variables `DEVVM_*`, with the same names in the files and in the environment
[c735692]: a generic name like `PACKAGES` in the caller's environment overrode
settings by accident.

Order, later wins: `defaults.env` < `~/.config/devvm/site.env` (per user, all projects,
written by `devvm setup`) < `<project>/.devvm/config.env` < environment. The site's
`DEVVM_MAX_VCPUS/RAM_MB/DISK_GB` are restored after the project file is read, so a
project cannot raise them; `create` refuses a larger VM. [00393ca]

`devvm setup` asks, in this order: the pool directory, the public key, whether VMs are
agent machines by default (`[Y/n]` on a first run, where Enter means yes; on a later run
Enter keeps what `site.env` says, also where it has no line; the end of the input there
stops setup without writing [Werkstatt's round 141: 395, 398]; written as `DEVVM_AGENT_DEFAULT='1'` or `'0'` under a
comment that names `--no-agent`), and only after a yes the agent account's login
(`DEVVM_AGENT_ACCOUNT`; letters, digits, inner hyphens; empty: no line). It asks
nothing about `DEVVM_SSH_FORWARD_AGENT` (forwarding is discouraged, and a question
would offer it). Prompts are printed also without a terminal, and an empty answer or
the end of the input takes the offered value. With no `site.env` it writes the file
whole. With one, it offers the file's values (read by sourcing it in a subshell), asks
no "overwrite?", and writes once at the end, through a file beside it, only the asked
lines whose value changed: replaced where they stand, or added at the end with their
comment; every other line, comments and order stay; a value that equals the file's,
also a missing `DEVVM_AGENT_DEFAULT` answered no, changes nothing. It says which lines
changed, or that nothing did, in which case the file is not written. As `site.env` is
sourced, an answer cannot become code: a path that was changed must be absolute and
hold no `'`, whitespace or control character (a value as it stands in the file is not
checked again: review of 2026-12-03, a pool under `user@example.org/` was refused with
every offer accepted), the login as above, the default `y`, `n` or empty; anything
else stops `setup` before anything is written, and the message says what to type. Every
stop of `setup` says in its first line that the setup did not complete, why, and that
nothing was written, then what to do; with no key found in `~/.ssh` it says so before
the question and names `ssh-keygen -t ed25519`, and an empty answer stops at once; a pool
folder it cannot create stops with `sudo install -d -o USER POOL`. [uellue-bot/devvm#18:
"it should be clear from the message that the setup did not complete"] A pool folder
that exists but that the user cannot write to or search (one of root's under
`/var/lib/libvirt/images`) stops with what devvm writes there and `sudo chown USER POOL`,
or another folder. [uellue-bot/devvm#35: `mkdir -p` took such a folder, and `create`
failed with a bare "Permission denied"] A complete `setup` ends with "Next: in a git
checkout of your project, run: devvm create" (with `--backend podman` or `docker`, the
first one installed, where setup went on without libvirt); where it names a step first
(joining the group `libvirt`, starting libvirt), the line starts "Then," instead; with
`DEVVM_NEXT_HINTS=0` it is left out. [uellue-bot/devvm#36: "`devvm setup` should have the
same!" as `install.sh`'s next step] Every value is written in single quotes
(`DEVVM_AGENT_DEFAULT='1'`). A link at `site.env` stops `setup` before it asks: it
writes only a file of its own there, neither the link's target nor over the link. Against dropping
the question: it was the one place that told a person they were about to change a
working configuration. [the principal, 2026-12-02: "`devvm setup` would be a good place
to settle the defaults with the user, no?"; Werkstatt's change d7-devvm-agent-machine,
decisions 10 to 13, of which 11, 11a and 12 are the directing session's and 11a is not
yet read by the principal]

Implementation: the exported environment is saved (`export -p`), the files are sourced,
then the saved environment is re-applied.

Order at start-up: `defaults.env`, `site.env`; then the VM's name as far as it is known
without a project file (`-n`, `DEVVM_VM_NAME` in the environment, `devvm use`), and for
a command (not the usage) the mark of an agent machine of that VM (section "Agent
machines"); if the
pool holds `<name>.definition/` for it, that is the project, and for `create --from` there
is none; a marked VM without one has no project; otherwise the current checkout's
`config.env`, the name from the settings or the branch, and `commands.sh`. A name from
the settings or the branch, or a libvirt other than the one the mark was read from, has
its mark read before `commands.sh`; a marked VM named so stops every command but `ls`
and `use`, naming `-n`. A name from the settings or the branch that has a stored
definition stops every command but usage, `ls` and `use`, naming `-n`: the checkout's
files were read already. [uellue-bot/devvm#3, Werkstatt's change d3-create-from-remote,
decision 6]

`DEVVM_AGENT_ACCOUNT` (the agent account's login, which Werkstatt's change
d7-devvm-agent-machine defines) is taken from `site.env` only, neither from a project
nor from the environment. Its one use is in the question of `create --from`. The answers
of that question are kept in `~/.config/devvm/trusted-definitions`, beside `site.env`.

Main settings: `VM_PREFIX` (default `<main repository name>-`), `VM_NAME`, `VCPUS`,
`RAM_MB`, `DISK_GB`, `POOL_DIR`, `SSH_PUBKEY_FILE` and `SSH_EXTRA_PUBKEYS_FILE` (both site
and environment only, see "cloud-init"), `LIBVIRT_URI`, `NETWORK`,
`IMAGE_*`, `PACKAGES`, `VM_USER` (`dev`), `SHARE_WORKSPACE` (1), `WORKSPACE_ROOT`
(`/workspaces`), `VM_REPO`, `MOUNTS`, `CLAUDE_TOKEN_FILE`, `TEST_COMMAND`. See
`defaults.env`.

## VM identity and naming

- Name: `-n VM`, else `DEVVM_VM_NAME` exported in the environment, else the name `devvm
  use` set for the checkout, else `DEVVM_VM_NAME` from the settings, else
  `<prefix><branch>` with every character other than `[A-Za-z0-9]` replaced by `-`. A
  detached HEAD or no repository gives no default; only usage (also by `-h`, `--help`
  and `help`, uellue-bot/devvm#27), `ls`, `use` and `images` work then [4ba05da]: a fixed fallback such as `modama-HEAD` would be shared by every detached
  checkout.
- `use` is for a VM that outlives its branch (user, 2026-11-04: a series of branches in
  one checkout, one VM). The name is a file `devvm-vm` in the checkout's own git
  directory (`git rev-parse --absolute-git-dir`): per worktree, untracked, removed with
  the worktree. Not `git config --worktree`: that needs `extensions.worktreeConfig`,
  which some git tools do not support and then refuse the repository. It ranks below
  the environment, so that a script's `DEVVM_VM_NAME` still wins, and above the
  settings, since it is the more specific choice. The message for a missing VM depends
  on where its name came from, and offers `use` when the name came from the branch.
- The prefix comes from the *main* repository's name, also in a linked worktree, so
  that all worktrees of a project list together.
- The name must match `^[A-Za-z0-9][A-Za-z0-9_.-]*$`: it is a libvirt domain, a file
  stem, a hostname and an SSH host alias.
- Everything is keyed on the name: `<pool>/<name>.qcow2`, `<name>.hostkey`,
  `<name>.known_hosts`, `<name>.definition/` of a VM made with `create --from`, the
  libvirt snapshots, and the host refs `<name>/*` of `fetch`.
- `create --from` requires `-n`: without a checkout there is no branch to name the VM
  after. [uellue-bot/devvm#3]

## create

1. Refuse if the VM or its disk exists or the public key is unreadable. A site limit
   (`DEVVM_MAX_*`) that is not a number is refused before the size question, not after
   the yes [review of uellue-bot/devvm#22]. Show the size
   (cores, memory, disk), each value with where it comes from: site settings, the
   project's definition (a checkout's or the stored one of `create --from`), the
   environment, or the default. At a terminal ask for each (Enter keeps it; not a whole
   number above 0, or above the site's `DEVVM_MAX_*`, is asked again) and then
   `Make VM with ...? [Y/n]`; Enter or `y` makes it, any other answer and the end of the
   input make nothing [Werkstatt's round 141: 395, 398]. Without a terminal take
   the values and say so. [uellue-bot/devvm#22: the principal, field test run 1,
   2026-12-07, "ask and confirm, like werkstatt does it now"] Then refuse a size limit
   that is exceeded. When `werkstatt create` runs `create --from`, the question comes
   once, from devvm, through the terminal `werkstatt create` passes on. Print the size. Start libvirt's network if it is not active; if that
   fails, print libvirt's message and the likeliest cause (a host on the network's own
   subnet) and stop, before any disk is made. [uellue-bot/devvm#10, trial of
   2026-12-01]
2. Plan the mounts (below) and print them right after the size, before anything is
   made: one line per shared folder with host path, path in the VM and "writable" or
   "read-only", or that the VM shares no folder with the host; volumes as "on the VM's
   disk". They used to be printed after the VM existed, with only read-only ones marked.
   [uellue-bot/devvm#2, third proposal; Werkstatt's change d7-devvm-agent-machine,
   decision 14] Shares need `virtiofsd` on the host.
3. The guest's image from `--image SPEC`, else `DEVVM_IMAGE` (default `debian:13`): a
   short name of the table `images` (url of a dated build, sha256, osinfo, family, eol;
   unknown keys ignored, for other backends' columns), or an `https://` URL with
   `#sha256=HEX&family=debian|ubuntu|el[&osinfo=ID]`. An OCI reference (contains `/`,
   no `://`) is refused on libvirt, and so is a URL with a user or password before its
   host, with `~/.netrc` named, which the download reads (`curl --netrc-optional`, https
   only also after a redirect) [review 1 of the change `distros`, finding 5]. `devvm images
   [SPEC]` lists the short names or checks SPEC as create does, making nothing, so that
   `werkstatt create --image` checks it before its first step [finding 3]. Every refusal
   comes before anything is made. The
   variables `DEVVM_IMAGE_BASE_URL`, `DEVVM_IMAGE_RELEASE`, `DEVVM_IMAGE_VARIANT` and
   `DEVVM_OS_VARIANT` stop create while set. Downloaded once into
   `<pool>/base/sha256-HEX.qcow2`; a download whose sha256 differs is removed and named
   with both checksums. The download holds a lock of its own (`sha256-HEX.qcow2.lock`,
   `flock`): a second create of the same image waits and uses the first one's file
   [finding 8]. `prune` deletes images that no disk and no setting uses and that
   nothing changed in the last 7 days (the later of mtime and ctime): a pool shared by
   checkouts of other versions [2026-12-12, a prune deleted another checkout's fresh
   download; Werkstatt's change `distros`, decision 6]. An
   osinfo id that `virt-install --osinfo list` lacks becomes `linux2024`, said in one
   line. `create --from --image SPEC` checks SPEC before the fetch and keeps it as
   `image=` in the definition's `source`, where it wins over the definition's
   `DEVVM_IMAGE`. [Werkstatt's change `distros`, decisions 2 to 7; round 136, item 361]
4. Generate the VM's ed25519 host key in the pool, unless it exists (kept across
   re-creates), and write `known_hosts` from it.
5. Disk: a qcow2 overlay on the base image. If `create` fails before `virt-install` has
   defined the VM, the disk is removed again (in the one `EXIT` trap, which also removes
   the cloud-init folder), so that a second `create` does not meet "run destroy first".
   [uellue-bot/devvm#10, trial of 2026-12-01] A `DEVVM_DISK_GB` below the image's virtual
   size (`qemu-img info`, rounded up to whole GB) stops create after the download, before
   the overlay, naming the size to set: a smaller overlay cuts off the image's partitions,
   and the guest waits for its root disk, which showed only as "No IP address" [CI of
   modama-rdm/devvm#28, 2026-12-14: Rocky 9's image is 10 GiB, the e2e test's disk was 8 GB].
6. `virt-install --import` with `--cpu host-passthrough`, virtio disk and network on
   libvirt's NAT network, `--cloud-init` with the rendered user-data, `--graphics none`
   `--osinfo` of step 3,
   but `--video virtio` (without a display device the Debian kernel resets after GRUB),
   and for shares `memoryBacking` memfd/shared plus one virtiofs filesystem per share.
   Where devvm serves the shares itself (see "Shared folders served as the user"), each
   filesystem names devvm's socket (`source.socket`, no `accessmode`, no `readonly`:
   virtiofsd enforces it with `--readonly`, the guest mounts it `ro`, and libvirt 12.0.0
   refuses `readonly` for an external virtiofsd, CI of modama-rdm/devvm#38), the line after the list of shares is "serves them as you
   (virtiofsd VERSION, N processes)", the shares file is written and the virtiofsd
   started before `virt-install`, and a failed `create` ends them and removes the file.
   Elsewhere, right after the list of shares, a writable one gets a warning (N10): "Warning: root
   in the VM can leave a program in FOLDER[, FOLDER] that runs as root on this host
   (setuid), or a device node there (libvirt runs virtiofsd as root without mapping
   ids). DEVVM_SHARE_WORKSPACE=0 or read-only folders avoid it"; `start` and `reset` say
   the same for the writable shares that libvirt serves in the VM's definition; once per command (create may restart the VM), and
   only on `qemu:///system`. No `<idmap>`: virtiofsd 1.13.2 refuses `--uid-map` when libvirt
   runs it as root ("uid_map can only be used by unprivileged user"), and libvirt passes
   no `--translate-uid`; tried with libvirt 11.3.0 on 2026-12-15.
   One `virt-install` at a time per pool (`flock` on `<pool>/virt-install.lock`, held
   only while it runs; a second create says it waits): as a user on `qemu:///system`,
   virt-install uploads the cloud-init ISO into libvirt's pool `boot-scratch`
   (`/var/lib/libvirt/boot`), and two at once failed with "pool 'boot-scratch' already
   exists" on a fresh host, or "has asynchronous jobs running" [hallway test of
   Werkstatt's change `distros`, 2026-12-12; Werkstatt makes machines in parallel].
   virt-install runs outside devvm, or with another pool, are not held back.
7. Record the shared workspace (`host`, `guest`) in libvirt metadata
   (`https://devvm.invalid/1`); commands later read it to tell shared from unshared VMs.
8. `wait`, then snapshot `clean`, then print the next steps for interactive work and
   for test runs. `--no-wait` stops after booting. [b9afb11]

### create --from

`devvm -n VM create --from REMOTE [--commit REV] [--work REMOTE] [--branch BRANCH] [-y]
[--trust-unread-definition]` [uellue-bot/devvm#3; Werkstatt's change
d3-create-from-remote, whose design gives each decision its source]:

1. Checks, before git sees anything: `-n` given; `--from` and `--work` are `https://`,
   `ssh://`, `USER@HOST:PATH` or an absolute path in plain characters (git has transports
   that run commands); `--commit`, `--branch` and the default branch the remote names are
   plain names that do not begin with `-`. Every git call that names the remote runs
   with `GIT_ALLOW_PROTOCOL=https:ssh:file` and a time limit. The VM and a stored
   definition must not exist. `--no-wait` is refused: the clone needs the VM up. A work
   remote that is a path (also the default, a `--from` path without `--work`) is
   refused: the VM clones it and cannot reach the workstation (first user's trial).
2. Fetch REV (default: the remote's default branch, from `git ls-remote --symref`),
   depth 1, into the pool's bare repository `definitions.git` under a ref of this run
   (creates may run at the same time); resolve the commit id once. The fetch and the
   ref of a trusted tree are written under a `flock` of `definitions.git/devvm.lock`:
   two shallow fetches at once failed on `shallow.lock` (review of the code, F4).
3. The tree `.devvm` of the commit: none asks nothing; a `.devvm` that is not a folder,
   an entry that is a link or submodule, a path part `.`, `..`, `.git` or with other
   than `[A-Za-z0-9._+-]`, more than 100 files or 1 MiB, a file with a NUL byte or
   that is not valid UTF-8 stop `create` before the question. Text only, since `git
   diff` shows a file with a NUL byte as "Binary files differ" and hid the line behind
   the NUL, which a "yes" then ran (review of the code, F3, reproduced); the difference
   is shown with `--text` as well.
4. Print remote, owner (from the address: a GitHub account, "as far as the address
   shows" for another host, "a folder of this workstation" for a path, "cannot tell"
   for a path with a part `.`, `..` or an empty one, which GitHub resolves; for the
   account of `DEVVM_AGENT_ACCOUNT` what trusting it means) and commit, also when nothing is
   asked. Trusted means: a line of the answers file with this remote (a trailing `/` or
   `.git` ignored) and this tree id. Otherwise: `--trust-unread-definition` trusts it
   as "unread"; `-y` or no terminal stops, naming a terminal and
   `--trust-unread-definition`; else show the files with their sizes (or the difference
   to the tree last trusted for this remote, printable ASCII only, 300 lines and 256 KiB
   at most) and the command that prints all of it, and ask `[y/N]`; anything but `y`
   stops. A difference that was cut says so directly above the question, with how many
   lines and bytes were not shown and the command; a `y` stays possible then (a person
   may have read it all with that command). The byte cut once said nothing and hid a
   line (review of the code, F2, reproduced). The
   trusted tree is kept by the ref `refs/devvm/trusted/<tree>`.
5. Only after that: write every file from its blob (`git cat-file blob`), the mode from
   the tree, into a new folder in the pool, then check each with `git hash-object
   --no-filters` against its id; a mismatch stops. Not `git archive` of the commit: it
   applies `export-subst` from the root's `.gitattributes` and wrote a commit's message
   into a trusted file (Werkstatt's review of 2026-12-02, finding V1, reproduced; a
   unit test holds the case). Add the file `source` (remote, commit, tree, work remote,
   branch, repository name, date; read, never sourced) and move the folder to
   `<pool>/<vm>.definition/`, also for a commit without `.devvm/`.
6. Run `devvm -n VM create` again: start-up then reads the stored definition as every
   later command does (in the pool of `DEVVM_POOL_DIR` from the environment where it is
   set there, else site.env's; the hallway test of 2026-12-12, bug 3: start-up had looked
   in site.env's pool only and refused the inner create), and `create` goes on as in "create", with the workspace not
   shared, and after `wait` clones the work remote in the VM (`git clone [-b BRANCH] --
   WORK ~/<name>`, as the VM user, ssh without agent forwarding, no prompts, output as
   printable ASCII) before the snapshot `clean`. A failed clone ends `create` with a
   status other than 0 after the snapshot, with git's last lines, "the branch B does not
   exist" when git says so, and the command to run in the VM; no guess at the cause.
   The file `source` records `cloned=yes` or `no`, and `status` says "not cloned"
   unless it is yes (first user's trial: it claimed a clone that had failed).
7. If no VM exists when `create --from` ends, the stored definition is removed; when
   libvirt cannot say, it stays (without it, later commands would read the current
   folder's `.devvm/` for that VM).

`--agent` and `--no-agent` choose the kind (section "Agent machines"); the file
`source` records it as `agent=1` or `agent=0` for step 6, which writes the mark.

For such a VM: `status` shows the definition's remote and commit; `destroy` removes
`<pool>/<vm>.definition/`; `push` and `fetch` refuse; `test` refuses without
`--no-reset` (after a reset no push brings the checkout up to date) and pushes nothing;
a relative mount source is an error. The question is a trial (the owner: "Let's try
that!").

### Agent machines

[uellue-bot/devvm#7; Werkstatt's change d7-devvm-agent-machine, whose design gives each
decision its source; the principal's answers 74 and 76 there]

- **The kind.** `devvm -n VM create --agent --from REMOTE` makes an agent machine,
  `--no-agent` an ordinary VM; both together stop `create`. Without either, the site's
  `DEVVM_AGENT_DEFAULT` decides (1: agent machine), read from `site.env` alone with
  `site_value`, as `DEVVM_SSH_FORWARD_AGENT` and `DEVVM_AGENT_ACCOUNT` are. An agent
  machine is made from a remote only: `create --agent` without `--from`, and `create`
  without `--from` where the default is 1, stop before anything is made and name `--from
  REMOTE` and `--no-agent` (decision 8a). It then always has a stored definition whose
  content the person was asked about.
- **The mark.** `create` of the stored definition writes `<agent-machine/>` into the
  domain's metadata in devvm's namespace (`META_URI`, where an ordinary VM records its
  shared workspace), `--live --config`, right after `virt-install` and before `wait` and
  the snapshot `clean`, and reads it back. From the host key until then, the `EXIT` trap
  (also run on INT, TERM, HUP) removes the VM, its disk, its host key and `known_hosts`,
  and says whether no VM was left behind. It removes a VM only once this run's
  `virt-install` has returned with success; stopped while `virt-install` runs, it leaves
  a VM of that name alone and names `destroy`. A lock per VM name (`flock` on
  `<pool>/<vm>.create.lock`), taken before `create` checks that the VM does not exist and
  held until `create` ends, stops a second `create` of the same name. A `SIGKILL` in that
  window cannot be caught, and the trap may fail to remove the VM. The intent is written first: the stored
  definition's `agent=1` is in place before `virt-install` starts. At start-up, a VM
  whose stored definition says `agent=1` but which has no mark allows only `status`
  (which says so) and `destroy` (which removes it with its host key); every other
  command stops and names `destroy`. Nothing writes the mark again; `undefine` at `destroy` removes it with the VM; the
  snapshot holds the domain's definition, so `reset` keeps it (one e2e step checks it).
- **Read first, fail closed.** For a command (not the usage), start-up reads the mark of
  the VM named by `-n`, the environment or `devvm use` before any project file:
  `virsh list --all --name`, then `virsh metadata --uri META_URI` (C locale). A VM that
  is not listed has none. A read that succeeds with exactly `<agent-machine/>` (blank
  lines aside) means an agent machine; one that succeeds with anything else that does not
  name `agent-machine` (an ordinary VM's workspace, or the empty line of libvirt 11.3.0
  without the element) an ordinary VM. A read that fails means an ordinary VM only when
  all it printed, blank lines aside, is libvirt's `error: metadata not found: Requested
  metadata element is not present`; any other result of either call stops the command
  and says so. A marked VM never reads the current folder's `.devvm/`. The
  result is kept in `VM_MARK`, unset at the top (an exported value is not taken), set
  again after the project's `config.env` (an assignment there does not count), and
  read-only before `commands.sh` when devvm runs as a command. A VM named by the
  checkout's settings or branch has its mark read after the project's `config.env`, and
  is then refused if marked. The libvirt for this read is the environment's
  `DEVVM_LIBVIRT_URI` if exported, else `site.env`'s; if the project's file names
  another, the mark is read there too, a VM marked in one and not in the other stops
  the command, and otherwise the mark of the libvirt acted on counts (review of
  2026-12-03: a VM in the second libvirt only, unmarked, with `agent=1` in its stored
  definition, was used as an ordinary VM). The read names its libvirt with `virsh -c`.
  `DEVVM_LIBVIRT_URI` and `LIBVIRT_DEFAULT_URI` are read-only from then on, and
  `VIRSH_DEFAULT_CONNECT_URI`, which virsh prefers to `LIBVIRT_DEFAULT_URI`, is unset at
  the top and after the project's file, and read-only (review of 2026-12-03). The lines that count from `site.env` alone are read-only right after
  `site_value` reads them, and the mark's namespace `META_URI` is read-only from the top.
  What holds: a plain assignment in a project's file (the stored definition or a
  checkout's `config.env` or `commands.sh`) cannot change the mark, its namespace, the
  libvirt it was read from, or those lines; bash stops devvm with its "readonly
  variable" error, except for `VM_MARK` in `config.env`, which is set again after it.
  What does not hold:
  such a file is shell code in devvm's own process (it can define a function `virsh`, or
  anything else); the guard for the stored definition is the question of `create --from`
  (decision 8b).
- **What an agent machine does not get.** No share whatever `DEVVM_SHARE_WORKSPACE`
  says, and a `type=bind` entry of `DEVVM_MOUNTS` stops `create` naming it (volumes are
  kept); `create` prints "shares no folder with the host, since it is an agent machine".
  No git identity from `create`. `devvm ssh -A` is refused whatever
  `DEVVM_SSH_FORWARD_AGENT` says. `destroy` removes the host key, and `create` removes a
  host key left by an earlier VM of the name before it makes its own (issue 7: with the
  key kept, a machine made again cannot be told from the old one). The hints after
  `create` name `setup-dev`, say that no git identity and no Claude token were placed,
  and name no `claude`. With `DEVVM_NEXT_HINTS=0` (default 1, `defaults.env`) the
  "Next:" hints of `create --agent`, `add-work` and `setup` are left out, for a tool that runs the
  next step itself [Werkstatt's uellue-bot/werkstatt#46: devvm's "Next: … setup-dev" lines
  in the middle of `werkstatt create` read like an instruction to the person].
- **Further work repositories** [Werkstatt's change w2-several-repositories, D4; the
  principal, question 6 there: "sounds about right!"]. `devvm -n VM add-work REMOTE
  [--branch B]`, on a VM whose stored definition says `agent=1` and that is marked,
  checks `REMOTE` with `check_remote` and the branch with `plain_ref`, names the checkout
  with `work_repo_name`, refuses a name equal, letters compared without case, to the
  definition's `repo` or to an added repository's (nothing is cloned), and clones as
  `create` does (`git clone [-b B] -- REMOTE ~/<name>`, no prompt, no forwarded agent,
  output as printable ASCII). It appends `added=<remote> <branch or -> <yes|no>` to the
  definition's `source` (replaced whole through a new file); the line of a failed clone
  is replaced where it stands when the same remote is added again, so the order of the
  repositories, which the enrolment's pairs and Werkstatt's `rules_<n>` follow, stays (review of
  w2, finding 4). `status` prints a line `Added:` per
  such line after `Workspace:`. Each line is checked again in those forms where it is
  read. Nothing of the added repository's `.devvm/` is read.

### cloud-init

- The user `DEVVM_VM_USER` gets the host user's uid and gid (raised to 1000 if lower,
  since system ids exist in the image), groups `sudo` (on el `wheel`), `docker`, `adm`, passwordless
  `sudo`, and the public key. `adm` lets it read the cloud-init log. [c3df199, df5847c;
  `wheel`: Werkstatt's change `distros`, decision 9]
- After the public key, the keys of the file `DEVVM_SSH_EXTRA_PUBKEYS_FILE`, in the same
  `ssh_authorized_keys`, for VMs and containers alike (both render the same template).
  [modama-rdm/devvm#24]
  - The setting: the absolute path of one file in OpenSSH's `authorized_keys` format
    (`sshd(8)`, "AUTHORIZED_KEYS FILE FORMAT"), without options; a file, as
    `DEVVM_SSH_PUBKEY_FILE` is one, rather than key lines in a variable, and one file
    rather than a list of paths separated by whitespace, so that a path may hold spaces
    and the file can be reused. Empty means no further keys. [item 215, the principal,
    2026-12-16: "How does that work with paths that contain whitespace? Should be given
    an example to users since not obvious to everyone", and "in a file sounds clean and
    reusable"] The list's name `DEVVM_SSH_EXTRA_PUBKEYS` was never released; where it
    is set, `create` says in one line that it is now `DEVVM_SSH_EXTRA_PUBKEYS_FILE` and
    does not use it. Both settings are taken from the environment if exported there, else from
    `site.env` (`site_value`); a value from a project's `config.env` or a stored
    definition is not used, and `create` says so in one line per setting naming the
    file. Read-only once read, like the other lines of the site. For
    `DEVVM_SSH_PUBKEY_FILE` this also fixes which private key ssh gets with `-i`.
    [uellue-bot/devvm#41]
  - Checked by `create` before anything is made (VM and container), the main key's file
    as well (its first key is the one that goes in): each file is read once, as the
    user, and must be a regular file of at most 64 KiB (a FIFO would block, `/dev/zero`
    never end); one that holds `PRIVATE KEY` is refused, as is a line with a control
    character or DEL (it would make the user-data invalid YAML, and cloud-init would
    make no user), a line that is not one key as `ssh-keygen` writes it (type, key,
    comment; `ssh-keygen -l` must take it), which also refuses `authorized_keys` options
    such as `command=` in front, and a file without a key. As `sshd` does, lines that
    are blank (spaces and tabs only) or start with `#` after spaces and tabs are
    skipped. [item 215] The message names the file, the line number and where
    the setting is set, never the line itself. `render` fails where the keys cannot be
    read, and no user-data is written then. [review of the branch, 2026-12-15]
  - `create` lists each further key by its fingerprint and comment, beside the shares
    (`lets log in as well: ...`). The keys are fixed when the machine is made, as the
    main key is; `status` does not show them, since it reads the machine, not the
    settings, and devvm keeps no record of the keys a machine got.
- The primary group is created in `bootcmd` with the host gid, or any gid if taken.
- `packages` from `DEVVM_PACKAGES` (default: git, curl, ca-certificates, `@docker`).
  `@docker` stands for the family's Docker: `docker.io docker-compose docker-buildx`
  (debian), `docker.io docker-compose-v2 docker-buildx` (ubuntu; 26.04 has no
  `docker-compose`), Docker CE from Docker's RHEL repository, added as `yum_repos` with
  its key (el). [Werkstatt's change `distros`, decision 8; lean 73 of round 136] The key
  comes with devvm (`cloud-init/docker-ce-rhel.asc`, fingerprint `060A 61C5 1B55 8A7F
  742B 77AA C52F EB6B 621E 9F35` as Docker's install page names it, checked 2026-12-12)
  and is written by `write_files`, never fetched when a guest is made. [review 1 of the
  change `distros`, finding 1]
- `ssh_keys`: the pre-generated host key. No other secrets. [README]
- `runcmd`: a generated `setup.sh` (as root), Docker enabled, then the project's
  `provision.sh` as the VM user. A failing `provision.sh` fails cloud-init. [8d96122]
  On el, a Docker that does not start while `needs-restarting -r` asks for a restart is
  no error, and create restarts the VM once after `wait`, before the snapshot: Rocky
  10's Docker CE pulls the modules of a newer kernel than the image runs (`xt_addrtype`).
  [probe P1 of the change `distros`, 2026-12-12] Without `needs-restarting` a Docker
  that does not start is an error; the VM is restarted only on the guest's own answer,
  and a Docker that does not run after the restart stops create, said as such. [review
  1 of the change `distros`, finding 7]

### setup.sh (generated, runs as root in the VM)

- Mounts each virtiofs share and each volume (a bind mount of
  `/var/lib/devvm/volumes/<name>`), recorded in `/etc/fstab` with `nofail`. Mount
  points are created as the VM user where possible, so that those inside a share belong
  to the host user. A volume inside the workspace thus leaves an empty folder in the
  host checkout. [c3df199, HT]
- For a shared linked worktree (git links, `guest_git_links`; only where nothing exists
  yet):
  - a symlink from the checkout's host path to `/workspaces/<folder>`, since the
    repository records the worktree by its host path; without it git considers the
    worktree prunable;
  - a symlink to the main repository's git directory where its relative path from the
    checkout leads (e.g. `/workspaces/<main>/.git`), since submodules of a worktree
    link to their module directories by relative paths [#8, PR #9].
- `gc.worktreePruneExpire=never` for the VM user: the VM does not see the host's other
  worktrees, and `git gc` would prune them from the shared repository.
- The host's git `user.name` and `user.email`; login shells `cd` into the workspace,
  through `/etc/profile.d/devvm-workspace.sh`. `devvm ssh CMD` sources the same script
  before CMD, so that it starts where a login does, also on a VM named with `-n`.
  Arguments that begin with `-` go to ssh, after a check of what ssh makes of them (see
  "SSH and remote execution"), since only ssh knows where the
  command starts among its options; a VM without the script stays in the home
  directory. [owner, 2026-11-07, hallway test 2026-11-07] The script moves only an
  interactive shell or one of `devvm ssh CMD` (`DEVVM_WS_CD=1`): Rocky's `/etc/bashrc`
  sources `/etc/profile.d` for every shell, and devvm's own commands over ssh (`cp` with a
  relative path) then started in the workspace. [probe P3 of the change `distros`]

## Shared folders and mounts

- `DEVVM_SHARE_WORKSPACE=1` (default): the checkout at `DEVVM_WORKSPACE_ROOT/<folder
  name>`. A linked worktree also gets the main repository's git directory shared at its
  host path, because the worktree's `.git` file names it by absolute path. [c3df199]
- `DEVVM_MOUNTS`: devcontainer `mounts` syntax (`source`, `target`, `type=bind|volume`,
  `readonly`; `consistency` ignored), separated by whitespace. Relative sources are
  relative to the checkout, relative targets to the workspace in the VM;
  `${localWorkspaceFolder}`, `${localWorkspaceFolderBasename}`,
  `${containerWorkspaceFolder}`, `${localEnv:VAR}` are substituted.
- Paths must be absolute and free of whitespace, `,`, quotes, `\`, `&`, `<`, `>`:
  they end up in fstab, libvirt XML and option strings.
- Why devcontainer conventions: users know them, and the README promises "like a
  devcontainer". [c3df199]
- A missing source folder is an error with a way out. At `create`: the normalised path,
  where `DEVVM_MOUNTS` is set (environment, `config.env`, `site.env` or defaults) and
  "create the folder, or fix or remove the mount", before anything is created. Later
  (the folder or the checkout removed on the host): `start` and `reset` (so also `test`)
  check the sources in the VM's libvirt definition first and refuse, naming the folder
  and the remedies (restore it, or re-create the VM without it, since shares are fixed
  at create); `status` shows a `Missing:` line. Why: with a missing source libvirt
  cannot start the share's virtiofsd; a failed live revert left the VM off and an
  orphaned root virtiofsd holding its log file, so every later start failed until root
  killed it (libvirt 11.3.0, virtiofsd 1.13.2). A running VM keeps the mount, empty and
  not writable; nothing can prevent that. [S, 2026-11-04]

### Shared folders served as the user

N10 for libvirt VMs [the principal on uellue-bot/devvm#40, 2026-12-16, on the draft from
the user's side: "LOVE IT! Please build like this."; probes P-13 to P-18 of
`design/research/shared-folders.md` on the branch `share-research`].

- **When:** on `qemu:///system`, for a user other than root (devvm under `sudo` serves
  as `SUDO_USER`), with a virtiofsd that has `--translate-uid` and `--migration-on-error`
  (1.13 and later). Elsewhere libvirt runs virtiofsd as before, with the warning of
  `create` step 6 (the principal on #40, 2026-12-15: "as a fallback we just warn").
- **One virtiofsd per share, as the user**, started with `setsid` (it outlives the
  command) with `--socket-path=SOCKET --shared-dir FOLDER --translate-uid
  squash-guest:0:UID:4294967295 --translate-gid squash-guest:0:GID:4294967295
  --migration-mode find-paths --migration-on-error guest-error
  --migration-verify-handles`, and `--readonly` for a read-only share. Root in the VM:
  its files are the user's, `mknod` and `chmod` of root's files fail with EPERM, setcap
  with EOPNOTSUPP (P-14, P-15). Output goes to `SOCKET`'s folder as `TAG.log`; `start`
  shows its last lines when virtiofsd does not come up within 10 s.
- **Processes, not systemd user units** (the draft named units, "to decide"): without
  linger, the default, systemd ends a user's units at the last logout (`loginctl(1)`,
  enable-linger: "a user manager is spawned for the user at boot and kept around after
  logouts"), and a running VM would lose its shared folders; logind keeps the session's
  processes where `KillUserProcesses=no`, the default of Debian, Ubuntu and Rocky.
  devvm finds a process again by virtiofsd's own pid file `SOCKET.pid`, which virtiofsd
  keeps locked (`flock`) while it runs: a pid file without the lock counts for nothing.
  virtiofsd is two processes, the pid file's one (the leader of the process group that
  `setsid` makes) and its sandboxed child, which serves the VM and holds the lock too;
  devvm signals the group, only where a member's command line names
  `--socket-path=SOCKET` (SIGTERM and SIGCONT, SIGKILL after 5 s), and `status` reports
  any stopped member. virtiofsd is started without devvm's open files, which it would
  otherwise hold for the VM's life (create's lock among them). [review of the branch by
  two agents, 2026-12-16]
- **One devvm at a time** starts or stops shares (`flock` on `<pool>/shares.lock`):
  `start` and `reset` take it before they read the VM's state and give it up once QEMU
  has started, so that a second start of the same VM finds it running instead of ending
  the virtiofsd its QEMU uses. `reset` checks the pool (below) before it stops the VM.
  One order for the two locks: the VM's snapshots lock (below) first, then this one;
  `start` and `reset` take the first too, `reset` before it stops the VM, and both give
  them up before they wait for SSH. In the other order, `destroy` (which holds the first
  when it ends the shares) and a `start` or `reset` of the same VM would wait for each
  other, and every start in the pool with them. [sixth double review, 2026-12-17] `stop`
  and `save` give up the shares lock once they have ended the shares, and a `start` that
  finds the VM running gives up both: create's restart of an EL guest (`stop`, then
  `start` in one devvm) would otherwise take the snapshots lock while it holds the shares
  lock. [seventh double review] `stop` reads the VM's state again once it holds the
  shares lock, and leaves the virtiofsd and sockets of a VM that a `start` holding the
  lock has started meanwhile; `reset` looks for its snapshot again once it holds the
  snapshots lock, before it stops the VM. [eighth double review]
- **The socket:** `<pool>/<VM>.sockets/TAG.sock`, beside the VM's disk (shorter than
  108 bytes, else `create` refuses the VM name) [the principal on #40, 2026-12-16, 247:
  "Yes, before handover please! This sounds sensible to keep them together."; first in
  `/run/user/UID`, whose ACL gave every QEMU search on the user's runtime directory].
  QEMU's user can search the pool already, as it must for the disks (`create` refuses a
  pool it cannot reach); devvm adds nothing on the pool. devvm makes the VM's folder
  `0700`, refuses it where it is a symlink or not the user's, and sets its whole ACL
  (`setfacl -k`, then `--set u::rwx,g::---,o::---,u:QEMU:--x`, so that nothing
  inherited from a default ACL of the pool survives), and read and write on each socket
  for QEMU's user (`libvirt-qemu`, on Rocky `qemu`) after each start of virtiofsd (it
  makes the socket `0700`, which would mask a default ACL; P-14). The pool must be the
  user's, on a local file system, and no other user may write to it: not others, not a
  named entry of its ACL (also a default one), not a group other than the user's
  private group (named as the user, no members listed). Such a user could rename the
  folder away and put one with their own socket in its place, which QEMU would hand the
  guest's memory. A pool on NFS, CIFS, FUSE or a cluster file system is refused: root
  under sudo may not see into the user's folders there, and another host could share
  the pool. These checks come before `create` downloads anything, and before `start`
  switches an older VM. [second double review of the branch, 2026-12-16] Who can connect: the user, root, and every QEMU
  process on the host, the last until the VM's own QEMU has connected (virtiofsd serves
  one connection).
- **The shares file** `<pool>/<VM>.shares`, "TAG rw|ro FOLDER" per line: the definition
  names only sockets. Written by `create` and the switch, removed by `destroy`.
- **Life cycle:** virtiofsd exits when QEMU disconnects (P-14). `create`, `start` (also
  the restore of a managed save) and `reset` start each share's virtiofsd before QEMU
  starts, after ending what is left of an earlier one; a failed `virsh start` or revert
  ends them again. `reset` first stops a running VM with `virsh destroy` (its state is
  discarded anyway): QEMU restarts within a live revert, and the new process needs a
  listening virtiofsd, which the end of the old one would take down. `stop`, `save` and
  `destroy` end what is left and remove the VM's socket folder. A live `snapshot` needs nothing: the
  VM stays connected. libvirt alone (`virsh start`, autostart) cannot start such a VM:
  it fails closed ("Failed to connect to ...: Connection refused").
- **Older VMs:** a VM whose definition names folders (`<source dir>`) is switched by
  `start` while it is shut off, and by `reset`: the definition and the domain XML of
  each snapshot (`virsh snapshot-create --redefine`, the current one with `--current`)
  then name the sockets, without `accessmode`, `<binary>` and `<readonly/>` (libvirt
  12.0.0 does not start a domain with `<readonly/>` beside a socket: "readonly mode
  cannot be set for externally started virtiofsd"). A snapshot cannot be redefined in
  place without `<readonly/>` (libvirt's ABI check against the snapshot of that name:
  "Target filesystem access mode does not match source", 11.3.0 and 12.0.0), so devvm
  removes the snapshots' metadata, leaves first, and defines them again, parents first,
  the current one current [third double review, read in the sources of libvirt 11.3.0
  and 12.0.0]. The same runs, at `start` while the VM is off and at `reset`, for a VM
  whose definition or snapshots carry `<readonly/>` beside a socket (made by an earlier
  devvm of this branch), so that a reset to "clean" does not bring back libvirt's
  virtiofsd, nor fail; one line says what was done (the switch, `<readonly/>` taken out
  of the definition, or only the snapshots defined again; a resumed repair that also
  defines the definition again says that the VM and its snapshots were defined again
  [eighth double review]). A definition or snapshot
  counts as changed only where its text differs, not its blank line at the end, which
  `virsh` prints [seventh double review: otherwise every start redefined]; a file devvm
  cannot read counts as changed [eighth double review].
  It is resumable [fourth double review, 270]: once libvirt has taken the new
  definition, every snapshot is saved in
  `<pool>/<VM>.snapshots-before/` (the user's, `0700`; dumped with `--security-info`):
  `N.xml` as it was, `N.new.xml` as it will be, synced, and last `list` (number, 1 for
  the current one, name; parents first), through `list.tmp`, synced and renamed. The
  work files lie in `<pool>/<VM>.snapshots-work` (`0700`), not in `/tmp`. Each step
  until then is checked (the definition and each snapshot dumped, not empty, the list of
  snapshots, which one is current, where `virsh` fails with anything but "has no current
  snapshot" (its error output read apart from its answer, so that lines such as
  `LIBVIRT_DEBUG=1` adds neither lose the current mark nor stand for the reason [eighth
  double review]), the shares file, the folder saved whole): a failure says what failed and
  that nothing was removed, and leaves no folder; where the folder could not be saved
  after libvirt took the definition, it says so instead, and that the next `start`
  repairs the snapshots; a definition libvirt refuses is said with where to look
  (`virsh edit`) or to make the VM anew, and in a resumed repair that the snapshots
  an earlier `start` or `reset` may have removed are kept in the folder [sixth, seventh
  and eighth double review]. With the list,
  devvm removes the metadata of every listed snapshot libvirt still has (`--metadata`,
  each checked), defines all again, and removes the folder only when libvirt lists every
  one. A refusal says "Cannot start" or "Cannot reset" (and for reset that the VM is
  left off and not reverted), keeps the folder, and names the snapshots libvirt lacks,
  each with its `virsh -c URI snapshot-create VM --xmlfile N.xml --redefine [--current]`
  (shell-quoted) to take it back as it was; where libvirt refuses the same again, the
  way on is to take them back, remove the folder and drop the refused snapshot with
  `snapshot -d`. The next `start` carries on from the folder, also where the definition
  has meanwhile gained a share devvm cannot take over, and says so in a line of its own;
  `reset`, `snapshot`,
  `snapshot -u` and `snapshot -d` refuse while it is there and name `stop`, `start`
  (each looks again once it holds the VM's snapshots lock [seventh double review]). A
  folder without `list` (cut short, or left by an earlier devvm of this branch) is not
  removed by the repair: `start`, `reset` and `snapshot` (also `-u`, `-d`) refuse and
  name the way back, with the names read from the files (as libvirt has them, not
  XML-escaped) in the order saved; `destroy` removes it with the VM. `snapshot`,
  `snapshot -d`, `start`, `reset` and `destroy` (these two after their question) and the repair
  take a lock per VM (`<pool>/<VM>.snapshots.lock`); `destroy` removes both folders, and
  `create` removes those of an earlier VM of that name removed outside devvm, saying so,
  only where libvirt listed its VMs without that name (`virsh list --all --name`: `virsh`
  says the same line for any failed lookup of one VM, so its `dominfo` cannot tell) and
  once create goes on (after its last refusal); where the list fails, the folders stay
  [fifth, sixth and seventh double review]. A snapshot deleted with plain `virsh`
  while a folder with `list` is there comes back at the next `start` (open question
  13). A saved VM restores as it
  was saved and is switched at a later start. [the principal's rule for behaviour
  changes with few users: "Let's just change the behavior", round 142, item 7]
- **AppArmor:** where the kernel mediates unix sockets (`network_v9/af_unix` among
  AppArmor's features, as on Ubuntu 26.04) and libvirt uses AppArmor (`virsh
  capabilities`), QEMU may connect only to sockets its profile names, and libvirt's
  `virt-aa-helper` names none for a virtiofsd it did not start (11.3.0, 12.0.0, main):
  QEMU gets "Permission denied", and the kernel logs no denial. One line in the
  abstraction every QEMU profile includes allows devvm's sockets, in a file per pool
  (`/etc/apparmor.d/abstractions/libvirt-qemu.d/devvm<pool path>`, in it `/` as `-`,
  `-` as `+-`, `+` as `++`, and a `+` added where AppArmor would skip the name; one
  name per path [sixth double review]), so that pools or users do not overwrite each
  other's: `<pool>/*.sockets/*.sock rw,` (`w`
  alone is not enough). Its reach: every QEMU of the host may connect to every devvm
  socket that such a line names, in every pool with one, as far as the socket's ACL
  lets it (QEMU's user, as which every QEMU runs). Decided
  per pool [fifth review; the principal, 2026-12-17, 282: "let's keep per pool and
  document the alternative. That keeps creating VMs simpler without permanent admin
  intervention. I have sudo, but not every other user."]. A rule per VM
  (`<pool>/<VM>.sockets/*.sock`) would not narrow it: the line goes into the
  abstraction every QEMU profile includes (libvirt builds each from `TEMPLATE.qemu`,
  virt-aa-helper 12.0.0), and all QEMUs run as one user [sixth review; the principal,
  303: "ok"]. Nor would pools of their own, for the same reasons: AppArmor does not keep
  VMs apart here, and the README says to keep VMs that must not reach each other on
  different hosts [seventh double review, both reviewers: it corrects the README's
  advice of separate pools, which 303 accepted]. What stays open is a window: virtiofsd
  takes one connection, refuses every later one while it serves (connection refused,
  the socket file left in place), and ends when that one closes, so a QEMU that is
  taken over can connect to another VM's socket only from the start of that VM's
  virtiofsd (`create`, `start`, `reset`) until its own QEMU connects, and then gets that
  VM's shared folders while that VM's start fails. [eighth double review: tried with
  virtiofsd 1.13.2 as the user, two clients on its socket] Under `qemu:///session`
  devvm serves no folders itself (`own_virtiofsd`): libvirt runs virtiofsd as the user,
  and this rule does not apply.
  devvm runs no sudo: `create`
  (before the download), `start` and `reset` stop where no file in that folder (nor
  `local/abstractions/libvirt-qemu`) holds the line, compared without comments and
  extra blanks and skipping the files AppArmor's include skips (dotfiles, `README`, and
  the suffixes `.dpkg-new`, `.dpkg-old`, `.dpkg-dist`, `.dpkg-bak`, `.dpkg-remove`,
  `.pacsave`, `.pacnew`, `.rpmnew`, `.rpmsave`, `.orig`, `.rej`, `~`: `_aa_is_blacklisted`
  in libapparmor's `private.c`, which the parser's include uses, AppArmor's master at
  cd1650f9, read 2026-12-17), and print the two commands that add it; once
  per command. A pool path with characters outside `A-Z a-z 0-9 / . _ + -` gets no
  printed rule, but the advice to write one. `DEVVM_APPARMOR_CHECK=0` skips the check,
  for a rule an administrator wrote otherwise. Shown in a nested Ubuntu 26.04 VM (libvirt 12.0.0, kernel 7.0.0): QEMU connects
  with the line, and without AppArmor for that domain, and `libvirt-qemu` connects
  outside QEMU. [the principal on #40, 2026-12-16, 268: "yes that sounds sensible. We
  can test that here, right?"; 274: "go on!"; a report to libvirt is drafted for the
  principal]
- **`status`:** one line per share, "Share: FOLDER (writable|read-only), …": "served as
  you, running (pid N)"; "… is stopped, and the VM waits on the folder: kill -CONT N"
  (state `T`); "… not running: the VM cannot reach the folder; stop, then start" for a
  running VM; "served as you while the VM runs" for a VM that is off; "served by libvirt
  as root" for an older VM, with when devvm takes over. It reads `/proc` and the pid
  file only: a stalled virtiofsd cannot hang it.
- **uellue-bot/devvm#51:** with `find-paths` and `guest-error`, a managed save or a
  snapshot restores after the host deleted a file the guest had looked at; the guest
  gets an error for that file only (e2e test, `tests/e2e/shares.sh`).

## SSH and remote execution

- All connections use `UserKnownHostsFile=<pool>/<name>.known_hosts`,
  `HostKeyAlias=<name>`, `StrictHostKeyChecking=yes`: verified from the first
  connection and independent of the DHCP address. [README]
- All connections, git's too, start with `ForwardAgent=no`, `ForwardX11=no`,
  `PermitLocalCommand=no`; with `ssh`, the first value obtained holds, so they beat
  `~/.ssh/config`. [uellue-bot/devvm#4]
- All connections, git's too, carry `ControlMaster=no` and `ControlPath=none`, so that
  a `ControlMaster auto` in `~/.ssh/config` neither makes one of devvm's connections the
  shared master nor sends it through another's; an `-o Control...` given to `devvm ssh`
  comes after them and is ignored. `setup-dev`'s own master (below) puts its options
  before these. [uellue-bot/devvm#38: with sharing, `create`'s wait for cloud-init became
  the master of a `devvm ssh sudo tail -f ...` in another terminal and did not end until
  that session did; OpenSSH 10.0p2]
- The private key beside `DEVVM_SSH_PUBKEY_FILE` (the same path without `.pub`), when it
  exists, is passed with `-i` to every connection, also git's. Without it, ssh offers
  only the keys of `~/.ssh` and of an agent, so a key elsewhere would fail with
  "Permission denied"; `wait` and `start` then say where ssh looked.
  [uellue-bot/devvm#10, trial of 2026-12-01]
- The address comes from libvirt's DHCP lease.
- `vm_run SCRIPT ARGS` sends a local script as an argument of `bash -c`, not on stdin:
  a command in it that reads stdin (`docker compose exec` without `-T`) would swallow
  the rest of the script. [39a94bc]
- No agent forwarding, enforced: while a forwarded session is open, every process of the
  VM user, including an agent in another terminal, could push anywhere the key may push.
  [README] What was tried with OpenSSH 10.0p2 and `ssh -G`: `-o ForwardAgent=no` holds
  against a configuration file and against a later `-o`; the flags `-A` and `-X` beat
  `-o` in any order and also after the host or inside a group (`-tA`). So `devvm ssh`
  with arguments that begin with an option asks `ssh -G` (same options and arguments)
  and refuses unless forwardx11 and permitlocalcommand are `no` and forwardagent is
  `no`, or `-A` is allowed: `DEVVM_SSH_FORWARD_AGENT=1`, read from `site.env` only, by a
  subshell that sources the file itself after the environment is restored, then with a
  one-line warning. Also tried: a `ForwardAgent` with a socket path or a variable name
  in the configuration beats `-o ForwardAgent=no`, so every connection (`vm_ssh`,
  `vm_git`) asks `ssh -G` first, once per run for the same arguments; only `no` passes
  without the site's line, `yes` means `-A`, any other value is refused, naming the line.
  `-V` and `-Q` print no configuration and are told so. Into an agent machine (section
  "Agent machines") `-A` is refused whatever the line says.
  Port forwardings are not touched (the README documents `-L`); a Unix-socket forward
  (`-R /tmp/a.sock:$SSH_AUTH_SOCK`) does what `-A` does and is not refused: documented,
  not guarded [owner, 2026-12-03]. devvm guards its own connections only; a person's own
  `ssh` to the VM's address takes whatever their configuration says: "we just let them"
  [owner, 2026-12-03]. `HOME` set
  to a folder with another `site.env`, or an exported shell function in the user's own
  environment that changes the answer, is the user's own doing and accepted. A plain
  assignment of the line in a project's `commands.sh` stops devvm (the line is
  read-only once read), but `commands.sh` is code that devvm runs and can do anything
  else, such as define its own `ssh`; guarding that is the trust question of
  `create --from` (d3). `-K` (GSSAPI delegation) is outside the three
  options. `SSH_PREFIX` is set empty at the top and never taken from the environment.
  [uellue-bot/devvm#4; owner, 2026-12-02; review of the draft]

## wait

Probes SSH with `BatchMode` and a short timeout. "Permission denied" means sshd is up
but the key needs interaction (passphrase); the probe then stops and the rest runs in
one ordinary session that asks once. A host key mismatch fails at once. Then
`cloud-init status --wait`; on error, the last 30 lines of the log and failure. Reports
elapsed times. Finally ejects the cloud-init CD-ROM: virt-install deletes the ISO, and
a snapshot that references it cannot be reverted. [b9afb11, 4ba05da]

`start` uses the same probe, with fewer tries, and counts "Permission denied" as up,
with a hint to `ssh-add`; it used to retry until its timeout and fail, though the VM was
up. A shut-off VM or a host key mismatch also fails at once there. [user report, 2026-11-04]

## save and start

From a user request (2026-11-04); the experiments behind it ran on QEMU 10.0 and
libvirt 11.3.

- Names follow libvirt, at the user's choice: `save` is `virsh managedsave` (state
  "saved", as `virsh list --managed-save` shows it; `vm_state` derives it from
  `dominfo`, since `domstate` says "shut off"), and `start` restores it, as `virsh
  start` does. libvirt's `suspend` means pause in RAM. Pausing in RAM was offered and
  not chosen: it frees only CPU, and is lost on a host reboot. Without a pause command,
  a separate `resume` was dropped as well (user, 2026-11-04): `start` continues a VM
  that is paused anyway (`virsh suspend`, or libvirt on a full disk), so that it means
  "make it run" in every state.
- Managed save works with the virtiofs shares (tested: shares and memory intact
  after the restore). It needs disk space up to the VM's RAM in libvirt's save
  directory on the host, outside the pool.
- A save image survives `snapshot-revert`, and the next start restores the old memory
  over the reverted disk (reproduced: files from before the revert came back, and
  kernel errors). `reset` therefore removes it first. This could already happen before
  `save` existed: the `libvirt-guests` service saves VMs this way when the host shuts
  down. `destroy` passes `--managed-save`, without which libvirt refuses to undefine.
- The guest clock stands still while saved or paused (measured: as far behind as the
  pause, not corrected within seconds), so `start` after a restore or a pause sets it
  from the host, as `reset` does.
- `snapshot` refuses a saved VM (the snapshot would not include the saved memory);
  `stop` leaves a saved VM as it is and says how to shut it down; `stop` resumes a
  paused VM first, since a paused guest cannot react to the ACPI shutdown; `ssh` and
  the commands that need the IP say "saved" or "paused" instead of waiting.
- `start` of a libvirt VM that is shut off or saved starts libvirt's network first if it
  is not active, as `create` does (e.g. after a host reboot where the network has no
  autostart), with the same message if that fails. `reset` does the same before the
  revert, which boots the VM. [modama-rdm/devvm#17; `reset`: the principal, 2026-12-15]

## Snapshots and reset

- libvirt internal snapshots, `--atomic`, of the running VM (live), including volumes,
  not shares. Names starting with `-` are refused.
- Where libvirt refuses the live snapshot of a running VM with a vhost-user error (QEMU
  and virtiofsd of Ubuntu 24.04 with a shared folder: "vhost-user backend lacks
  VHOST_USER_PROTOCOL_F_LOG_SHMFD"), `snapshot` refuses with status 3 and names the
  commands to take it while the VM is off (`stop`, `snapshot NAME`, `start`); devvm does
  not stop the VM itself. `create` then ends with the VM ready without "clean", says so,
  and exits 0. Any other refusal is libvirt's message and a failure. `reset` to a snapshot
  whose state is `shutoff` boots the VM, waits for SSH as `start` does and sets no clock.
  [hallway test of Werkstatt's change `distros`, 2026-12-12, bugs 1 and 3; the owner,
  2026-12-13: "I don't like the workaround, that is unexpected. I'd refuse a snapshot and
  tell the user to shut it down themselves, citing the command for that."]
- `snapshot NAME` refuses an existing name; `-u` replaces one (delete, then create;
  libvirt cannot overwrite), `-l` lists, `-d NAME...` deletes, all-or-nothing on missing
  names. [cee2fca]
- `snapshot -l` and `status` list name and creation time, not virsh's table as it is:
  its State column is the VM's state when the snapshot was taken, "running" for every
  live snapshot, which read as if several VMs were running. [user report, 2026-11-04]
- `reset [-y] [NAME]` reverts to `clean` or NAME, running, then sets the guest clock from
  the host, since it resumes at snapshot time. [4ba05da]
  Before it discards anything (the saved state included), it looks into the running VM
  with one SSH command (`UNPUSHED_SCRIPT`) at each `~/*/.git` of the VM user and every
  worktree `git worktree list` names for it: `git status --porcelain` per worktree, and
  `git rev-list --count REF --not --remotes` per branch (remote-tracking refs as the VM
  last saw them; devvm does not fetch). A repository without any remote (the VM filled by
  `push`) reports its branch heads, and devvm asks the host repository whether it has
  each commit (`git cat-file -e`), after checking that the string is 40 hexadecimal
  digits; outside a host repository the branches are "cannot be compared". Findings are
  listed (printable ASCII only, other bytes as `?`, runs of spaces squeezed, lines cut at
  200 characters, 20 lines at most) with one line that everything
  else changed in the VM is lost too, and `confirm` asks; no terminal fails with the hint
  `reset -y`. Also listed: a detached HEAD's commits that no branch and no remote-tracking
  ref holds, and stashes. The VM has 30 s and 64 KiB to answer, and the answer must end
  with `END`. When the VM is not running, SSH fails, the answer is late, too long or
  incomplete, or git fails in a repository, that is a finding too, and `reset` asks.
  Nothing found: no question (a question every time trains `-y`). Not looked at: files
  outside repositories, the shared checkout (the host's). [uellue-bot/devvm#6, measured 2026-12-01; the principal's decision that
  it holds for every user, also for `reset` of a VM that is shut off] The script gets
  the shared checkout's path in the VM and skips a repository that resolves to it: create
  links the checkout into the VM at its host path, which lies in the VM user's home when
  the host user's home has the same path. [hallway test of Werkstatt's change `distros`,
  2026-12-12, bug 8]

## test

`devvm test [-y] [--no-reset] [--snapshot S] [--] [ARGS...]` [5baa2a1]:
reset (unless `--no-reset`), which looks and asks as `reset` does, `-y` being its
option and no longer the test command's when it comes first (`--` passes it on); for an unshared VM push the host's branch (also with
`--no-reset`, so that the tests run the code as on the host; see open question 1); then
`bash -lc 'cd <checkout> && $DEVVM_TEST_COMMAND <ARGS quoted>'`, so the `PATH` is that
of an interactive login. Exit status is the tests'. A project's own `project_cmd_test`
takes precedence, since it predates the built-in command. For a VM made with `create
--from`, `test` refuses without `--no-reset` and pushes nothing: it runs in the VM's own
checkout `~/<repository name>`. [uellue-bot/devvm#3]

## push and fetch (unshared VMs only)

- `push [REF]`: default the host's current branch; `origin/X` becomes `X`. The ref is
  checked on the host first, so a typo leaves no empty repository in the VM. The VM
  checkout `~/<VM_REPO>` is created with `receive.denyCurrentBranch=updateInstead`;
  until it has a commit it counts as new, and the push that gives it one also
  initialises the submodules from their URLs, so an interrupted first push is
  completed by the next. [4ba05da]
- `push --force [REF]` passes `--force` to git's push, so that the VM's branch can be
  updated after an amend or rebase on the host [modama-rdm/devvm#21]. No question: the
  option is the person's choice, as in git; the VM's checkout keeps the old commit in
  its reflog, and `updateInstead` still refuses a checked-out branch whose working tree
  is not clean. A rejected push without it names `--force` beside `fetch`.
- `fetch`: the VM's branches into `refs/remotes/<vm>/*` on the host.
- Commits travel through the host repository, so the VM never holds upstream
  credentials. Both refuse on a shared VM, and on a VM made with `create --from`, which
  clones and pushes by itself. [uellue-bot/devvm#3]

## cp

`devvm cp VM:SRC DEST` and `devvm cp SRC VM:DEST` copy one file or folder, with the
rules of `docker cp` (F14) [OpenSpec change d5-copy of uellue-bot/werkstatt].

- **Arguments**, as docker splits them: an argument is a VM's path if it has a colon and
  neither starts with `/` nor has a part before the colon that starts with `.`; so a
  local path with a colon is written `./a:b` or absolute. `:PATH` is the VM devvm acts
  on. `NAME:PATH` without `-n` starts devvm again with `-n NAME`, because settings are
  chosen by the VM's name at start-up; a NAME other than a given `-n` is an error.
  Exactly one side is in a VM. A relative path in the VM is relative to the VM user's
  home folder (where an SSH session starts); docker's are relative to `/`.
- **Rules**, the same both ways (`cp_target`, which also runs in the VM): a file to a
  missing DEST becomes DEST, to `DEST/` fails, onto a file replaces it, into a folder
  lands under its own name; a folder to a missing DEST (also `DEST/`) becomes DEST, onto
  a file fails, into a folder lands under its own name, and `SRC/.` merges its contents
  into DEST. A missing parent is an error that names it. A link is copied as a link.
  Checked against Docker 26.1.5 on 2026-12-03, with a throw-away container: the same
  results for all of these, both ways.
- **Transport**: a tar stream through `vm_ssh`, so the VM's host key and devvm's SSH
  options hold; not `scp`, which follows links and has no `SRC/.` rule. A VM that is
  off, saved or paused is refused with `devvm ssh`'s message.
- **Out of a VM** [owner, 2026-12-02, choice (a) of question d5-a; review of
  2026-12-02, V14]: the stream is unpacked by the invoking user (under `sudo` not root,
  `as_user`), with `--no-same-owner --no-same-permissions`, so a setuid or setgid bit is
  not kept and the umask applies, also where devvm runs as root itself (as root, tar
  otherwise keeps both from the stream; review of 2026-12-03), into a
  new empty folder `.devvm-cp.XXXXXX` in the folder the copy writes into. Then, before
  anything is written to the destination, `cp` stops, names the entry and writes
  nothing, if: tar failed or warned (a leading `/` or a `..` in a member's name); the
  folder holds anything but the one entry asked for; an entry is not a regular file, a
  folder or a link (a FIFO would make the next recursive read of its folder hang); an
  entry cannot be read (a folder without `u+rx`, a file without `u+r`), or `find` fails
  on it; a file, folder or link meets one of another kind in the destination (`cp -a`
  wrote part and then refused, review of 2026-12-03); DEST
  as typed is itself a link, after every trailing `/` and `/.` is removed (an earlier
  copy can have left it there; the message names the folder it leads to; `x/d//` and
  `x/d/.` wrote through such a link before, review of 2026-12-03); or a place where a file or folder would be written is a link
  already lying in the destination (`find ENTRY ! -type l`, each path tested with
  `[ -L ]`; a folder comes before what is in it, so a link at any depth is met first).
  Only then `cp -a --remove-destination -T` merges the entry in: a link from the VM
  replaces a link of the same name and is not followed. A folder that exists in the
  destination keeps its mode (the staged folder gets it first; `cp -a` alone made `./x`
  at 700 into 775, review of 2026-12-03). Without the check, plain
  `cp -a` writes through a link in the destination (tried 2026-12-02, with GNU tar 1.35
  and two extractions into one folder: the second wrote through the first's link).
- **Text from the VM** (names in messages, the error output of tar and of the VM's side)
  is printed as `vm_text` prints it: printable ASCII only, at most 20 lines.
- **Into a VM**: the VM's side unpacks into a new folder beside the destination and
  brings it into place the same way, without the checks: what it overwrites is the
  VM's own. A link at the destination is treated as docker treats it: followed where it
  is DEST and leads to a folder, replaced by a file, and a folder in its place stops
  `cp` (`test_in_a_link_at_the_destination`, review of 2026-12-03).
- **A file in the destination** that is read-only or a hard link to a file elsewhere is
  replaced, not written into, both ways (`cp -a --remove-destination`; GNU cp 9.7 also
  replaces a hard-linked file without that switch; review of 2026-12-03).
- **Where it differs from `docker cp`**: no `-a`, `-L`, `-q` or `-` (a tar stream is
  `devvm ssh 'tar ...'`); the VM must run; files in the VM belong to the VM user, on the
  host to the invoking user; modes are kept except setuid and setgid, under the umask.
  Links whose target lies outside, as docker treats them (tried with Docker 26.1.5,
  2026-12-03, both directions): a relative link whose target lies outside the folder the
  copy is unpacked into (the parent of the copied entry, or DEST for `SRC/.`) is refused
  ("invalid symlink"), also as the top entry; an absolute link is kept. devvm refuses
  before anything is written (docker had written part), and names every link it keeps
  whose target lies outside the copied entry (`cp_links`, which also runs in the VM;
  the owner: follow docker; review of 2026-12-03: a top entry that is a link had made
  DEST a link without a word). A link that lies in
  the destination: docker follows a DEST that is itself a link (it wrote into the folder
  the link leads to), refuses a folder in its place ("cannot overwrite non-directory"),
  and replaces it by a file; devvm stops at each ("Out of a VM" above).
  Tried with Docker 26.1.5, 2026-12-03.
- **Not guarded**: what the copied files are and what opens them later; a destination
  that the VM itself can change between the check and the merge, through a folder it
  shares with the host (the README says not to copy out of a VM into a folder that VM
  shares); size and time: a VM can send as much as the disk takes, and a sparse file of
  any apparent size (10 KB of stream gave 1 TB, review of 2026-12-03); the README says
  so, and no bound is built (open question 9); a
  link in a part of DEST before the last, which is the person's and is followed, even
  one an earlier copy left (the README says so; `tests/unit/cp.sh` holds the case).

## Project configuration (`.devvm/`)

Read from the current checkout, or for a VM made with `create --from` from
`<pool>/<vm>.definition/.devvm/` and from nowhere else (see "Settings").

- `config.env`: settings. `devvm init` writes a starting one.
- `provision.sh`: copied into the VM at create, runs once as the VM user from
  cloud-init.
- `commands.sh`: sourced; `project_cmd_<name>` becomes `devvm <name>` (`-` in the
  command is `_` in the function); lines appended to `PROJECT_USAGE` appear in the
  usage. Built-in commands win, except over `project_cmd_test`. Helpers available:
  `vm_run`, `vm_ssh`, `vm_workspace`, `vm_git`, `cmd_push`, `cmd_fetch`,
  `current_branch`, `as_user`, `REPO_ROOT`, `PROJECT_DIR`, `DEVVM_VM_*`. [8d96122, 39a94bc]

## setup-dev and the Claude Code token

- Copies the host's git name and email, installs `xvfb xterm xdotool imagemagick` if
  missing, Claude Code with the official installer into `~/.local/bin`, and the
  `kaizen` plugin from the `uellue/skills` marketplace at user scope; each step is
  skipped when done. [fab53b7] The package tool comes from the guest's `/etc/os-release`:
  apt, or on el dnf with EPEL and CRB (`xorg-x11-server-Xvfb xterm xdotool ImageMagick`);
  a package the guest's repositories lack (Xvfb and xdotool on Rocky 10) is named in one
  line, the rest installed. [Werkstatt's change `distros`, decisions 10 and 11]
- Then the two companions kaizen's README recommends [owner, 2026-11-06]: the
  `mattpocock-skills` plugin from the `mattpocock/skills` marketplace at user scope, and
  OpenSpec (`npm install -g @fission-ai/openspec`, latest) into `~/.local`. OpenSpec needs
  Node.js >= 22.12 and Debian 13's is older: the latest 22 LTS tarball from nodejs.org,
  checked against its `SHASUMS256.txt`, unpacked into `~/.local/lib/nodejs` with `node`,
  `npm`, `npx` linked into `~/.local/bin`; no root and no extra apt source (owner's
  choice over NodeSource). `OPENSPEC_TELEMETRY=0` at the top of `.bashrc`, like the
  token, since OpenSpec's telemetry is on by default (owner, 2026-11-06). No
  `openspec init`: that adds files to a project and is the project's decision.
  [owner, 2026-11-06]
- `~/.local/bin` and `~/bin` on the `PATH` from the top of `.bashrc`, before the
  installs, with a guard against a second copy, as Fedora's `.bashrc` does it. Why:
  Debian's `~/.profile` adds `~/.local/bin` only in login shells and only if it exists at
  login, so `devvm ssh CMD`, and shells started from a login before `setup-dev`, did not
  find the tools installed there [#13]. A plain `bash -c` started from an
  environment without these folders on the `PATH` still lacks them. [owner, 2026-12-07]
  Not on an agent machine: there `setup-dev` runs the site's enrolment in place of this
  script, and the `PATH` is the enrolment's to set [#13; d7-6-enrolment-interface].
- No opt-out for kaizen and its companions, although they are third-party and add a
  download of about 30 MB: the owner's own recommendation, "let's push it on people a
  bit unless they complain", "I like more people using it". An opt-out comes when
  someone asks for one. [owner, 2026-11-06] Someone asked (modama-rdm/devvm#16): the
  parts below replace this item.
- The parts, in the order the script installs them: `git` (the identity), `screenshots`
  (the packages above), `claude` (Claude Code and the token), `kaizen`, `mattpocock`
  (both need `claude`), `openspec` (Node.js and OpenSpec). The `PATH` line comes with
  `claude` or `openspec`. One list chooses them, in `DEVVM_SETUP_DEV_PARTS` (layered as
  every setting) and then in `--parts LIST`: comma-separated, read left to right, `-NAME`
  removes a part, `+NAME` adds one, and a list with a name without a sign starts from
  nothing ("only these", as ssh_config's `Ciphers`); `default` and `all` name the whole
  set; empty items are skipped, so `"$DEVVM_SETUP_DEV_PARTS,-openspec"` extends an empty
  value, and spaces around a name are ignored. Default: every part; none is off by
  default. After each list, a plugin whose `claude` the list removed goes with it, and a
  plugin without `claude` otherwise brings it; a line says so for the final set only (a
  plugin that brought `claude` and is installed, one left out while `claude` is out). A
  list that names a plugin and removes `claude` (`kaizen,-claude`) stops, as does an
  unknown name (the message lists the parts) and a list with a newline or another control
  character (a list is read as one line). Before anything is
  installed, one line says the set, the parts left out and where the choice came from
  (`setting_origin`, then `--parts`); an empty set installs nothing. The host passes the
  set to `guest/setup-dev.sh --parts`, which skips the rest; the token is sent only with
  `claude` (without it, a line says that `DEVVM_CLAUDE_TOKEN_FILE`'s token is not sent),
  and "then: claude" is said only then. [uellue-bot/devvm#39, candidate A; the
  principal, 2026-12-15, in the session of the agent machine `werkstatt-dev`: "I like
  optionA, let's run with that!", recorded on uellue-bot/devvm#39 in the comment
  "Recorded from the principal's session …" of the same day; the details of spaces,
  control characters, the notes and the token's line from the review of the branch.
  The readings of the
  proposal's questions 1 to 5 (unsigned means only these; the part names; `-claude` takes
  the plugins and a plugin brings `claude`; F11's opt-out lifted for every part; none off
  by default) are the proposal's text of A and the agent's leans, not yet confirmed one by
  one.] On an agent machine `--parts` is refused and the variable is not read.
- With `DEVVM_CLAUDE_TOKEN_FILE` (from `claude setup-token` on the host; a warning if
  the file is readable by others), the token goes over SSH's stdin, not as an argument,
  which process listings show. In the VM: `~/.config/devvm/claude-oauth-token`, mode
  600, exported as `CLAUDE_CODE_OAUTH_TOKEN` from the *top* of `.bashrc`, before its
  early return, so non-interactive shells get it too. Why: logging in in every new VM
  was annoying [#1]. The host's own login is not copied: host and VM would share one
  session; a separate token can be revoked separately. [be74a09]

### setup-dev on an agent machine

In place of all of the above, the site's enrolment, through rows I1 to I9 of Werkstatt's
change d7-6-enrolment-interface (the table is the contract; its design gives each row's
source) [uellue-bot/devvm#7; the principal's answers 1, 53 and 54 there]:

- I1: `DEVVM_ENROL_REMOTE`, `DEVVM_ENROL_COMMIT`, `DEVVM_ENROL_SCRIPT`, optional
  `DEVVM_ENROL_PARAMS`, read with `site_value` from `site.env` alone; at start-up a
  different value of the environment or a project's file is replaced by the site's and
  noted, and `setup-dev` says it ignored it. The options `--enrol-remote`,
  `--enrol-commit`, `--enrol-script`, `--enrol-params` each win over their line (D1); the
  values used are written, once checked and the commit fetched, to `enrolment` beside the
  stored definition (`remote=`, `commit=`, `script=`, `params=`, the parameter file as an
  absolute path, a value with a control character refused), and a later `setup-dev` takes
  per value the option, else that file's line, else `site.env` (D2); `status` shows the
  file as `Enrolment:`, and it goes with the definition at `destroy`. The options on an
  ordinary VM are refused. [Werkstatt's change w1-werkstatt-commands, D1 and D2, decided
  by the principal on 2026-12-04: "sounds reasonable, let's try it that way!"; without D2
  the README's "run `setup-dev` again" after a reset would stop for want of an
  enrolment] A missing one of the first three, a commit
  that is not 40 lower-case hexadecimal digits, a script path with other than `[A-Za-z0-9._+-/]`
  or a part `.` or `..`, a remote of another form than `create --from` takes, stop before
  anything is fetched or sent.
- I2: the commit is fetched (`--depth=1`, by id) into the pool's `definitions.git` under
  `refs/devvm/enrolment/<commit>`, under its lock, unless it is there; the script must be
  a `100755` blob of that commit. `git archive` of the commit goes over SSH to `sudo bash`
  in the VM, which unpacks it to `<commit>.new`, owned by root, `go-w`, and moves it to
  `/var/lib/devvm/enrolment/<commit>/`, replacing an earlier one (I7). The parameter file
  goes unread to `/var/lib/devvm/enrolment/params`, mode 644; without the line an
  earlier one is removed.
- I3: as the VM's user, `cd` to the tree, `./<script> --vm <name> --commit <id>
  --checkout ~/<repo> --upstream <remote>` [`--params <file>`] [`--claude-token-stdin`],
  each value quoted for the VM's shell; `<repo>` and `<remote>` from the stored
  definition (`repo`, `remote`); without a definition `setup-dev` stops. Then one pair
  `--checkout ~/<name> --upstream <remote>` per line `added=` of the definition's
  `source` (add-work, above), in the file's order, whether or not that clone exists; the
  lines are checked before anything is fetched or sent, and one out of form stops
  `setup-dev`. [Werkstatt's change w2-several-repositories, D5]
- I4: with `--claude-token-file FILE` the file's content is the standard input,
  otherwise `/dev/null`; ssh gets no `-t`, and every connection of `setup-dev` gets `-o
  RequestTTY=no`, which wins over `RequestTTY` in the person's ssh configuration (one e2e
  step sets `RequestTTY force`). FILE must be a readable regular file that
  group and others cannot read (decision 2, where an ordinary VM only warns).
  `DEVVM_CLAUDE_TOKEN_FILE` set anywhere (the variable after all settings, or the line
  of `site.env`) is not used; without `--claude-token-file` a line says so and how to
  give a token; the named file is used even when it is the same file (the owner,
  2026-12-09, in place of answer 54, under which the line stopped `setup-dev`). The file stays,
  and `setup-dev` names it (decision 6). `--claude-token-file` on an ordinary VM is
  refused, naming `DEVVM_CLAUDE_TOKEN_FILE`.
- I5, I6: what comes back from the VM on every connection of `setup-dev` (unpacking the
  tree, copying or removing the parameters, the enrolment), output and error output
  together, at most `ENROL_MAX_BYTES` (1 MiB) per connection, every byte other than tab,
  newline and printable ASCII shown as `?` (`tr -c`, which passes on what it has, also
  without a newline; `head -c` and `tr` run under `stdbuf -o0`, so that each line shows
  as the enrolment prints it, not when a stdio buffer fills or the enrolment ends
  [Werkstatt's uellue-bot/werkstatt#46: "It would be great if I could see what is going on
  since I have to wait a bit", the principal, 2026-12-07]); each connection is limited in
  time like the look of
  `unpushed_report` (`timeout`: 300 s per step, 3600 s for the enrolment, which then
  ends with status 124 and a message; a 300 s step that reaches its limit says so too,
  with a hint to `ssh-add` for a key that left the agent after the probe).
  Under `timeout` ssh cannot ask a question: before the first connection, `wait`'s probe
  in batch mode (each try within `timeout 20`) checks that the key works without one. A
  key that needs its passphrase is asked for once when standard input is a terminal
  (F11, the principal, 2026-12-15): one connection without a time limit opens ssh's
  ControlMaster (`-f -N`, `ConnectTimeout=10`, `PreferredAuthentications=publickey`, so
  no password prompt follows a refused key), where ssh asks its own question; every
  later connection of the run puts `ControlMaster=no`, that `ControlPath` and
  `BatchMode=yes` before devvm's other options, so it authenticates through the master and asks nothing, also under
  `timeout`, and fails at once should the master be gone (without BatchMode it would wait
  for an answer it cannot get until its limit; checked with ssh 10.0, review). The
  socket lies in a folder from `mktemp -d` (mode 700) in `/tmp`, not `TMPDIR`, which can
  be too long for a socket's path or root's under sudo (review); an EXIT trap closes the
  master (`ssh -O exit`) and removes the folder, and `ControlPersist=900` ends a master
  left idle when devvm was killed before its trap.
  While it is open, any process of the user may use it without the passphrase: accepted
  for the setup ("like breaking into a prison instead of out of it"). The pinned options
  (no agent, no X11, no local command) hold on the master and on each connection through
  it. Not answered, or wrong three times: "Nothing was sent". Without a terminal, such a
  key stops `setup-dev` before anything is sent, with "load
  the key first (ssh-add KEY)", the key by its path; without a private key beside the
  public one, the probe's own message says where ssh looks; no answer after three tries
  stops it as well, with the last error. At the
  owner's first rollout, 2026-12-09, the question never showed, and the unpacking ended
  silently after 300 s. Not `timeout --foreground`, which shows the question but signals
  ssh alone: a ProxyCommand left behind kept the step open past its limit (review). Each
  step says what it does before it starts (fetching, sending, copying the parameters,
  running); no hint of devvm's that names `claude`; the status
  of the remote command is `setup-dev`'s.
- I8: no git identity, no token but I4's, nothing of `guest/setup-dev.sh`.

## Machines in containers (F16)

The decisions are numbered as in Werkstatt's change `containers` (`design.md` there),
which gives each its source; the principal's words are rounds 136 and 137 of Werkstatt's
decision record.

- **Backend** (decision 1): `create --backend B`, else `DEVVM_BACKEND`, libvirt by
  default. `create --from` records it in the stored definition's `source` (`backend=`),
  from the option or `DEVVM_BACKEND` as start-up read it, so that a remote's `.devvm/`
  does not choose where its machine runs.
- **Lookup** (decision 2): at start-up, with the mark, devvm asks Podman, Docker and
  libvirt for the name (`machine_find`); a name held twice stops devvm. Only containers
  with the label `devvm.machine=1` count. A tool that is not installed (exit 127) is
  skipped. Which tools answer is asked once at start-up (`container_tools_probe`): one that
  does not answer then is left out for the whole run and named under `ls`, so that no later
  lookup finds a machine whose mark start-up did not read; one that answered then and fails
  later stops devvm, outside `ls` (Werkstatt's review 1 of the change, finding 1: a failure
  once had let `ssh -A` reach an agent container). Where libvirt's
  prerequisites are missing but Podman or Docker is installed, devvm goes on without
  libvirt (`LIBVIRT_OFF`), and `create --backend libvirt` prints libvirt's hint.
  libvirt is asked once at start-up too (`libvirt_probe`, `virsh -c URI list` with the
  URI of the mark's read): one that does not answer is left out for the run as a tool is
  (`LIBVIRT_OFF` with `LIBVIRT_SILENT`, its words), so its VMs are not seen and no later
  call finds one whose mark start-up did not read; a libvirt that answers and then fails
  to give a mark still stops devvm (decision 8d) (the hallway test of 2026-12-12, bug 2:
  an unreachable libvirt had stopped every command, those on containers included).
  A machine that libvirt's silence hides may be an agent machine whose mark could not be
  read: where libvirt did not answer and the machine is not seen, a machine named without
  a project file (`-n`, the environment, `devvm use`) reads no current folder's `.devvm/`,
  no `commands.sh` is read, and a project command (also a project's `test`) stops with
  libvirt's words (`PROJECT_CMDS_WITHHELD`) (Werkstatt's review 4 of the change, finding 4:
  before the probe, such a libvirt stopped devvm at the mark).
  `ls` and the "No VM" of `require_vm` name each backend left out and its words
  (`backends_unseen`; bug 7); `ls` then prints no "No VM ... for this checkout yet", as
  libvirt may hold it (review 4, finding 3). `create` refuses while a backend that is not left out on
  purpose did not answer at start-up, as the name may be taken there; it names the tool's
  words, the remedy (for Docker by the user's groups: join `docker`, log in again, or
  the daemon itself; bug 6) and `DEVVM_CONTAINER_TOOLS` (bug 1; the lean of Werkstatt's
  item 98, after review 2's finding 4a had been answered with a note). That setting
  (default `podman docker`, from `site.env` or the environment, read before a project's
  file) names the container tools devvm asks; one left out is neither asked nor listed
  (`ls` says so), and `create --backend` of it refuses. libvirt cannot be left out by it:
  a host without libvirt's prerequisites already goes on without it. Not covered (review
  3 of the change, M1, accepted for now as a question for the principal): where libvirt
  is installed but the user is not in the group `libvirt`, libvirt counts as missing, so
  `create` of a container does not check its names and can take a VM's name; the next
  command on it then stops with both places named. Refusing there would stop every
  container create on such a host, with no setting to leave libvirt out.
- **ls:** a name held by two backends (made by hand) is marked on each of its rows.
- **Address** (decision 3): Podman publishes sshd's port 22 on `127.0.0.1` with a port it
  picks, read with `podman port` at every connection. Docker publishes nothing: its DOCKER
  chain accepts traffic to a published port from every interface that routes to the
  bridge, whatever the bound address (review 1 of Werkstatt's change, finding 2); each
  Docker machine gets a network `devvm-NAME` of its own (`enable_icc=false`, label
  `devvm.machine=1`), and devvm connects to the container's address there, port 22 (the
  principal, 2026-12-12, item 90: "yes, go with your lean"). What reaches it (Werkstatt's
  review 2 of the change, finding 1, and the probe of phase 4, Docker 26.1.5 and 29.10.2,
  libvirt 11.3 with its iptables backend): the host and so rootless Podman's containers;
  libvirt's VMs on a NAT network with Docker 26 (libvirt's `LIBVIRT_FWO` accepts them),
  not with Docker 29; the LAN only where the FORWARD policy is not DROP; not other Docker
  containers. A Docker machine reaches libvirt VMs' ports. Before a Docker create,
  `docker_forward_check` reads the FORWARD policy (`iptables -S FORWARD`, which needs
  root) and warns when it is not DROP, or says how to check when it cannot read it; a
  warning, not a refusal (the main session's brief of phase 4). Whether Docker machines
  may run beside agent machines on one host is open for the principal. `destroy` and a
  failed `create` remove the network. `vm_ssh` and `vm_git` add `-p PORT`. Not `exec`,
  which would bypass sshd and its checks.
- **No systemd** (round 137, items 366 and 367): `tini` is PID 1 and runs `devvm-start`,
  which runs `cloud-init init --local` and `init` before sshd and the config and final
  stages beside it, then `exec sshd -D`; later starts run sshd only. `tini` comes from the
  image, not from the tools' `--init`: Podman's needs `catatonit` on the host (probe
  P-B7). No added capability. The generated `setup.sh` mounts nothing and runs no
  `systemctl`; volume folders are given to the user (`own_vol`).
- **Image** (decision 5): `container/Containerfile` on the base the SPEC names: the key
  `oci` of a short name in `images` (the distribution's own image: `docker.io/library/`
  `debian` and `ubuntu`, `docker.io/rockylinux/rockylinux`), or an OCI reference given
  as SPEC; a URL is refused for a container (`container_image_entry`). Tagged
  `localhost/devvm-<name>:<first 12 of the sha256 of Containerfile, devvm-start and the
  base>` (`devvm-oci` for a reference), labelled `devvm.image=1`, built with the
  backend's tool when missing. The family comes from the table, for a reference from the
  built image's `/etc/os-release` (Debian, Ubuntu or el, else refused). The Containerfile
  takes apt-get or dnf; the init is tini (Debian, Ubuntu; Rocky 9 from EPEL) or catatonit
  (Rocky 10, whose repositories and EPEL 10 have no tini; looked up in the images,
  2026-12-12), linked as `/usr/local/sbin/devvm-init`. The image's cloud-init is told
  `network: {config: disabled}` and `apt: {preserve_sources_list: true}`, and gets
  `lsb-release` on apt-get's images: Ubuntu's cloud-init otherwise wrote netplan units
  under `/run/systemd/system`, after which `cloud-init status --wait` waited for
  systemctl without end (22.04), rewrote apt's sources with the release `UNAVAILABLE`
  (22.04), or warned without `lsb_release`, which `wait` counts as an error (24.04,
  26.04); Rocky 9's `curl-minimal` is replaced by `curl`, which `DEVVM_PACKAGES` names
  (the trials of phase 4). `devvm-start` writes `/run/cloud-init/.skip-network` between
  the init stages: Ubuntu 26.04's cloud-init otherwise waits for the network with
  `systemctl start systemd-networkd-wait-online.service`.
- **Seed** (decision 6): user-data without `hostname:` and with `preserve_hostname: true`
  (cloud-init cannot set a container's hostname and reports it as an error otherwise),
  meta-data without `local-hostname`, a first `bootcmd` that removes the user Podman
  writes into `/etc/passwd` for `--userns=keep-id` (`podman create` has no
  `--passwd=false`), found by the user's uid and home `/`, since it carries the host's
  login name [GPU runbook on the principal's host, 2026-12-14: host user `weber`, cloud-init's
  `useradd dev --uid` failed "UID is not unique", sshd "Invalid user dev"]; copied with `podman/docker cp` into the created container, then
  started; `devvm-start` deletes `user-data` (it holds the private host key) after the init
  stages.
- **Run options:** `--hostname NAME`, `--cpus`, `--memory NNNm`, labels `devvm.machine`,
  `devvm.agent`, `devvm.gpu`, `devvm.workspace.host/guest`, `devvm.volumes`; Podman adds
  `-p 127.0.0.1::22 --userns=keep-id --user 0:0`, Docker `--network devvm-NAME`. Mounts
  as `-v`; volumes as named volumes `NAME-VOLUME`. A path with `:` or `,` is refused for a
  container: `-v` splits at `:`, and a target ending in `:U` would be Podman's option that
  chowns the source (review 1, finding 5; refusing was chosen over `--mount`, as no case
  has such a path). The refusal comes before the size is shown and names the way on:
  `DEVVM_SHARE_WORKSPACE=0` for the checkout, the entry of `DEVVM_MOUNTS` otherwise
  (hallway test of 2026-12-12).
- **Writable shared folders with Docker** (N10): unless `docker info` lists the security
  option `name=rootless` or `name=userns`, a writable bind mount is refused before the
  size is shown, naming the reason and the way on (`DEVVM_SHARE_WORKSPACE=0` and `devvm
  cp` for the checkout, `readonly` for an entry of `DEVVM_MOUNTS`, `--backend podman`);
  a read-only one is shared. Docker has no per-container user namespace: `userns-remap`
  is a setting of the daemon, which devvm does not change, and `--userns=host` only
  turns it off (Docker's docs, "Isolate containers with a user namespace", read
  2026-12-15). `start` warns about a Docker machine with a writable bind mount (made
  before N10), with re-creating as the way out, and starts it; `status` flags it
  (`Unsafe:`) [the principal, 2026-12-15: "168 warn"].
  Rootless Podman needs nothing more: with `--userns=keep-id` root of the machine is
  the first subordinate id of the user (probe of 2026-12-15). Podman whose `podman info
  --format '{{.Host.Security.Rootless}}'` is not `true` (devvm run as root) is treated
  as Docker, with "rootless Podman (devvm as your user, not as root)" as the way on
  (review of the branch, M1). Where `docker info` or `podman info` fails, create refuses
  and start and status say that devvm could not ask the tool (review, L4).
  Docker makes the submounts of a read-only folder read-only only as a best effort, and
  only on Linux 5.12 or later (Docker's docs, "Bind mounts", read 2026-12-15); `-v`
  cannot set `bind-recursive`, so devvm says so in the README instead (review, L3).
- **Interrupted create** (hallway test of 2026-12-12): until the container's first start,
  Ctrl-C (INT, TERM, HUP) runs create's clean-up, which removes the container and the
  Docker network; after it, the machine provisions on by itself, and create says so with
  `wait` and `destroy` as the ways on.
- **status:** the heading is `Machine:` for a container (`VM:` stays for a VM, as
  scripts may read it); `-v` adds a summary of the tool's `inspect` (id, times, labels,
  mounts, networks) and the command for the whole, instead of its JSON.
- **Start** (review 1, finding 3): `devvm-start` runs the init stages until the host key
  is installed and the config and final stages until they have ended, at each start; a
  stop half-way is said in cloud-init's output log, and cloud-init does not repeat the
  module that had begun. Without a host key it ends with a message, which `start` and
  `wait` show from the tool's logs. Under sudo, the seed is written as the user, whose
  tool copies it (finding 4).
- **Image base** (review 1, finding 7): taken by its tag, not pinned; the README says how
  to rebuild on a newer base. `curl` and `xz-utils` are in the image, as in Debian's
  cloud image, for `setup-dev`.
- **Agent machines with the GPU:** `create --from … --backend podman|docker --gpu` checks
  the GPU's prerequisite (as `create --gpu` does) before anything is fetched, and records
  `gpu=1` in the stored definition's `source`; the create of that definition gives the
  machine the GPU. With libvirt it is refused before the fetch. [the principal, 2026-12-14
  (Werkstatt's items 111, 115, 116): "111 yes!", "115 yes, 116 yes", after the GPU
  runbook passed on their host]
- **Commands** (decisions 9, 10): `status` shows backend, image, kind, state, address,
  cores and memory, GPU, workspace; `-v` adds the tool's `inspect`. `start`, `stop` use the
  tool (stop: SIGTERM through tini, the tool's 10 s). `destroy` removes the container, its
  volumes, `known_hosts`, an agent machine's host key and a stored definition.
  `snapshot`, `reset`, `save` and `test` without `--no-reset` are refused in one line that
  names the machine, its backend and what to do instead.
- **GPU** (decision 12): Docker `--gpus all` after `docker info` lists the runtime
  `nvidia`; Podman `--device nvidia.com/gpu=all` after `nvidia-ctk cdi list` names it.
  Refused for libvirt.

## Privileges

- `setup` makes the pool searchable by others (`o+x`) and walks the folders above it
  from `/`: the first one others cannot search (a home folder of mode 0700) is named in
  a warning, with the two ways out (`chmod o+x` on it, or a pool outside the home
  folder); without that, qemu fails at the first `create` with a permission error.
  [uellue-bot/devvm#10, trial of 2026-12-01] `create` on `qemu:///system` makes the same
  walk, the pool included, after the size and before the network and the base image's
  download, and stops with the same lines; a folder with an ACL (`ls -ld` shows a `+`)
  is not judged, as virt-manager grants the QEMU user search that way.
  [uellue-bot/devvm#27, point 2: `setup` warned, `create` downloaded 325 MB, then failed]
- `create` (each backend) checks that the user can write to and search the pool before
  its first write there, the create lock, and otherwise stops naming `DEVVM_POOL_DIR`,
  where it is set, and `sudo chown USER POOL` (`sudo install -d -o USER POOL` for a pool
  it cannot make); `setup` checks the same. [uellue-bot/devvm#35]
- Without root, the user must be in the `libvirt` group; otherwise devvm prints how to
  join it (or to log in again if the group was added after login). Usage text needs no
  group.
- Before the group, devvm looks for the packages of the README's prerequisites in the
  system's folders (`virsh`, `virt-install`, `qemu-img`, and the group `libvirt` that
  `libvirt-daemon-system` makes). When one is missing, it names the install first, with
  the README's `apt install` line, and the group only after it, as the next step;
  without `site.env`, `devvm setup` comes last. This also holds under root, which needs
  the packages but not the group. [uellue-bot/devvm#17, field test of 2026-12-07:
  `usermod: group 'libvirt' does not exist` after devvm named the group first] The line
  names `qemu-utils`, which holds `qemu-img` and is only a Recommends of
  `qemu-system-x86`. [review of the field-test fixes, 2026-12-07]
- `setup` checks the packages before its first question and stops without them (the
  default pool's parent comes with libvirt), except on a host with Podman or Docker, where
  it says they are needed only for VMs and goes on: every command needs `site.env`, a
  machine in a container no libvirt [Werkstatt's change `containers`, rebase onto
  `distros`, 2026-12-12]. There it offers the pool `~/.local/state/devvm` (outside
  libvirt's folders, which do not exist there; the XDG folder for state, an agent's
  proposal) and says nothing of QEMU's user, SELinux's label, libvirt's daemon or the
  group `libvirt` [Werkstatt's review 4 of the change, finding 2]. Where virsh cannot reach libvirt's socket
  ("Failed to connect socket" with "No such file or directory" or "Connection
  refused"), `setup`, `ls` and every command on a VM say that libvirt is installed but
  not running and print the command that starts it: `sudo systemctl start
  virtqemud.socket virtnetworkd.socket virtstoraged.socket` on Rocky (its install enables
  them for the next boot only), `sudo systemctl start libvirtd` on Debian and Ubuntu.
  `ls` asks libvirt before it prints its header and fails when libvirt does not answer.
  [hallway test of Werkstatt's change `distros`, 2026-12-12, bugs 4 and 5] Where libvirt
  did not answer the probe at start-up (`libvirt_probe`, see the container backends), the
  same test of its words (`libvirt_not_running`) sets `LIBVIRT_DOWN`, and every message
  that says so (`ls`, "No VM", `create`) ends with the same command (`libvirt_down_hint`);
  `ls` lists the machines of the backends that answered and then fails too: one probe,
  one hint. [Werkstatt's change `containers`, rebase onto `distros`, 2026-12-12]
- devvm's metadata of a VM (the shared checkout) is read as empty where libvirt says
  "metadata not found" (libvirt 10.0 of Ubuntu 24.04; 11.3 prints an empty line); any
  other failure to read it stops the command with libvirt's words. [the same test, bug 2:
  `status`, `push` and `fetch` stopped with exit 1 and no message]
- The host's family comes from `/etc/os-release` (`ID`, `ID_LIKE`): the install line is
  apt on Debian and Ubuntu (without `virtiofsd` on Ubuntu 22.04, which has no such
  package), `sudo dnf install qemu-kvm qemu-img libvirt virt-install virtiofsd` on
  Rocky, and Debian's marked "on Debian" on another family. `setup` names the user QEMU
  runs as (`libvirt-qemu`, on Rocky `qemu`), and with SELinux enforcing and a pool
  outside `/var/lib/libvirt/images` the `semanage fcontext … virt_image_t` and
  `restorecon` lines. [Werkstatt's change `distros`, decision 12; round 136, item 361]
- Under `sudo`, only libvirt runs as root; files, downloads, git and SSH run as
  `SUDO_USER` (`as_user`).
- `PATH` is reset to the system directories: `virt-install` needs the system Python
  (conda environments on `PATH` broke it).

## CLI conventions

From the hallway test [HT, 00393ca]: commands without arguments refuse any;
`-h/--help/help` print the usage on stdout with exit 0; an unknown command prints the
usage, then the error, exit 1; one message for a missing VM (`require_vm`); `stop` and
`start` wait (until off, until SSH answers); `status` is a short summary, `-v` adds
`virsh dominfo`; confirmations (`destroy`, `reset` and `test` with unpushed work) fail without a terminal
and say how to skip them (`-y`). [a15003f]

From the hallway test of 2026-11-07 (a first user following only the output): a
message that names a missing file says how to create it (`test` without
`.devvm/config.env`: run `init`); `ls` says when this checkout has no VM yet and
names `create`; `start` on a running VM says "already running"; the help lists
`setup-dev` with the commands for all VMs. [owner, 2026-11-07]

From the trial of 2026-12-01 [uellue-bot/devvm#10]: a hint that names a command for the
VM spells `-n NAME` when the name came from `-n` or the environment (`create`'s,
`next_steps`' and `setup-dev`'s), because the VM of the checkout is another one then.
A rejected `push` (also the one inside `test`) adds a line that names `fetch`, and one
that names `push --force` [modama-rdm/devvm#21]; `fetch`
looks for the checkout in the VM first and says there is none yet, with `push` as the
way to make it, instead of git's "does not appear to be a git repository".

## Install and update

`install.sh` links `devvm` into `~/.local/bin`, from the clone it runs in or from a
fresh clone in `~/.local/share/devvm`; it never replaces a non-symlink. `devvm update`
is `git pull --ff-only` in the clone, `devvm version` is `git describe`. On a clone
checked out at a tag or commit (the README's way to a fixed version) both skip the pull,
which has no branch to follow, and succeed. [uellue-bot/devvm#10, trial of 2026-12-01]
`devvm --version` prints the commit of the clone, its committer date, and whether it is
a release as `werkstatt-update --status` judges it (HEAD the tip of `stable` of `origin`
or an ancestor of it) or a candidate, from local refs only: `refs/werkstatt-update/release`
(the release `werkstatt-update` took last), else `refs/remotes/origin/stable`; without
either, "not known". No network, and no libvirt or site settings needed. `devvm version`
stays `git describe`. [uellue-bot/devvm#16, asked for by the principal during the field
test of 2026-12-07]
The command is named for what it does, not for its language (`devvm`, not
`devvm.sh`). [c071b47]

## Tests and CI

- `tests/run.sh [private|lint|unit|e2e|all|FILE]`; default private, lint and unit, the
  check before each push; `all` is the whole check, after a larger change and before a
  hand-over. Each test function runs in a subshell with a fresh `HOME`, site settings,
  key and repository; exit 77 skips. The unit files run at once, four tests of each at a
  time (`TESTS_JOBS`), reported in order; the e2e tests share the machine's VMs and run
  one at a time; `lint.sh` runs one `shellcheck` per file in parallel (the default run:
  118 s down to 20 s on 16 processors); a file that ends without a result counts as
  failed; an interrupted unit run prints what it has and removes its own temporary
  folders. [owner, 2026-12-09] `run_tests` must be the last line of
  a test file (`lint.sh` checks it): once it sat in the middle and the tests after it
  never ran. [00393ca]
- `private`: `tools/check_private_data.py`, a copy of Werkstatt's, on the tracked files;
  `.githooks/pre-push` runs it on the commits a push publishes, then `tests/run.sh`,
  without git's own variables (GIT_DIR of a linked worktree would let the tests' git
  commands change the repository). Active after `git config core.hooksPath .githooks`.
  The unit tests' made-up VM address is from the documentation range (RFC 5737), not a
  private one; two older commits still hold a private one, so a push that the check
  reads from the first commit (to a remote this clone has no branches of, or to a URL) is
  refused; to be fixed in Werkstatt's check first (uellue-bot/werkstatt#86). [owner,
  2026-12-09]
- Unit tests source `devvm` and stub libvirt and SSH. The e2e test creates a small real
  VM of a throw-away project and goes through the lifecycle, including `setup-dev`.
- CI (GitHub Actions), on pull requests and by hand, not on pushes [owner, 2026-12-09]:
  lint and unit on ubuntu-24.04; e2e on ubuntu-26.04 with KVM
  (24.04's virtiofsd and QEMU cannot snapshot a VM with a share), where
  `DEVVM_E2E_REQUIRED=1` turns skips into failures [6837c1e, f1ba365]. Actions are
  pinned to major tags (`actions/checkout@v7`), not commit SHAs. Try the workflow
  locally with `act`; it runs as root, so also run the unit tests as a non-root user
  outside the `libvirt` group, as on the GitHub runner. [1fa963e, de906d8]
- devvm is developed in its own VM: `.devvm/provision.sh` adds libvirt, moves the
  nested default network to a free `192.168.N.0/24`, creates a key and a small-VM
  `site.env`, and links `devvm` from the shared checkout. [9671719]

## Open questions

Things the sources do not settle; the answers belong here once decided.

1. `test --no-reset` on an unshared VM: the owner accepted the hallway lean "skip the
   push unless asked", but the code and README still push, because the VM would
   otherwise run stale code. Which holds? [HT, S]
2. `reset` to a snapshot taken while the VM was off ends with a running VM, and a
   failure to set the clock is only a warning. Intended? [HT] Answered by the hallway
   test of 2026-12-12 (bug 3): such a reset boots the VM, waits for SSH and sets no
   clock; see "Snapshots and reset".
3. Should `create` check that `git status` works in the VM, as #8 suggests?
4. Help per command (`devvm snapshot --help` prints the whole usage) was deferred
   ("scoped help later"). [S]
5. Should the kaizen plugin in `setup-dev` have an opt-out? Offered, not decided. [S]
   Decided 2026-11-06 for kaizen and its companions: no opt-out until someone asks for
   one; see "setup-dev and the Claude Code token". Someone asked (modama-rdm/devvm#16):
   every part can be left out with `--parts` since uellue-bot/devvm#39.
6. What `reset` does not look at: repositories
   deeper than `~/*/.git`, files outside repositories, and a remote-tracking ref that is
   stale in the VM (a commit pushed from the VM counts as pushed). Nobody has hit these;
   uellue-bot/devvm#6 names "the tools installed since, and the Claude Code setup" as lost
   too, which the fixed line says. [uellue-bot/devvm#6]
7. `create --from` (uellue-bot/devvm#3), open and on a lean:
   - d3-b: the option names `--from`, `--commit`, `--work`, `--branch`,
     `--trust-unread-definition`.
   - d3-c: the owner's words were "this folder / remote". Is the question also asked for
     the `.devvm/` of a checkout? Lean: not now; it would change every command for every
     user. Until then a checkout's `.devvm/` runs unasked (N9).
   - The question is a trial; whether it holds is the trial's finding.
   - Not solved: a VM keeps the definition it was made with; a definition on a branch
     can be used with `--commit`, and the question shows it.
   - The bot's fork as a remote is warned about, not refused; the owner on 2026-12-03:
     "Warn, say what is what, but no refusal. Especially for testing this will be
     legitimate."
8. `cp`: a relative link whose target lies outside the folder the copy is unpacked into.
   Decided 2026-12-03 by the owner's rule for this command, "follow docker": refused, as
   Docker 26.1.5 refuses it; see "cp".
9. `cp`: the stream out of a VM has no bound in size or time; a VM can fill the disk
   that holds the destination. Is a bound wanted, and which?
10. `cp`: uellue-bot/devvm#5 asks for a note on `sshfs` in the README; left out, because
    nobody has tried it.
11. Containers (F16), on a lean: `test` on a container is refused without `--no-reset`
    (Werkstatt's question Q2); `--gpu` takes all GPUs, none by index until a host has two;
    a tool that is installed but does not answer at start-up is left out for the run, not
    a stop, so that a host with Docker and a user outside the group docker keeps using its
    VMs (a lean; within one run the answer holds, see "Lookup"). A second long-running service in a container would need a
    supervisor; the principal named supervisord as the option then (round 137).
12. Shared folders served as the user (uellue-bot/devvm#40), not tried: Rocky 9 and 10
    (whether SELinux lets QEMU, `svirt_t`, connect to a socket the user made in the
    pool); Ubuntu 26.04's virtiofsd version (if below 1.13, its hosts keep the warning);
    a logout with and without linger while a VM runs; hosts that restrict unprivileged
    user namespaces (Ubuntu's `kernel.apparmor_restrict_unprivileged_userns`), where
    virtiofsd's default sandbox may not start. Decided: AppArmor's "Permission denied"
    on Ubuntu 26.04 is met with a host rule that devvm names (see "AppArmor" above;
    268, 274). Decided: the sockets lie in the pool,
    not in `/run/user/UID`, whose ACL gave every QEMU search on the user's runtime
    directory, and with it on what others may open there (the session bus socket,
    systemd's unit files of transient scopes, on a desktop PipeWire's socket) [the
    principal on #40, 2026-12-16, 247: "Yes, before handover please! This sounds
    sensible to keep them together."]; `setfacl` stays a prerequisite of every libvirt
    command [248: "keep, good to have in any case and a core system package"].
13. Shared folders, the repair of a VM's snapshots: a snapshot deleted with plain
    `virsh` while `<pool>/<VM>.snapshots-before/list` is there is defined again at the
    next `start` (its disk data is gone). Telling it apart from one the repair removed
    needs a record of the removals, which a folder of an earlier devvm of this branch
    lacks; left as it is for now (sixth double review). Wanted?
14. `DEVVM_SSH_EXTRA_PUBKEYS_FILE` (modama-rdm/devvm#24), on a lean: `status` does not show the
    further keys (it would need a record of them per machine); `create` lists them. An
    agent machine gets them too, as it gets `DEVVM_SSH_PUBKEY_FILE`'s key: the setting is
    the site's own. Lines with `authorized_keys` options are refused rather than passed on.
