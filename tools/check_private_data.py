"""Refuse what would publish private data: tokens, private keys, private IPv4 addresses, denylisted text.

Usage:
  python3 tools/check_private_data.py            every file git tracks (check.sh runs it this way)
  python3 tools/check_private_data.py --push=REMOTE   what a push to REMOTE would publish, from the lines git
                                                 hands a pre-push hook on standard input (.githooks/pre-push)
  python3 tools/check_private_data.py --files FILE...   texts before they are posted (an issue, a comment)

In --push, it checks each new commit's author, committer, message, the names of the files it adds or changes
and its added lines; an annotated tag's header and message; a pushed blob's lines. Commits that a branch of
REMOTE already reaches are not checked again.
Besides the general patterns below, each line of the local denylist .git/info/denylist is a Python regular
expression whose matches are refused (# starts a comment). The denylist is never committed: it names what
must not become public, such as people's names or internal host names.

A finding names the file (or commit), the line and the kind, never the value; a file name that is itself a
finding is named by its number. Exit status: 0 nothing found,
1 findings, 2 the check could not run. The override is a person's decision: git push --no-verify.
Standard library only.
"""
import argparse
import os
import re
import subprocess
import sys

# Token shapes at their real lengths, so that the short fakes the tests use do not count.
PATTERNS = [
    ("GitHub token", re.compile(r"github_pat_[A-Za-z0-9]{22}_[A-Za-z0-9]{59}|\bgh[pousr]_[A-Za-z0-9]{36}\b")),
    ("Anthropic key", re.compile(r"\bsk-ant-[a-z]+[0-9]{2}-[A-Za-z0-9_-]{80,}")),
    ("AWS access key", re.compile(r"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b")),
    ("JSON web token", re.compile(r"\beyJ[\w-]{8,}\.eyJ[\w-]{8,}\.[\w-]{8,}")),
    ("private key", re.compile(r"-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----")),
    # Not the networks every virtual machine sees: libvirt's default network 192.168.122.0/24 and QEMU's user
    # network 10.0.2.0/24 (devvm's provisioning and the skills repository's VM notes name them).
    ("private IPv4 address", re.compile(
        r"(?<![\d.])(?!192\.168\.122\.|10\.0\.2\.)"
        r"(?:10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])|192\.168)\.\d{1,3}\.\d{1,3}(?!\d|\.\d)")),
]


class CannotCheck(Exception):
    pass


def git(*args):
    p = subprocess.run(["git", *args], capture_output=True, text=True, encoding="utf-8", errors="replace",
                       check=False)
    if p.returncode != 0:
        raise CannotCheck(f"git {' '.join(args)}: {p.stderr.strip()}")
    return p.stdout


def load_denylist():
    """Return [(line number, compiled pattern)] from .git/info/denylist; none if the file does not exist."""
    path = git("rev-parse", "--git-path", "info/denylist").strip()
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except FileNotFoundError:
        return []
    except OSError as e:
        raise CannotCheck(f"{path}: {e}") from e
    patterns = []
    for number, line in enumerate(lines, start=1):
        if not line.strip() or line.startswith("#"):
            continue
        try:
            patterns.append((number, re.compile(line)))
        except re.error as e:
            raise CannotCheck(f"{path}, line {number}, is not a valid regular expression: {e}") from e
    return patterns


def kinds(text, denylist):
    found = [kind for kind, pattern in PATTERNS if pattern.search(text)]
    found += [f"denylist line {number}" for number, pattern in denylist if pattern.search(text)]
    return found


def numbered(place, data):
    """Yield (place:line, text) for each line of data (bytes), binary or not."""
    for number, text in enumerate(data.decode("utf-8", "replace").splitlines(), start=1):
        yield f"{place}:{number}", text


def tracked_lines(denylist):
    """Yield (place, text) for every line of every file git tracks in the working tree, and for its name.

    A name that is a finding is the value, so its place is its number in git ls-files, here and for its lines.
    """
    top = git("rev-parse", "--show-toplevel").strip()
    for index, path in enumerate(filter(None, git("-C", top, "ls-files", "-z").split("\0")), start=1):
        name = f"the name of tracked file {index} (git ls-files)"
        yield name, path
        full = os.path.join(top, path)
        if os.path.islink(full) or not os.path.isfile(full):
            continue
        with open(full, "rb") as f:
            yield from numbered(name if kinds(path, denylist) else path, f.read())


def file_lines(paths):
    for path in paths:
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                for number, text in enumerate(f.read().splitlines(), start=1):
                    yield f"{path}:{number}", text
        except OSError as e:
            raise CannotCheck(f"{path}: {e}") from e


def git_bytes(*args):
    p = subprocess.run(["git", *args], capture_output=True, check=False)
    if p.returncode != 0:
        raise CannotCheck(f"git {' '.join(args)}: {p.stderr.decode('utf-8', 'replace').strip()}")
    return p.stdout


def object_type(sha):
    p = subprocess.run(["git", "cat-file", "-t", sha], capture_output=True, text=True, check=False)
    return p.stdout.strip() if p.returncode == 0 else None


