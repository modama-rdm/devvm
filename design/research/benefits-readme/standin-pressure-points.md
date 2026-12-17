# Stand-in for the principal: pressure points (steps 5 and 6)

[stand-in] Written by an agent standing in for the principal, who was not available. Not reviewed by a person. The answers come from the principal's earlier words on READMEs (the session's notes), `stakeholders.md`, `pressure-points.md` and the sections "Disputed" and "Doubted" of `ratings-combined.md`. Where a stand-in answer departs from the session's proposal, it says so; the principal confirms or corrects all of it.

## 1 Do the pressure points match what devvm is for?

[stand-in] Yes, mostly. The fourteen statements cover the core: a whole machine where a devcontainer falls short (S025, S002), the shared checkout (S001), one command to a ready VM (S186), a VM that holds none of the host's credentials (S073, S136, S017), and the person's review before anything goes upstream (S264). Matter-of-fact, with real commands, as asked.

What to change:

- **Treat S049 and S066 as content, not as statements about the README.** They describe the old opening. Keep what they say (the cases a devcontainer does not cover; what the VM gets and what it does not). The new opening does not have to keep the old wording or order.
- **Merge S186 and S262.** Both say "one command, `devvm create`". One example with real output is enough.
- **Do not let S136 overclaim.** The doubted S232 ("nothing in it can push") was struck because a git hook in the shared checkout runs on the host. S136 is true as written, but the README has to pair it with that risk and with how to avoid it: the unshared VM (S058). This is the "big obvious risk, paired with how the project avoids it" the principal asked for.
- **Missing: reset to a known state.** devvm calls itself a tool for *disposable* VMs, and none of the fourteen says what reset and the snapshot "clean" give. The disputed S218 (`reset` lists unpushed commits and stashes and asks first) and S061 (`devvm test` from "clean" shows whether the tests pass without what was installed by hand) carry it. One of them belongs near the top. S109 stays out: it was doubted, and the doubt is right, because git cannot restore uncommitted changes in the share.
- **Missing: the host owner.** None of the fourteen is for them. S065 (the group `libvirt` is enough; no `sudo` right is handed out) is the deciding fact on a shared host.

Nothing to drop as wrong.

## 2 Is the stakeholder list right enough?

[stand-in] Yes, right enough to write the README. Corrections:

- **"The principal running agent machines"** is Werkstatt's word. For devvm's readers, call it "a person running agent machines" (with Werkstatt or alone). Werkstatt is one way to get there, not a precondition.
- **"Developer with a long-lived VM"** is a way the developer works, not a separate reader. Keep the point that a VM may live for months (F1 shows people read "disposable" as short-lived). Put it under the developer.
- **"Tester of a fixed commit"** is thin. It is the unshared VM (`push`/`fetch`) seen from testing. Describe it together with the developer with a coding agent who works with a dependency they do not trust (S058, S043). Both use the same mode.
- **"devvm developer"** reads only the last section. Fine as is.
- **First visitor:** add that many arrive from Werkstatt's README through `#prerequisites`, so they land in the middle of the page, not at the top.
- All entries stay "assumed" until the principal confirms them; the stand-in confirms none.

## 3 Is a second round worth it for a low-scored desire? Profit?

[stand-in] No, neither for profit nor for any other desire.

- **Profit: no.** The principal's rule: "the profit story is one of many. Only include if independent raters find it convincing". Two writers worked independently, and neither wrote a profit statement for devvm. That is a result in itself. Profit as the principal defines it (less strain on human cognition, a maximum delegated to agents, double review, the hallway test) is Werkstatt's and the kaizen plugin's story. devvm's share of it is already in the pressure points as plain facts: the agent does not wait for a password (S009), it is free to do anything inside because the VM holds nothing of the person (S017, S073), and the person reviews once, at the push (S264). A round written to order would probably produce marketing, which the principal objected to in the Werkstatt README ("reads like an obvious marketing text, and also feels pushy"). The argument against this answer: $3 is cheap, and a convincing statement could still turn up. The silence of both writers weighs more.
- **Other desires:** reliability is the only one that came out weak (S042 doubted: the packages installed at `create` are not pinned). It is a real limit, not a missing statement. If the README mentions pinned images, it says that limit too.

## 4 Disputed statements that must appear in the README's body

[stand-in] The README covers all functions anyway (the principal: "of course it should cover all the other bits"). These must also appear with their benefit, in the section of that function:

- **S065** (group `libvirt`, no `sudo` right) and **S120** (size limits per site), in Prerequisites and Configuration. These are the host owner's reasons.
- **S058, S043, S089** (unshared VM, `push` and `fetch`), in "Without a shared checkout". This is the answer to the hook risk under 1.
- **S036** (a `readonly` share holds against root in the VM), in Shared folders.
- **S218** (`reset` shows unpushed work and asks first) and **S061** (`devvm test` from "clean"), in Usage and Test runs. One of them near the top, see 1.
- **S184** (`cp` unpacks as the user into a new folder and checks before writing), in "Copying files".

The rest can appear as plain function descriptions without a benefit sentence: S059 (name the tool list as the site's choice, not as devvm's), S013, S018, S033, S083, S095, S096, S122, S152, S286.
