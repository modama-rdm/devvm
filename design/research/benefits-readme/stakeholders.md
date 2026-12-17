# Stakeholders of devvm's README

devvm has no stakeholder record (`design/stakeholders.md`). This list is written from the table "Users and use scenarios" of `design/requirements.md` (each row with its source there), from Werkstatt's stakeholder record (`uellue/werkstatt`, `design/stakeholders.md`) and from the README. **Every entry is assumed**: no person confirmed it; the principal should confirm or correct it.

## Developer (assumed)

Who: works on a project with Docker Compose services, system-wide installs or kernel settings; several branches in parallel, each in a git worktree with a VM of its own; edits on the host, runs services and tests in the VM. Source: requirements.md, users table (README, 1b229a0); Demand.
Wants: what a devcontainer gives, without Docker's group making them root on the host and without the work's mess on the host; VMs that are cheap to make, reset and remove.
Knows: git, Docker, Linux; libvirt perhaps not.
Has: a Linux workstation with KVM.

## Developer with a coding agent (assumed)

Who: runs Claude Code in the VM with `sudo` and Docker, reviews its commits in the worktree on the host and pushes upstream from there. Source: requirements.md (README, be74a09, #1).
Wants: to let the agent do anything inside, and to keep its mistakes off the host and their credentials out of its reach.
Fears: an agent that deletes, pushes or leaks with their own keys.

## Test runner: human, script or CI (assumed)

Who: runs the project's tests from a known VM state and uses the exit status. Source: requirements.md (5baa2a1).
Wants: the same start state every run, one command, an exit code.

## Tester of a fixed commit (assumed)

Who: keeps a VM that shares nothing with the host and gets commits by push. Source: requirements.md (README, c3df199).

## Developer with a long-lived VM (assumed)

Who: keeps one VM for weeks or months across many branches of one checkout, under a name of its own. Source: requirements.md (user, 2026-11-04; a colleague read "disposable" and "one per branch" as short-lived, F1).
Wants: to keep installed tools, containers and the Claude login across branches; to be told the VM can live long.

## The principal running agent machines (assumed)

Who: makes agent machines from a Git remote, with no checkout on the workstation, for agents that push by themselves (through Werkstatt or alone). Source: requirements.md ("Agent that pushes by itself", uellue-bot/devvm#3); Werkstatt's README and its "colleague enrolling an agent account" (who "has used devvm (`devvm create`, `setup-dev`, `ssh`)").
Wants: a machine that holds nothing of theirs; a definition they read before it runs; the agent's own Claude token per machine.

## Host owner (assumed)

Who: shares a workstation or server among projects and people; limits the size of VMs. Source: requirements.md (00393ca).

## devvm developer (assumed)

Who: a maintainer or contributor (the repository is co-maintained); develops and tests devvm inside a devvm VM with nested VMs. Source: requirements.md (9671719, #1).
Wants: the tests, the hooks and CI explained in one place.

## First visitor (assumed, added for a public text as the skill says)

Who: lands on the GitHub page from a search, a link in Werkstatt's README, or a colleague; has not decided to read on. Knows devcontainers, Vagrant or plain `virsh` perhaps.
Wants: in the first screen, what devvm is, how it differs from a devcontainer, and whether it is safe to let an agent loose in it.

## Remarks of the stand-in `[stand-in]`

The list is right enough to write the README from. Suggested: call the agent-machine stakeholder "a person running agent machines"; the long-lived VM is a way the developer works, not a separate reader (keep the point that a VM may live for months); first visitors often arrive from Werkstatt's README at `#prerequisites`. Not applied to the entries above; for the principal to decide.
