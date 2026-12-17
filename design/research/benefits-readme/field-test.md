# Field test of the kaizen skill `benefits` on devvm's README

The first field test of the skill's full argumentation, run on 2026-12-17 without the principal, as they asked ("please see how far you can go without me"; ceiling "$100 per README"). The session (Claude Opus 5.5) followed `plugins/kaizen/skills/benefits/SKILL.md` of the `benefits` branch of the kaizen plugin, text id `5a3ab427`. Not reviewed by a person.

## For the principal: what to look at first

- **1** The new `README.md` (12,967 words; the old one had 11,946), above all its first screen: the opening paragraph, the command block, and the paragraph "The VM keeps the host system safe, not the files it shares."
- **2** Grade `variant-1.md` and `variant-2.md` blind yourself, before you open `variant-key.txt`. The stand-in chose variant 1 (`standin-grading.md`); your choice may differ.
- **3** Confirm or correct the stand-in's decisions: the pressure points (`pressure-points.md`, last section), the stakeholders (`stakeholders.md`, all assumed), the drops (`standin-drops.md`).
- **4** One question for the code, not the README: `create` asks `[Y/n]` about the size before it prints the shared folders (`factcheck-applied.md`, second row). The README now says it as the code does; if the person should see the shares before answering, the code changes.
- **5** One claim nobody could check without a Rocky 9 image: whether Rocky 9 containers get tini from EPEL, as the README and `design/spec.md` say, or catatonit, which `container/Containerfile` tries first.

## Steps

Times are wall-clock; costs are estimates from the sub-agents' token counts (as reported at their end), priced at $5 per million tokens for Opus 5.5 and $10 for Fable 5.2: list input prices with a margin, since almost all of an agent's tokens are input and most of those are cache reads. The session's own share is a rough guess.

| Step | What was done | Who | Minutes | Tokens | Est. cost |
|---|---|---|---|---|---|
| 1 Frame | `frame.md`: text, readers, public, anchors to keep, ceiling | session | 2 | – | – |
| 2 Inventory | `inventory.md`: 217 rows (203 built, 1 specified, 13 proposals), with sources; found four mismatches between README and code | Opus sub-agent | 4 | 176k | $0.90 |
| 3 Stakeholders | `stakeholders.md` from requirements.md's users table, all assumed | session | 2 | – | – |
| 4 Statements | `statements-A.md` (159), `statements-B.md` (179), merged and shuffled by `merge.py` into 338, key `writer-key.json` | Opus and Fable sub-agents, blind | 6 | 123k + 149k | $2.10 |
| 5 Ratings | `ratings-1.md`, `ratings-2.md`, combined by `combine.py`; 14 at 9 and 9 | Opus and Fable sub-agents, blind | 3 | 116k + 115k | $1.70 |
| 5 Person's check | `standin-pressure-points.md` | stand-in (Opus) | 1 | 59k | $0.30 |
| 6 Second round | not run: the stand-in said no (profit had no statement from either writer) | – | – | – | – |
| 7 Drafts | `draft-1.md` (Opus), `draft-2.md` (Fable), shown as `variant-1.md`/`variant-2.md` in random order, key `variant-key.txt`; the session's `variants-tone-check.md` | Opus and Fable sub-agents, blind | 6 | 144k + 151k | $2.20 |
| 7 Grading | `standin-grading.md`: variant 1 (Fable) chosen, 4 against 3 overall | stand-in (Opus) | 1 | 127k | $0.65 |
| 7 Rework | `readme-reworked.md`, report in `rework-report.md`; the session's tone check passed | Fable sub-agent | 4 | 132k | $1.30 |
| 8 Fact checks | `factcheck-1.md` (10 findings), `factcheck-2.md` (15); each checked by the session against the code and applied (`factcheck-applied.md`) | Opus and Fable sub-agents, blind; session | 9 | 191k + 298k | $3.95 |
| 8 Drops | `standin-drops.md`: 3 dropped, 11 shortened, 5 kept; applied | stand-in (Opus) | 2 | 67k | $0.35 |
| All | 6 commits | session (Opus) | 38 | – | about $4 |

Sub-agents: Opus 1.00M tokens, Fable 0.84M tokens, about $13.5. With the session, **about $17 to $18**, well under the stop at $75. Wall-clock 38 minutes.

## What the person would have been asked, and what the stand-in answered

