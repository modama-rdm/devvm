# Blind grading of the two README drafts (step 7) `[stand-in]`

`[stand-in]` The principal was not available. A fresh sub-agent graded the drafts in their place. It had not seen who wrote which draft and did not look it up. It read the current `README.md`, `pressure-points.md`, `variant-1.md`, `variant-2.md`, `variants-tone-check.md` and the principal's earlier words about READMEs. Everything below is the stand-in's judgement, to be confirmed or overruled by the principal.

## Grades `[stand-in]`

1 = unusable, 5 = publish after small fixes.

| | variant 1 | variant 2 |
|---|---|---|
| Opening (first screen) | 4 | 3 |
| Language and tone | 3 | 4 |
| Pressure points | 5 | 3 |
| Show, don't tell | 4 | 3 |
| Completeness against the current README | 4 | 5 |
| Overall | 4 | 3 |

### Variant 1 `[stand-in]`

- **Opening, 4.** The first paragraph says what devvm is and what it gains over a devcontainer. A command block follows right away, so the reader sees the four commands before reading any more claims. Then three short paragraphs: the shared checkout, the agent with `sudo` and no host credentials, and the one big risk paired with its two ways out. That pairing is what the principal asked for ("a bit of fear only for big obvious risks, paired with how the project avoids it"). The "Further:" list at the end works as a map. Two flaws: the block shows `devvm test` before the reader learns that it needs `DEVVM_TEST_COMMAND`, and "What the VM does not protect is said where it applies." is a sentence about the README, not about devvm.
- **Language, 3.** It describes devvm rather than addressing the reader, but it does so by putting "the user" everywhere (25 times) and by passive constructions that read as translated: "`git worktree prune` is to be avoided in the VM", "what changed in these files is to be read before anything runs on the host", "the line is to be changed to `no`", "So a folder that an earlier copy filled is worth a look before a path through it is typed", "does not belong into a folder". It is matter-of-fact, but not yet smooth.
- **Pressure points, 5.** All fourteen are on the first screen or one link away, spread over several paragraphs instead of packed into one. S136 (pushes go from the host) is paired with the shared-checkout risk and with the unshared VM and the agent machine, as the stand-in's earlier check asked. "so a coding agent such as Claude Code installs a system package in the middle of a task without waiting for a person, and what it breaks is the VM, which `devvm reset` brings back" makes the case through a fact, so the reader draws the conclusion.
- **Show, don't tell, 4.** The commands come first and carry comments that say what each one does. `reset`'s look into the VM gets its own detailed paragraph under "Usage". Nothing new to try was added beyond the current "Try it" blocks.
- **Completeness, 4.** Nothing still true is lost; it is reordered: Configuration moves to the end, SSH gets its own section, and `cp` and agent machines get subheadings. Two things still to fix: it keeps the internal source mark "(the owner, 2026-12-03)", and "planned, not built" is right but should not be the only signal.

### Variant 2 `[stand-in]`

- **Opening, 3.** "where a devcontainer stops" is a good line, and the credentials list in paragraph 2 ("no SSH keys, no forwarded SSH agent, no upstream login; a Claude Code token only on opt-in") is the most concrete in either draft. But the first paragraph tells the reader what `create` does in one long sentence instead of showing it. Paragraph 3 packs five points into four sentences. The commands come only after that. The first screen also says that an agent "can install, build and run anything inside, while what reaches upstream is reviewed and pushed from the host" without the paired risk of the writable shared checkout. That reads as a promise the body later qualifies, and it is the "marketing" feel the principal warned about.
- **Language, 4.** It reads more naturally sentence by sentence. It keeps imperatives where the current README has them ("Commit before letting an agent loose", "Put what needs them on a volume", "review them there and push upstream from the host"). That is smoother, though it addresses the reader more often. "Coming: a later devvm is to run virtiofsd itself" sounds like a roadmap promise.
- **Pressure points, 3.** All are present, but S009 (sudo without a password, no waiting for a person) is implied rather than stated on the first screen, and the S136/S232 pairing sits in the body only. The density of paragraph 3 makes them read like a list of features.
- **Show, don't tell, 3.** The command block comes late. "First steps" repeats the Claude Code block that "Development with Claude Code" shows again. It does add `devvm init` and the default size, which are useful to see.
- **Completeness, 5.** It keeps the current order and more of the current wording (about 90 % against about 85 %, measured as shared six-word runs). It also drops the internal source mark.

## Choice `[stand-in]`

**Variant 1** is to be reworked. Its structure and its handling of the pressure points are what the principal asked for. Its weakness is the language, which a rework can fix line by line. Variant 2's weakness is the opening's structure and its unpaired promise, which would need rebuilding.

## Remarks for the rework `[stand-in]`

Keep:

- **K1** The order of the first screen: the first paragraph, then the command block, then the shared checkout, then the agent with `sudo` and no credentials, then the one big risk with its two ways out, then the "Further:" list.
- **K2** "so a coding agent such as Claude Code installs a system package in the middle of a task without waiting for a person, and what it breaks is the VM, which `devvm reset` brings back": a benefit stated as a fact.
- **K3** The paired risk: "A shared checkout is the host's files: `rm -rf` in the VM acts on them, and code in the VM can change files that the host runs later, such as git hooks", followed by the two bullets (unshared VM, agent machine).
- **K4** The new subheadings in long sections ("What a shared folder lets through", "Out of a VM: checked before anything is written", "The mark") and the bulleted list of `cp`'s checks.
- **K5** "planned, not built" for the later virtiofsd, and the corrected facts (`--help` outside a repository, Ubuntu 22.04 as a host).

Change:

- **C1** Replace "the user" and the "is to be" passives with devvm or the VM as the subject, as in the principal's example ("devvm does this to achieve <benefit>"), or with a plain imperative where the text gives a step. Lines to fix include: "`git worktree prune` is to be avoided in the VM" (better: "git in the VM is set up not to prune the other worktrees …; `git worktree prune` there would remove them"), "what changed in these files is to be read before anything runs on the host", "the line is to be changed to `no` or limited to other hosts", "So a folder that an earlier copy filled is worth a look before a path through it is typed", and "does not belong into a folder that VM shares" (wrong preposition; "should not go into"). Variant 2's wording of the same passages is often the better model; take it where it fits.
- **C2** Replace "What the VM does not protect is said where it applies." with a sentence about devvm, for example: "The VM keeps the host system safe, not the files it shares:" followed by the existing example.
- **C3** In the opening's command block, either drop `devvm test` or add the line that sets `DEVVM_TEST_COMMAND`, so that the block works when copied.
- **C4** Take from variant 2: "where a devcontainer stops"; the concrete credentials list "no SSH keys, no forwarded SSH agent, no upstream login; a Claude Code token only on opt-in"; `devvm init` and the default size (8 cores, 16 GiB, 80 GB) in "First steps".
- **C5** Drop the internal source mark "(the owner, 2026-12-03)" in the SSH section and keep the decision ("that is accepted").
- **C6** "First steps" and "Usage" now show `create`, `ssh`, `ls` and `destroy` twice. Keep one full list under "Usage" and let "First steps" show only the path from a checkout to a shell.
- **C7** Keep the length about where it is. Do not add new benefit sentences in the body: the principal asked that the pressure points be struck "not in your face", and the first screen already carries them.
