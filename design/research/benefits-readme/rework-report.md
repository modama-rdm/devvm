# Rework of variant 1 (step 7)

By Fable, as a sub-agent, with `brief-rework.md`; its final message, shortened by the session. Not reviewed by a person.

- Output: `readme-reworked.md`, 13,071 words (variant 1: 13,079; the old README: 11,946). Copied unchanged to `README.md`.
- Kept: the first screen's order, the pressure points and examples, the subheadings, `## Prerequisites`, `## License`.
- From variant 2: "where a devcontainer stops"; the list "no SSH keys, no forwarded SSH agent, no upstream login; a Claude Code token only on opt-in"; `devvm init` and the default size in "First steps"; several plainer wordings of the same passages.
- Changed on the stand-in's remarks: "the user" as the name of the reader replaced 25 times; "is to be" passives gone; "What the VM does not protect is said where it applies." became "The VM keeps the host system safe, not the files it shares."; `devvm test` left the opening's command block (it needs `DEVVM_TEST_COMMAND`), `devvm destroy` joined it; the source mark "(the owner, 2026-12-03)" dropped; "First steps" no longer repeats "Usage".
- Changed on its own check: the opening's "so what reaches upstream has passed their review" became "pushed upstream from the host, which holds the credentials for it" (git hooks in a shared checkout could undermine the first); "switch SSH agent forwarding off whatever `~/.ssh/config` says" became "devvm's own connections set `ForwardAgent=no`, so a `ForwardAgent yes` in `~/.ssh/config` does not reach a VM" (the opt-in and the socket-path case made the first too broad).
- Left out or changed against the old README: the "known defect" sentence (out of date); Ubuntu 22.04 as a supported host (requirements.md: unit tests in a container only); "yet" in "`--gpu` is not offered for VMs yet". Added: License (MIT), the default size (`defaults.env`), "Linux x86_64 hosts", `install.sh` without root, the last line of `devvm setup` (`tests/unit/setup.sh`), links to the design files. Moved: SSH into its own section, what `reset` looks at under "Usage", "Configuration" after the sections on use.
- Checked by script: every code span, code line and link against the old README; anchors resolve; private-data check exit 0. Not checked: behaviour by running VMs; output sketches carried over from the old README; external links.

## The session's tone check of the reworked text

"You" in 4 places, all steps or quoted output (Prerequisites, the last line of `setup`, "In a git checkout of your project", the SSH "Try it"). No new "never"/"always"; no superlatives, rhetorical questions or calls to action. The one risk on the first screen ("The VM keeps the host system safe, not the files it shares") is paired with the two ways out. The pressure points are spread over the first four paragraphs and the "Further" list. Passed.
