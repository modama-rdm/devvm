# Fact-check findings and what became of them (step 8)

Two blind checkers (`factcheck-1.md`, Opus; `factcheck-2.md`, Fable) checked `README.md` at 6652153. The session checked each finding against the source named before applying it. Line numbers are those of 6652153.

| Finding | Checker | Checked against | What became of it |
|---|---|---|---|
| Size question is `[Y/n]`, not "anything but `y`" (152, 1180) | both | `devvm` `create_size` (`case $answer in ""\|y\|Y\|yes`) | Applied in both places. Already wrong in the old README. |
| `create` asks before it prints the shares (146, 150-152, 291) | both | `devvm` `cmd_create`: `create_size` before `plan_mounts`/`print_shares` | Applied to the text. Whether the person should see the shares before answering is a question for the code: open item for the principal. |
| "16 GiB" where the output says 16384 MB | 2 | `defaults.env`, size output | Applied (16384 MB). |
| `defaults.env` "each with a comment" | 1 | `defaults.env:11-13` (size lines have none) | Applied: "most with a comment". |
| Agent forwarding opt-in missing in the opening and line 578 | both | `devvm` `cmd_ssh` (`DEVVM_SSH_FORWARD_AGENT`) | Applied in both places. |
| Setuid limitation missing from the opening's risk paragraph | 1 | README "Shared folders", requirements N10, `devvm` warnings | Applied: one clause, pointing to "Shared folders". |
| "shares nothing" for a VM without a shared checkout | 1 | README "Without a shared checkout" | Applied: "shares no folder unless `DEVVM_MOUNTS` names one". |
| Containers: "the same commands" | 1 | `devvm --help`, `cmd_reset` | Applied: "most of the same commands, without snapshots". |
| `setup-dev` PATH line only with `claude` or `openspec` | both | `guest/setup-dev.sh:53` | Applied in both places. |
| CI description incomplete | 1 | `.github/workflows/tests.yml` (jobs `lint-unit`, `unit-hosts`, e2e matrix, `workflow_dispatch`) | Applied. |
| `snapshot -u` also creates | 1 | `devvm --help` ("creates it if missing") | Applied. |
| `setup` on stdin: end of input at the agent question stops | 2 | `devvm` `setup` (`setup_ask ... eof`) | Applied. |
| `shellcheck` not optional | 2 | `tests/lint.sh:5` | Applied. |
| `test --no-reset` does not refuse a missing share | 2 | `devvm` `cmd_test` | Applied: "(through its reset)". |
| Enrolment script checked after the fetch | 2 | `devvm` `cmd_setup_dev` | Applied. |
| Token hint only where `DEVVM_CLAUDE_TOKEN_FILE` is set | 2 | `devvm` `cmd_setup_dev` | Applied. |
| `cp` refuses `~` | 2 | `devvm` `cmd_cp` | Applied. |
| GPU example for an agent machine lacks `--agent` | 2 | `devvm` (`kind` from `--agent` or `DEVVM_AGENT_DEFAULT`) | Applied. |
| "Upgrading" steps read as if devvm did them; "checked out in the VM as usual" | 2 | `devvm` (no `modama-devvm`), `cmd_push` | Applied: the old imperatives back; "a `git switch` in the VM checks one out". |
| Agent installs "without waiting for a person" | 2 | `cloud-init` (passwordless sudo); Claude Code's own permission setting is not touched | Applied: "can install … without a password or a person with root rights". |
| "See Agent machines for what this means" leads nowhere | 2 | README "Agent machines" | Applied: "An agent machine made with Podman reaches the same." |
| `see "reset"` names no heading | 2 | README headings | Applied: `see "Usage"`. |
| Rocky 9 containers may get catatonit, not tini | 1 (could not check) | `container/Containerfile` tries `dnf install catatonit` first; its comment says Rocky 9 has tini from EPEL | Not applied: needs the Rocky 9 image or the network. Open item. |

Anchors checked by script after the edits: none broken. Checks the checkers could not make: behaviour with real VMs and containers, Werkstatt's commands, external links, Claude Code's own behaviour.

The passages true but possibly irrelevant (8 from checker 1, 16 from checker 2, overlapping) went to the stand-in for the drops: `standin-drops.md`.

## Drops `[stand-in]`

The stand-in for the principal decided on 19 passages (`standin-drops.md`): 3 dropped (`werkstatt create` with its own terminal; why `start` and `reset` refuse without the folder; the `HOME` and exported-function cases), 11 shortened with the wording given there, 5 kept (the `werkstatt-claude` hint, the `commands.sh` limit, Docker's address pools, the variables no longer read, the section on upgrading from the modama version). All applied as decided; the lock files moved from "For an agent machine" to the pool paragraph under "Configuration", as the stand-in said. What was dropped is still true and stays in `design/spec.md`.
