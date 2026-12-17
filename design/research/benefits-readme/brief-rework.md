# Brief: rework of the chosen draft (step 7)

Rules for this task: read only; write only the file named below. Do not check out, fetch, pull, push or switch branches, run no `devvm` command that makes, changes or removes a machine (`./devvm --help` is fine), change nothing outside `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/`, post nothing anywhere.

Turn `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/variant-1.md` into devvm's `README.md`. The person chose it blind; their remarks are in `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/standin-grading.md` (written by a stand-in for the person, marked `[stand-in]`; follow them as the person's). Keep its pressure points (`/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/pressure-points.md`) and examples; change what the remarks ask.

The tone:
- Describe what the product does and what each mechanism is for, in the third person: "The machine gets none of the host's credentials, so that a session that is tricked cannot act as its owner." Each benefit is the purpose or effect of a mechanism, shown with its example.
- "You" only in steps the reader follows (installing, first steps).
- Plain claims, each with its basis: speed, security or privacy only with the mechanism or measurement behind it; "ensure", "guarantee", "never", "always" and superlatives only where the code makes them true (Google's developer documentation style guide, "Avoid excessive claims"). Rhetorical questions and calls to action are cut too.
- Mostly gains: what the reader gains. Fear only for a big, obvious risk, paired with how the product avoids it.
- Show, don't tell: real commands and examples taken from the current text, the docs or the code; output only from a source, or as a sketch marked as such.
- Only what is built reads as available; what is specified is named as coming, and a proposal stays out.
- A pressure point is struck by what comes first, by the choice of word, by the example, and sometimes plainly; never all of them on one line.

From the other draft, `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/variant-2.md`, take only a fact or example the chosen one lacks and the current text (`/home/dev/devvm/.worktrees/readme-benefits/README.md`) covers, and the lines the remarks name. Check commands, paths and links against the current text (and `/home/dev/devvm/.worktrees/readme-benefits/design/spec.md`, the code, `./devvm --help`); nothing only specified reads as available; sketches stay marked. Keep the heading "Prerequisites". Drop the HTML comment at the top; put what you left out or changed on purpose, with why, into your final message instead. Reread the text as each stakeholder in `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/stakeholders.md`.

Write `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/readme-reworked.md`. Final message: word count, what you took and corrected, what you left out on purpose, what you could not check.
