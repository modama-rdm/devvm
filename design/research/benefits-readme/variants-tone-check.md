# The session's check of both variants against the tone (step 7)

Checked by the session before the drafts were shown; the variants are named in random order, the key is in `variant-key.txt`. Counts are without the HTML comment at the top.

| Line of the tone | variant 1 (13,079 words) | variant 2 (12,517 words) |
|---|---|---|
| Third person, describing | Yes; "you" replaced by "the user" throughout ("the user needs no membership in the host's `docker` group"), which reads stiff in places. | Yes; "the user", "the owner" or the passive; same stiffness in places. |
| "You" only in steps | 4 occurrences, in Prerequisites, Installation, First steps, "Try it". | 7, in the same kinds of places. |
| Absolute words | "never"/"always" 15 times; each checked: every one is carried over from the current text (`cp`, the trust question, agent machines, the private-data check), none new. | 14, the same carried-over set. |
| Superlatives, questions, calls to action | None found. | None found. |
| Fear only paired | One paragraph on the first screen, "What the VM does not protect is said where it applies", with the two ways out (unshared VM, agent machine). | The risk of the shared checkout is not on the first screen; it is in "What a shared folder lets through". |
| Show, don't tell | A command block right after the first paragraph (`create`, `ssh`, `test`, `reset`). | A command block after the third paragraph (`create`, `ssh`, `reset`, `destroy`). |
| Pressure points not all on one line | Spread over four paragraphs and a short list. | Paragraph 3 carries five (long-lived VM, `reset`, unshared VM, agent machine, `devvm test`) in four sentences: dense. |
| Only built reads as available | The later virtiofsd is marked "planned, not built"; `--gpu` for VMs lost its "yet". | The later virtiofsd is marked "Coming:". |
| Outdated facts | "known defect" sentence dropped, Ubuntu 22.04 as a host corrected. | Same. |

Both keep `## Prerequisites` and add `## License`. Both are longer than the current text.
