"""Merge statements-A.md and statements-B.md into statements-merged.md, shuffled, with writer-key.json kept apart."""
import json, random, re, sys
rows = []
for writer in "AB":
    for line in open(f"statements-{writer}.md", encoding="utf-8"):
        if not line.startswith("|") or line.startswith("|---") or line.startswith("| Item |"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split(" | ")]
        if len(cells) != 6:
            sys.exit(f"bad row in {writer}: {line[:80]}")
        item, who, desire, text, state, _source = cells
        item = re.sub(r"^\d+(\.\d+)? ", "", item)
        text = re.sub(r"^\*\*\w+\*\* ", "", text)
        rows.append((writer, item, who, desire, text, state))
random.seed(20261217)
random.shuffle(rows)
key = {}
with open("statements-merged.md", "w", encoding="utf-8") as out:
    out.write("# Benefit statements to rate\n\n| id | item | stakeholder | desire | statement | state |\n|---|---|---|---|---|---|\n")
    for i, (writer, item, who, desire, text, state) in enumerate(rows, 1):
        sid = f"S{i:03d}"
        key[sid] = writer
        out.write(f"| {sid} | {item} | {who} | {desire} | {text} | {state} |\n")
json.dump(key, open("writer-key.json", "w"), indent=0)
print(len(rows))
