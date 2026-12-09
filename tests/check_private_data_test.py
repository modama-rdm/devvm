"""Tests of tools/check_private_data.py in scratch git repositories; tests/unit/private_data.sh runs them, and
tests the pre-push hook itself.

Copied from Werkstatt's tests/test_check_private_data.py (uellue/werkstatt at 15f649c) without its tests of
Werkstatt's own hook; keep the two in step until the project check of uellue-bot/werkstatt#86 replaces both.
The examples are put together at run time, so that this file passes the check itself.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(REPO, "tools", "check_private_data.py")

GITHUB_TOKEN = "github" + "_pat_" + "A1" * 11 + "_" + "b2" * 29 + "c"
CLASSIC_TOKEN = "gh" + "p_" + "Z9" * 18
ANTHROPIC_KEY = "sk-" + "ant-api03-" + "x7" * 45
PRIVATE_IP = "192." + "168.1.20"
KEY_HEADER = "-----BEGIN " + "OPENSSH PRIVATE KEY-----"
ZERO = "0" * 40
ENV = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
       "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.org",
       "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.org"}


class Scratch(unittest.TestCase):

    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.work = os.path.join(self.tmp, "work")
        self.git("init", "-q", "-b", "main", self.work, cwd=self.tmp)

    def git(self, *args, cwd=None):
        return subprocess.run(["git", *args], cwd=cwd or self.work, env=ENV, check=True, capture_output=True,
                              text=True).stdout.strip()

    def commit(self, name, text, message="Add a file"):
        path = os.path.join(self.work, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")

    def check(self, *args, stdin=""):
        return subprocess.run([sys.executable, "-I", SCRIPT, *args], cwd=self.work, env=ENV, input=stdin,
                              capture_output=True, text=True, check=False)

    def push_check(self, local, remote=ZERO, ref="refs/heads/main", remote_name="origin"):
        return self.check("--push", remote_name, stdin=f"{ref} {local} {ref} {remote}\n")

    def deny(self, *lines):
        with open(os.path.join(self.work, ".git", "info", "denylist"), "w") as f:
            f.write("\n".join(lines) + "\n")


class TrackedFiles(Scratch):

    def test_each_kind_is_named_with_its_place_and_without_its_value(self):
        self.commit("notes.md", f"one\ntoken {GITHUB_TOKEN}\n{CLASSIC_TOKEN}\nkey={ANTHROPIC_KEY}\n"
                                f"host {PRIVATE_IP}\n{KEY_HEADER}\nAKIA" + "ABCDEFGHIJ234567\n")
        p = self.check()
        self.assertEqual(p.returncode, 1, p.stderr)
        for finding in ("notes.md:2: GitHub token", "notes.md:3: GitHub token", "notes.md:4: Anthropic key",
                        "notes.md:5: private IPv4 address", "notes.md:6: private key", "notes.md:7: AWS access key"):
            self.assertIn(finding, p.stderr)
        for value in (GITHUB_TOKEN, CLASSIC_TOKEN, ANTHROPIC_KEY, PRIVATE_IP):
            self.assertNotIn(value, p.stderr + p.stdout)
        self.assertIn("git push --no-verify", p.stderr)

    def test_harmless_lines_pass(self):
        self.commit("ok.md", "ghp_STUBADMINTOKEN0123456789abcdef\nsk-ant-oat01-test\ngithub_pat_11GOOD_machine\n"
                             "libvirt: 192.168.122.1, QEMU: 10.0.2.2\nversion 2026.11.2\n"
                             "if token.startswith(\"github_pat_\"):\n")
        p = self.check()
        self.assertEqual(p.returncode, 0, p.stderr)

    def test_a_denylisted_word_in_a_file_name(self):
        self.commit("docs/frobnitz-plans.md", f"one\n{CLASSIC_TOKEN}\n")
        self.deny("# names", "frob" + "nitz")
        p = self.check()
        self.assertEqual(p.returncode, 1, p.stderr)
        # the name is the value, so the place is its number in git ls-files, for its lines too
        self.assertIn("the name of tracked file 1 (git ls-files): denylist line 2", p.stderr)
        self.assertIn("the name of tracked file 1 (git ls-files):2: GitHub token", p.stderr)
        self.assertNotIn("frobnitz", p.stderr)

    def test_a_jwt(self):
        self.commit("a.md", "x\nAuthorization: " + ".".join(["eyJ" + "hbGciOiJIUzI1NiJ9", "eyJ" + "zdWIiOiIxMjM0In0",
                                                              "abcdefghijklmnop"]) + "\n")
        p = self.check()
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertIn("a.md:2: JSON web token", p.stderr)

    def test_a_text_file_with_a_nul_byte(self):
        self.commit("a.txt", f"head\0\n{CLASSIC_TOKEN}\n")
        p = self.check()
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertIn("a.txt:2: GitHub token", p.stderr)

    def test_an_invalid_denylist_stops_the_check(self):
        self.commit("a.md", "a\n")
        self.deny("(unclosed")
        p = self.check()
        self.assertEqual(p.returncode, 2)
        self.assertIn("line 1, is not a valid regular expression", p.stderr)


class Push(Scratch):

    def test_a_token_added_and_removed_again_is_still_refused(self):
        base = self.commit("a.md", "start\n")
        self.commit("a.md", f"start\n{GITHUB_TOKEN}\n")
        tip = self.commit("a.md", "start\n", message="Remove it again")
        p = self.push_check(tip, base)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"commit [0-9a-f]{12}, a\.md:2: GitHub token")
        self.assertEqual(self.check().returncode, 0)  # the tree alone no longer shows it

    def test_a_denylisted_word_in_a_commit_message(self):
        base = self.commit("a.md", "start\n")
        tip = self.commit("b.md", "b\n", message="Fix\n\nAs Frobnitz said")
        self.deny("(?i)frob" + "nitz")
        p = self.push_check(tip, base)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertIn("message line 3: denylist line 1", p.stderr)

    def test_commits_already_on_a_remote_are_not_checked_again(self):
        self.commit("a.md", f"{PRIVATE_IP}\n")
        remote = os.path.join(self.tmp, "remote.git")
        self.git("init", "-q", "--bare", remote, cwd=self.tmp)
        self.git("remote", "add", "origin", remote)
        self.git("push", "-q", "--no-verify", "origin", "main")
        tip = self.commit("b.md", "clean\n")
        self.assertEqual(self.push_check(tip).returncode, 0)

    def test_a_remote_tip_this_clone_does_not_know(self):
        tip = self.commit("a.md", "clean\n")
        p = self.push_check(tip, "1234567" * 5 + "89abc")
        self.assertEqual(p.returncode, 0, p.stderr)

    def test_deleting_a_branch_publishes_nothing(self):
        self.commit("a.md", f"{PRIVATE_IP}\n")
        tip = self.git('rev-parse', 'HEAD')
        for zero in (ZERO, "0" * 64):  # SHA-1 and SHA-256 repositories
            p = self.check("--push", "origin", stdin=f"(delete) {zero} refs/heads/old {tip}\n")
            self.assertEqual(p.returncode, 0, p.stderr)

    def test_the_line_numbers_within_a_hunk(self):
        base = self.commit("a.md", "start\n")
        tip = self.commit("a.md", f"start\none\ntwo\n{GITHUB_TOKEN}\n")
        p = self.push_check(tip, base)
        self.assertRegex(p.stderr, r"a\.md:4: GitHub token")

    def test_an_added_line_that_starts_with_two_plus_signs(self):
        base = self.commit("a.md", "start\n")
        tip = self.commit("a.md", f"start\n++ {PRIVATE_IP}\n")
        p = self.push_check(tip, base)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"a\.md:2: private IPv4 address")

    def test_a_denylisted_file_name_in_a_pushed_commit(self):
        base = self.commit("a.md", "start\n")
        tip = self.commit("frobnitz.md", "clean\n")
        self.deny("frob" + "nitz")
        p = self.push_check(tip, base)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"commit [0-9a-f]{12}, the name of changed file 1: denylist line 1")
        self.assertNotIn("frobnitz", p.stderr)

    def test_a_denylisted_file_name_hides_the_place_of_its_lines(self):
        base = self.commit("a.md", "start\n")
        tip = self.commit("frobnitz.md", f"x\n{CLASSIC_TOKEN}\n")
        self.deny("frob" + "nitz")
        p = self.push_check(tip, base)
        self.assertRegex(p.stderr, r"the name of changed file 1:2: GitHub token")
        self.assertNotIn("frobnitz", p.stderr)

    def test_an_unknown_object(self):
        p = self.push_check("ab" * 20)
        self.assertEqual(p.returncode, 2)
        self.assertIn("line 1 from git on standard input names an object this clone does not have", p.stderr)

    def test_the_author_and_committer(self):
        base = self.commit("a.md", "start\n")
        self.commit("b.md", "b\n")
        self.git("commit", "-q", "--amend", "--no-edit", "--author", f"Me <me@{PRIVATE_IP}>")
        p = self.push_check(self.git("rev-parse", "HEAD"), base)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"commit [0-9a-f]{12}, author: private IPv4 address")

    def test_a_file_whose_diff_is_switched_off(self):
        base = self.commit(".gitattributes", "* -diff\n")
        tip = self.commit("a.md", f"{CLASSIC_TOKEN}\n")
        p = self.push_check(tip, base)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"a\.md:1: GitHub token")

    def test_an_annotated_tag(self):
        self.commit("a.md", "start\n")
        self.git("tag", "-a", "v1", "-m", f"Release for {PRIVATE_IP}")
        tag = self.git("rev-parse", "v1")
        p = self.push_check(tag, ref="refs/tags/v1", remote_name="nowhere")
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"tag [0-9a-f]{12}, message line 1: private IPv4 address")

    def test_a_ref_to_a_blob(self):
        self.commit("a.md", "start\n")
        blob = subprocess.run(["git", "hash-object", "-w", "--stdin"], cwd=self.work, env=ENV, check=True,
                              input=f"{PRIVATE_IP}\n", capture_output=True, text=True).stdout.strip()
        p = self.push_check(blob, ref="refs/heads/blob")
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertRegex(p.stderr, r"blob [0-9a-f]{12}:1: private IPv4 address")

    def test_commits_of_another_remote_are_checked(self):
        # a commit that only another remote's branch reaches (an internal one, say) is new to the one pushed to
        self.commit("a.md", f"{PRIVATE_IP}\n")
        self.git("update-ref", "refs/remotes/internal/main", "HEAD")
        tip = self.commit("b.md", "clean\n")
        p = self.push_check(tip, remote_name="origin")
        self.assertEqual(p.returncode, 1, p.stderr)

    def test_an_unexpected_line_is_not_echoed(self):
        p = self.check("--push", "origin", stdin=f"garbage {CLASSIC_TOKEN}\n")
        self.assertEqual(p.returncode, 2)
        self.assertNotIn(CLASSIC_TOKEN, p.stderr)


class Files(unittest.TestCase):

    def test_a_text_before_it_is_posted_outside_a_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            body = os.path.join(tmp, "body.md")
            with open(body, "w") as f:
                f.write(f"Hello\nuse {CLASSIC_TOKEN}\n")
            p = subprocess.run([sys.executable, "-I", SCRIPT, "--files", body], cwd=tmp, env=ENV,
                               capture_output=True, text=True, check=False)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertIn("body.md:2: GitHub token", p.stderr)