def commit_lines(commit, denylist):
    """Yield (place, text) for a commit's author, committer and message, the names of the files it adds or
    changes, and its added lines.

    Each file is diffed on its own, with --text, so that a path is never read back from a diff header and a
    .gitattributes cannot hide a file's content. A merge commit is compared with its first parent. A file name
    that is a finding is the value, so its place is its number among the commit's files.
    """
    short = commit[:12]
    author, committer = git("log", "-1", "--format=%an <%ae>%n%cn <%ce>", commit).splitlines()[:2]
    yield f"commit {short}, author", author
    yield f"commit {short}, committer", committer
    for number, text in enumerate(git("log", "-1", "--format=%B", commit).splitlines(), start=1):
        yield f"commit {short}, message line {number}", text
    parent = git("rev-list", "--parents", "-n", "1", commit).split()[1:2]
    base = parent or ["--root"]
    names = git("diff-tree", "-r", "--no-commit-id", "--name-only", "-z", "--diff-filter=ACMRT", *base, commit)
    for index, path in enumerate(filter(None, names.split("\0")), start=1):
        name = f"commit {short}, the name of changed file {index}"
        yield name, path
        place = name if kinds(path, denylist) else f"commit {short}, {path}"
        try:
            diff = git_bytes("diff-tree", "-p", "--text", "-U0", "--no-color", "--no-ext-diff", "--no-textconv",
                             "--no-commit-id", *base, commit, "--", f":(literal){path}")
        except CannotCheck:  # its message would name the path, which may be the finding
            raise CannotCheck(f"git diff-tree failed for changed file {index} of commit {short}") from None
        number = 0  # 0 until the first hunk: before it, a line that starts with +++ is the header
        for line in diff.decode("utf-8", "replace").split("\n"):
            if line.startswith("@@"):
                number = int(re.match(r"@@ -\S+ \+(\d+)", line).group(1))
            elif line.startswith("+") and number:
                yield f"{place}:{number}", line[1:]
                number += 1


def is_zero(sha):
    return set(sha) == {"0"}  # SHA-1 or SHA-256


def pushed_lines(refs, remote, denylist):
    """Yield (place, text) for what a push publishes, from pre-push's lines
    '<local ref> <local sha> <remote ref> <remote sha>'.

    New commits are those the remote's old tip does not reach, or, for a new ref or a tip this clone has not
    fetched, those that no branch of the remote pushed to (refs/remotes/<remote>/) reaches. An annotated tag is
    checked with its message and the commits it points to; a ref to a blob with the blob's lines.
    """
    remote_refs = git("for-each-ref", "--format=%(refname)", f"refs/remotes/{remote}/").split() if remote else []
    seen = set()
    for number, line in enumerate(refs.splitlines(), start=1):
        fields = line.split()
        if len(fields) != 4:
            raise CannotCheck(f"line {number} from git on standard input does not have four fields")
        local_sha, remote_sha = fields[1], fields[3]
        if is_zero(local_sha):
            continue  # a deletion publishes nothing
        target = local_sha
        while object_type(target) == "tag":
            text = git("cat-file", "tag", target)
            header, _, message = text.partition("\n\n")
            yield from ((f"tag {target[:12]}, {place}", line) for place, line in
                        [(f"header line {n}", h) for n, h in enumerate(header.splitlines(), start=1)]
                        + [(f"message line {n}", m) for n, m in enumerate(message.splitlines(), start=1)])
            target = header.split("\n", 1)[0].split()[1]  # the first header line: object <id>
        kind = object_type(target)
        if kind is None:
            raise CannotCheck(f"line {number} from git on standard input names an object this clone does not have")
        if kind == "blob":
            yield from numbered(f"blob {target[:12]}", git_bytes("cat-file", "blob", target))
            continue
        if kind != "commit":
            raise CannotCheck(f"line {number} from git on standard input pushes a {kind}, which this check cannot read")
        if not is_zero(remote_sha) and object_type(remote_sha) == "commit":
            spec = [target, "--not", remote_sha]
        else:
            spec = [target, "--not", *remote_refs] if remote_refs else [target]
        for commit in git("rev-list", *spec).split():
            if commit not in seen:
                seen.add(commit)
                yield from commit_lines(commit, denylist)


def main(argv):
    parser = argparse.ArgumentParser(description="Refuse what would publish private data.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--push", nargs="?", const="", metavar="REMOTE",
                      help="check what a push to REMOTE publishes, from the lines git gives a pre-push hook")
    mode.add_argument("--files", nargs="+", metavar="FILE", help="check these files")
    args = parser.parse_args(argv)
    try:
        denylist = load_denylist() if not args.files else _denylist_if_in_repository()
        if args.push is not None:
            lines = pushed_lines(sys.stdin.read(), args.push, denylist)
        elif args.files:
            lines = file_lines(args.files)
        else:
            lines = tracked_lines(denylist)
        findings = [f"{place}: {kind}" for place, text in lines for kind in kinds(text, denylist)]
    except CannotCheck as e:
        print(f"check_private_data: cannot check: {e}", file=sys.stderr)
        return 2
    if not findings:
        return 0
    print("check_private_data: private data found (the values are not shown):", file=sys.stderr)
    for finding in findings:
        print(f"  {finding}", file=sys.stderr)
    print("Remove or reword it. In a commit not yet pushed, change that commit: git commit --amend for the last\n"
          "one, git rebase -i for an earlier one (removing it in a new commit leaves it in the history).\n"
          "If a person decided that it may go public, they push with: git push --no-verify", file=sys.stderr)
    return 1


def _denylist_if_in_repository():
    """--files may run outside a checkout; then there is no denylist to read."""
    try:
        return load_denylist()
    except CannotCheck:
        if subprocess.run(["git", "rev-parse", "--git-dir"], capture_output=True, check=False).returncode != 0:
            return []
        raise


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
