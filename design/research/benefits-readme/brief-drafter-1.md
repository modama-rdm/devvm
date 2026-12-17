# Brief: drafter (step 7), drafter 1

Rules for this task: read only; write only the file named below. Do not check out, fetch, pull, push or switch branches, run no `devvm` command that makes, changes or removes a machine (`./devvm --help` and `./devvm images` are fine), change nothing outside `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/`, post nothing anywhere.

Write the README of devvm (`README.md`, the front page of the public GitHub repository modama-rdm/devvm); another writer does the same, and the person grades both without knowing who wrote which. Read `/home/dev/devvm/.worktrees/readme-benefits/README.md` (the current text), `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/stakeholders.md`, `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/inventory.md`, `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/pressure-points.md`; devvm has no glossary: use the words of the current README and of `/home/dev/devvm/.worktrees/readme-benefits/design/requirements.md`. Everything the current text does as a text it does too; facts, commands and links come from it and the files it points to (`/home/dev/devvm/.worktrees/readme-benefits/design/spec.md`, the code), not from memory. Only built items read as available. The first screen carries the main pressure points; strike them so that they resonate, sometimes plainly, sometimes by the choice of word or of which property to show.

The tone:
- Describe what the product does and what each mechanism is for, in the third person: "The machine gets none of the host's credentials, so that a session that is tricked cannot act as its owner." Each benefit is the purpose or effect of a mechanism, shown with its example.
- "You" only in steps the reader follows (installing, first steps).
- Plain claims, each with its basis: speed, security or privacy only with the mechanism or measurement behind it; "ensure", "guarantee", "never", "always" and superlatives only where the code makes them true (Google's developer documentation style guide, "Avoid excessive claims"). Rhetorical questions and calls to action are cut too.
- Mostly gains: what the reader gains. Fear only for a big, obvious risk, paired with how the product avoids it.
- Show, don't tell: real commands and examples taken from the current text, the docs or the code; output only from a source, or as a sketch marked as such.
- Only what is built reads as available; what is specified is named as coming, and a proposal stays out.
- A pressure point is struck by what comes first, by the choice of word, by the example, and sometimes plainly; never all of them on one line.

For this README in particular:
- The current text (about 12,000 words) is the project's only user documentation. Keep every fact it tells its readers that is still true; you may regroup, reorder, shorten wording and move reference detail behind the parts a newcomer reads first. Mark in an HTML comment at the top of your file any fact you left out on purpose, with why.
- Keep the heading "Prerequisites" (another project links `#prerequisites`).
- Known differences between the current text and the code, from the inventory's last section: `devvm --help` now works outside a git repository (the "known defect" sentence is out of date); Ubuntu 22.04 is used as a host only in unit tests in a container, not with VMs.
- The repository has a `LICENSE` file; the current text does not mention it.

Examples are real; output only from a source or as a marked sketch. Write `/home/dev/devvm/.worktrees/readme-benefits/design/research/benefits-readme/draft-1.md`. Final message: word count, headings, which pressure points the first three paragraphs carry.