- **Frame and ceiling** (step 1, "Done when the person confirmed"): nobody asked; the session took the frame from the principal's words and the ceiling they had set.
- **Stakeholders** (step 3): no record existed; the skill offers `/kaizen:requirements` or asking the person, neither possible. The list was written from `design/requirements.md` and marked assumed; the stand-in found it "right enough" and suggested three changes, not applied (`stakeholders.md`, last section).
- **Pressure points** (step 5): the stand-in kept all fourteen, merged two, paired the shared-checkout risk with the unshared VM, named eight disputed statements for the body, and declined a second round. One remark was wrong (that `setup-dev`'s tool list is the site's choice; the README says devvm installs it by default) and was not applied.
- **Blind grading** (step 7): variant 1 chosen; three main remarks: no "the user" as the reader's name, the risk sentence about devvm rather than about the README, three lines taken from variant 2.
- **Drops** (step 8): 3 drop, 11 shorten, 5 keep.

## Findings about the skill

The three that matter most:

- **1 A long reference README is not what the steps assume.** devvm's README is its only user documentation (12,000 words). The drafters had to keep everything still true, so both drafts came out longer than the old text (12,517 and 13,079 words), and almost all of the drafting, rework and fact-check cost went into reference sections where the pressure points play no part. The skill could say: for a README over a few thousand words, the drafts write the opening and the order of sections, and the reference sections are rewritten for tone in a single pass; or it could propose splitting reference material into documentation first.
- **2 The fact check is the step that paid most, and it finds faults of the code's documentation, not only of the new text.** Of 25 findings, most were in text carried over from the old README (the `[Y/n]` question, `shellcheck`, `--parts` and the PATH, `test --no-reset`, the enrolment check). One finding is a question for the code (the order of the size question and the list of shares). The skill's step 8 says "every finding is applied or answered" but has no place for a finding that is a code question: it should say to route it to the person or an issue.
- **3 The person's gates have no path without the person, and a stand-in needs checking like any agent.** Every "Done when the person confirmed" was met by a stand-in sub-agent. That worked mechanically, but the stand-in made one remark that contradicted the README, and an Opus stand-in graded an Opus and a Fable draft (it chose Fable's, so self-preference did not decide here, but the skill should say to pick the stand-in's model with this in mind). The skill could name the stand-in as an option for unattended runs, with: mark everything `[stand-in]`, check its remarks against the sources like any finding, and keep the blind material for the person to grade again.

Smaller ones:

- The version check printed "kaizen 0.6.1-dev.4, commit 1fa1351: benefits current", though the skill says it is silent when all is well.
- The rater brief does not define "duplicate": one rater counted duplicates across stakeholders, the other only within one. `combine.py` took the union.
- Ties: fourteen statements scored 9 and 9; the skill asks for 10 to 12 and does not say what to do with ties. All fourteen were kept.
- Two of the top statements (S049, S066) were about the old README's opening itself. The inventory had "documented" rows for what the README tells, and the writers turned them into statements about the text. The inventory brief could leave out the text being rewritten as an item.
- Blindness leaked twice and was caught: both drafters began their HTML comment with "Draft N of README", and the writers' styles differ visibly ("A developer achieves" against "Developer achieves"). The drafter brief could forbid self-naming; the session should strip such lines before showing variants.
- 217 inventory rows gave 338 statements; the brief's "at most 3 per item" was supplemented with "most items get one statement or none". The raters still had to read 338 rows. A cap on the total, or statements only for items a stakeholder meets often, would halve step 5.
- The drafter brief's "Mark any fact you left out on purpose in an HTML comment" (added by the session) was useful: the rework and the fact checkers could see the deliberate drops at once.
- The skill says to add a line to the project's ledger under `## Skill friction`. devvm has no ledger, and a new one is to be announced to the person first, so none was created; this record takes its place.
- The cost estimate: the skill says no cost was measured yet. This run measured about $17 to $18 and 38 minutes for a 12,000-word README, with two-model blind steps throughout.

## The final README's history

| Commit | What |
|---|---|
| 6652153 | The reworked text (`readme-reworked.md`) in place |
| f0d66eb | The fact-check corrections (`factcheck-applied.md`) |
| 19d1157 | The drops and shortenings the stand-in decided (`standin-drops.md`) |

Checks before each commit: `tests/run.sh` (private data, lint, unit): "All passed", 0 skipped. Not run: the e2e tests (`tests/run.sh e2e`), since only documentation changed.
