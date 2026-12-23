"""Regression tests for the KB tool package.

Run with:
    python references/tools/tests/test_regressions.py

The tests build throw-away git repositories and drive the real Windows
PowerShell tools through kb.ps1.  They intentionally use plain mkdir rather
than tempfile.mkdtemp: on Windows the latter's 0o700 mode creates a directory
that the sandboxed caller cannot reliably enter or remove.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
import uuid
from pathlib import Path


TOOLS = Path(__file__).resolve().parents[1]
KB = TOOLS / "kb.ps1"
POWERSHELL = shutil.which("powershell") or shutil.which("pwsh")
if not POWERSHELL:
    raise RuntimeError("Windows PowerShell is required for the regression tests")


CONFIG = r"""@{
 ConfigSchemaVersion = 2
 MainBranch = 'main'
 KbRoot = 'docs/conf'
 DomainDir = 'business'
 ScenarioDir = 'scenarios'
 GovernanceDir = 'governance'
 RegistryDir = 'registry'
 FlowsDoc = 'registry/BUSINESS_FLOWS.md'
 EventsDoc = 'registry/EVENTS.md'
 ChangesDoc = 'registry/CHANGES.md'
 StateDoc = 'registry/.reconcile-state.json'
 BaselineDoc = 'registry/KB_BASELINE.md'
 PanoramaDoc = 'architecture.md'
 DomainListDoc = 'governance/protocol.md'
 DomainListSection = 2
 StyleTargets = @('docs/conf')
 StyleFiles = @()
 DomainSections = 6
 ScenarioSections = 5
 RetiredSectionRegex = '^##\s*(Change log)$'
 RetiredFreshnessRegex = '^>.*Last updated:'
 RetiredReviewerRegex = 'Reviewer:'
 SourceRoots = @('src')
 SourceFilePattern = '*.java'
 TableScanRoot = 'src'
 TablePathFilter = '^definitely-no-match$'
 TableNameRegex = 'TABLE:([A-Z_]+)'
 EventCodeRegex = 'EVENT:([0-9]+)'
 EventCodeSamples = @()
 JobDir = @('job')
 JobFilePattern = '*Job.java'
 JobNameSuffixRegex = '^(.+)_Job$'
 JobNameSuffixReplacement = '$1Job'
 ApiRoot = 'api'
 ApiFilePattern = '*Api.java'
 NoLedgerNeedRegex = '^docs/conf/|^README\.md$'
 LedgerRowCap = 30
 MatrixFieldCap = 5
 LedgerEffectVocab = @('知识增量','无知识增量','无行为变化','转缺陷单')
 PendingStatus = 'pending-backfill'
 FedBackStatus = 'fed-back'
 MatrixSection = '矩阵'
 ExclusionSection = '排除清单'
 ProgressSection = '覆盖进度'
 JobSectionRegex = '定时作业'
 ApiSectionRegex = '服务契约'
 AllowEmptyChecks = @('tables','events','jobs','apis')
}
"""

CHANGES_HEADER = (
    "# Changes\n\n"
    "| date | change | affected domain(s) | source | commit | status | kb-effect |\n"
    "| --- | --- | --- | --- | --- | --- | --- |\n"
)


def run(args, cwd=None):
    return subprocess.run(
        [str(a) for a in args],
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )


class KbRegressionTests(unittest.TestCase):
    maxDiff = None

    def setUp(self):
        self.base = Path(tempfile.gettempdir()) / ("kb-regression-" + uuid.uuid4().hex)
        self.base.mkdir()
        self.repo = self.base / "repo"
        self.repo.mkdir()
        self._make_fixture()

    def tearDown(self):
        # Git marks objects read-only on Windows; clear that bit before retrying
        # so the test leaves no temporary repositories behind.
        def onerror(func, path, exc_info):
            os.chmod(path, stat.S_IWRITE)
            func(path)

        shutil.rmtree(self.base, onerror=onerror)

    def git(self, *args):
        p = run(["git", "-C", self.repo, *args])
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        return p.stdout.strip()

    def kb(self, command, *extra, cwd=None):
        return run(
            [POWERSHELL, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", KB, command,
             "-RepoRoot", self.repo, *extra],
            cwd=cwd,
        )

    def _write(self, rel, text):
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def _make_fixture(self):
        for rel in (
            "docs/conf/registry", "docs/conf/governance", "docs/conf/business",
            "docs/conf/scenarios", "src/job", "api",
        ):
            (self.repo / rel).mkdir(parents=True, exist_ok=True)
        config = self.repo / "docs/conf/kb-tools.config.psd1"
        config.parent.mkdir(parents=True, exist_ok=True)
        config.write_text(CONFIG, encoding="utf-8-sig")
        self._write("docs/conf/README.md", "# KB\n\nEntry.\n")
        self._write("docs/conf/architecture.md", "# Architecture\n\n## 定时作业\n\n## 服务契约\n")
        self._write(
            "docs/conf/registry/BUSINESS_FLOWS.md",
            "# Flows\n\n## 矩阵\n\n| Table (domain) | Ops | Fields | Impact | Scenarios |\n"
            "| --- | --- | --- | --- | --- |\n\n## 排除清单\n\n## 覆盖进度\n\n",
        )
        self._write("docs/conf/registry/EVENTS.md", "# Events\n\n")
        self._write("docs/conf/registry/CHANGES.md", CHANGES_HEADER)
        self._write("docs/conf/governance/protocol.md", "# Protocol\n\n## 2. 已建档域\n\n`none`\n")
        self._write(
            "src/seed.java",
            "class Seed {\n    int a = 0;\n    int b = 0;\n    int c = 0;\n}\n",
        )
        self.git("init", "-b", "main")
        self.git("config", "user.email", "review@example.invalid")
        self.git("config", "user.name", "Review")
        self.git("add", "-A")
        self.git("commit", "-m", "seed")

    def init_and_verify(self):
        i = self.kb("init")
        self.assertEqual(i.returncode, 0, i.stdout + i.stderr)
        v = self.kb("reconcile")
        self.assertEqual(v.returncode, 0, v.stdout + v.stderr)

    def state(self):
        path = self.repo / "docs/conf/registry/.reconcile-state.json"
        return json.loads(path.read_text(encoding="utf-8-sig"))

    def baseline(self):
        return (self.repo / "docs/conf/registry/KB_BASELINE.md").read_text(encoding="utf-8-sig")

    def add_ledger_row(self, sha, status, description="change field `changedField`"):
        path = self.repo / "docs/conf/registry/CHANGES.md"
        with path.open("a", encoding="utf-8") as f:
            f.write(
                f"| 2026-12-21 | {description} | x | self | {sha} | {status} | 知识增量 |\n"
            )
        self.git("add", "docs/conf/registry/CHANGES.md")
        self.git("commit", "-m", "record ledger row")

    def test_missing_state_is_red_then_init_and_reconcile_create_verified_baseline(self):
        preflight = self.kb("preflight")
        self.assertNotEqual(preflight.returncode, 0, preflight.stdout + preflight.stderr)
        self.assertIn("state file missing", preflight.stdout.lower())
        missing = self.kb("reconcile")
        self.assertNotEqual(missing.returncode, 0, missing.stdout + missing.stderr)
        self.assertNotIn("COVERAGE COMPLETE: NO GAPS", missing.stdout)
        self.assertIn("state file missing", missing.stdout.lower())
        baseline_file = self.repo / "docs/conf/registry/KB_BASELINE.md"
        self.assertTrue(
            not baseline_file.exists() or "COVERAGE COMPLETE: NO GAPS" not in self.baseline()
        )

        init = self.kb("init")
        self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
        head = self.git("rev-parse", "HEAD")
        state = self.state()
        self.assertEqual(state["schemaVersion"], 3)
        self.assertEqual(state["scanCursor"], head)
        self.assertEqual(state["auditFrom"], head)
        self.assertFalse(state["includeScanCursor"])
        self.assertFalse(state["verifiedThrough"])

        good = self.kb("reconcile")
        self.assertEqual(good.returncode, 0, good.stdout + good.stderr)
        self.assertEqual(self.state()["verifiedThrough"], head)
        self.assertIn(head, self.baseline())
        self.assertIn("COVERAGE COMPLETE: NO GAPS", self.baseline())

    def test_pending_row_does_not_advance_verified_baseline(self):
        self.init_and_verify()
        old_verified = self.state()["verifiedThrough"]
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("add", "src/seed.java")
        self.git("commit", "-m", "business change")
        business = self.git("rev-parse", "HEAD")
        self.add_ledger_row(business, "pending-backfill")
        head = self.git("rev-parse", "HEAD")
        result = self.kb("reconcile")
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.state()["scanCursor"], head)
        self.assertEqual(self.state()["verifiedThrough"], old_verified)
        baseline = self.baseline()
        self.assertIn(old_verified, baseline)
        self.assertNotIn(f"Knowledge reflects `main` through | `{head}`", baseline)
        self.assertIn("Open `pending-backfill` rows | 1", baseline)

    def test_fed_back_row_without_anchor_token_is_red(self):
        self.init_and_verify()
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("add", "src/seed.java")
        self.git("commit", "-m", "business change")
        business = self.git("rev-parse", "HEAD")
        self.add_ledger_row(business, "fed-back", description="plain description without a token")
        result = self.kb("reconcile")
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("ledger-anchor", result.stdout)
        self.assertIn("no anchor token", result.stdout.lower())

    def test_valid_fed_back_anchor_passes(self):
        self.init_and_verify()
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("add", "src/seed.java")
        self.git("commit", "-m", "business change")
        business = self.git("rev-parse", "HEAD")
        self.add_ledger_row(business, "fed-back")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.state()["verifiedThrough"], self.git("rev-parse", "HEAD"))

    def test_merge_only_source_change_is_a_ledger_gap(self):
        init = self.kb("init")
        self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
        self.git("switch", "-c", "side")
        self._write("docs/conf/registry/note-side.md", "# side\n")
        self.git("add", "-A")
        self.git("commit", "-m", "KB self side")
        self.git("switch", "main")
        self._write("docs/conf/registry/note-main.md", "# main\n")
        self.git("add", "-A")
        self.git("commit", "-m", "KB self main")
        merge = run(["git", "-C", self.repo, "merge", "--no-ff", "--no-commit", "side"])
        self.assertEqual(merge.returncode, 0, merge.stdout + merge.stderr)
        self._write("src/merge-only.java", "class MergeOnly { int introducedInMerge = 1; }\n")
        self.git("add", "src/merge-only.java")
        self.git("commit", "-m", "merge plus business-only source change")
        merge_sha = self.git("rev-parse", "HEAD")
        result = self.kb("reconcile")
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("LEDGER GAPS", result.stdout)
        self.assertIn(merge_sha[:7], result.stdout)

    def test_clean_merge_does_not_require_a_second_ledger_row(self):
        self.init_and_verify()
        self.git("switch", "-c", "side")
        self._write(
            "src/seed.java",
            "class Seed {\n    int a = 1;\n    int b = 0;\n    int c = 0;\n}\n",
        )
        self.git("commit", "-am", "side source change")
        side_sha = self.git("rev-parse", "HEAD")
        self.git("switch", "main")
        self._write(
            "src/seed.java",
            "class Seed {\n    int a = 0;\n    int b = 0;\n    int c = 1;\n}\n",
        )
        self.git("commit", "-am", "main source change")
        main_sha = self.git("rev-parse", "HEAD")
        self.add_ledger_row(side_sha, "fed-back", description="change path `src/seed.java`")
        self.add_ledger_row(main_sha, "fed-back", description="change path `src/seed.java`")
        merge = run(["git", "-C", self.repo, "merge", "--no-ff", "--no-commit", "side"])
        self.assertEqual(merge.returncode, 0, merge.stdout + merge.stderr)
        self.git("commit", "-m", "clean merge of two handled changes")
        merge_sha = self.git("rev-parse", "HEAD")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("LEDGER GAPS (register", result.stdout)
        self.assertEqual(self.state()["verifiedThrough"], merge_sha)

    def test_detached_feature_cannot_impersonate_main(self):
        self.git("switch", "-c", "feature")
        self._write("src/seed.java", "class Seed { int feature = 1; }\n")
        self.git("commit", "-am", "feature only")
        self.git("checkout", "--detach", "HEAD")
        result = self.kb("preflight", "-OnBranch", "main")
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("not an ancestor", result.stdout.lower())

    def test_detached_commit_on_main_lineage_is_accepted_from_local_or_remote_ref(self):
        initialized = self.kb("init")
        self.assertEqual(initialized.returncode, 0, initialized.stdout + initialized.stderr)
        head = self.git("rev-parse", "HEAD")
        self.git("checkout", "--detach", head)
        local = self.kb("preflight", "-OnBranch", "main")
        self.assertEqual(local.returncode, 0, local.stdout + local.stderr)
        self.git("branch", "-D", "main")
        self.git("remote", "add", "origin", "https://example.invalid/repo.git")
        self.git("update-ref", "refs/remotes/origin/main", head)
        remote = self.kb("preflight", "-OnBranch", "main")
        self.assertEqual(remote.returncode, 0, remote.stdout + remote.stderr)

    def test_off_lineage_cursor_is_refused_without_rewriting(self):
        self.init_and_verify()
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        baseline = self.repo / "docs/conf/registry/KB_BASELINE.md"
        verified = self.state()["verifiedThrough"]
        self.git("switch", "-c", "feature")
        self._write("src/seed.java", "class Seed { int feature = 1; }\n")
        self.git("commit", "-am", "feature only")
        feature = self.git("rev-parse", "HEAD")
        self.git("switch", "main")
        obj = self.state()
        obj["scanCursor"] = feature
        obj["verifiedThrough"] = verified
        state.write_text(json.dumps(obj), encoding="utf-8")
        state_before = state.read_bytes()
        baseline_before = baseline.read_bytes()
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("not an ancestor", result.stdout.lower())
        self.assertEqual(state.read_bytes(), state_before)
        self.assertEqual(baseline.read_bytes(), baseline_before)

    def test_style_runs_full_preflight_before_rewriting(self):
        initialized = self.kb("init")
        self.assertEqual(initialized.returncode, 0, initialized.stdout + initialized.stderr)
        config = self.repo / "docs/conf/kb-tools.config.psd1"
        config.write_text(
            config.read_text(encoding="utf-8-sig").replace(" SourceRoots = @('src')\n", ""),
            encoding="utf-8-sig",
        )
        bad = self.repo / "docs/conf/badstyle.md"
        bad.write_text("# Heading\nbody\n", encoding="utf-8")
        docs = self.repo / "docs/conf"
        before = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in docs.rglob("*.md")}
        preflight = self.kb("preflight")
        self.assertEqual(preflight.returncode, 1, preflight.stdout + preflight.stderr)
        self.assertIn("missing key: SourceRoots", preflight.stdout)
        style = self.kb("style")
        self.assertEqual(style.returncode, 1, style.stdout + style.stderr)
        after = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in docs.rglob("*.md")}
        self.assertEqual(after, before)

    def test_relative_config_is_resolved_against_repo_root(self):
        initialized = self.kb("init")
        self.assertEqual(initialized.returncode, 0, initialized.stdout + initialized.stderr)
        cwd = self.base / "elsewhere"
        cwd.mkdir()
        result = self.kb(
            "preflight", "-Config", "docs/conf/kb-tools.config.psd1", "-OnBranch", "main", cwd=cwd
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_nonmerge_business_commit_without_row_is_still_a_gap(self):
        self.init_and_verify()
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("commit", "-am", "business change")
        sha = self.git("rev-parse", "HEAD")
        result = self.kb("reconcile")
        self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("LEDGER GAPS", result.stdout)
        self.assertIn(sha[:7], result.stdout)

    def test_legacy_cursor_never_auto_verifies_until_explicit_migration_rescans(self):
        self._write("src/seed.java", "class Seed { int hiddenGap = 1; }\n")
        self.git("commit", "-am", "unregistered business change")
        hidden = self.git("rev-parse", "HEAD")
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        state.write_text(
            json.dumps({"cursor": hidden, "updatedAt": "2026-12-21"}), encoding="utf-8"
        )
        before = state.read_bytes()

        preflight = self.kb("preflight")
        self.assertEqual(preflight.returncode, 1, preflight.stdout + preflight.stderr)
        self.assertIn("migrate", preflight.stdout.lower())
        reconcile = self.kb("reconcile")
        self.assertEqual(reconcile.returncode, 1, reconcile.stdout + reconcile.stderr)
        self.assertNotIn("VERIFIED BASELINE: advanced", reconcile.stdout)
        self.assertEqual(state.read_bytes(), before)
        init = self.kb("init")
        self.assertEqual(init.returncode, 1, init.stdout + init.stderr)
        self.assertEqual(state.read_bytes(), before)

        migrated = self.kb("migrate", "-All")
        self.assertEqual(migrated.returncode, 0, migrated.stdout + migrated.stderr)
        migrated_state = self.state()
        root = self.git("rev-list", "--max-parents=0", "HEAD")
        self.assertEqual(migrated_state["schemaVersion"], 3)
        self.assertEqual(migrated_state["scanCursor"], root)
        self.assertEqual(migrated_state["auditFrom"], root)
        self.assertTrue(migrated_state["includeScanCursor"])
        self.assertFalse(migrated_state["verifiedThrough"])

        audit = self.kb("reconcile")
        self.assertEqual(audit.returncode, 1, audit.stdout + audit.stderr)
        self.assertIn("LEDGER GAPS", audit.stdout)
        self.assertIn(root[:7], audit.stdout)
        self.assertIn(hidden[:7], audit.stdout)
        self.assertFalse(self.state()["verifiedThrough"])

    def test_migrate_from_explicit_boundary_rescans_only_after_boundary(self):
        boundary = self.git("rev-parse", "HEAD")
        self._write("src/seed.java", "class Seed { int hiddenGap = 1; }\n")
        self.git("commit", "-am", "unregistered business change")
        hidden = self.git("rev-parse", "HEAD")
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        state.write_text(json.dumps({"cursor": hidden, "updatedAt": "2026-12-21"}), encoding="utf-8")
        migrated = self.kb("migrate", "-From", boundary)
        self.assertEqual(migrated.returncode, 0, migrated.stdout + migrated.stderr)
        self.assertEqual(self.state()["scanCursor"], boundary)
        self.assertEqual(self.state()["auditFrom"], boundary)
        self.assertFalse(self.state()["includeScanCursor"])
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(hidden[:7], result.stdout)

    def test_schema2_state_requires_explicit_migration(self):
        self.init_and_verify()
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        obj = self.state()
        obj["schemaVersion"] = 2
        obj.pop("auditFrom", None)
        obj.pop("includeScanCursor", None)
        state.write_text(json.dumps(obj), encoding="utf-8")
        before = state.read_bytes()
        preflight = self.kb("preflight")
        self.assertEqual(preflight.returncode, 1, preflight.stdout + preflight.stderr)
        self.assertIn("migrate", preflight.stdout.lower())
        self.assertEqual(state.read_bytes(), before)
        migrated = self.kb("migrate", "-All")
        self.assertEqual(migrated.returncode, 0, migrated.stdout + migrated.stderr)
        self.assertEqual(self.state()["schemaVersion"], 3)
        self.assertFalse(self.state()["verifiedThrough"])

    def test_migrate_all_refuses_shallow_history(self):
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        state.write_text(
            json.dumps({"cursor": self.git("rev-parse", "HEAD")}), encoding="utf-8"
        )
        before = state.read_bytes()
        shallow = self.repo / ".git" / "shallow"
        shallow.write_text(self.git("rev-parse", "HEAD") + "\n", encoding="ascii")
        result = self.kb("migrate", "-All")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("shallow", result.stdout.lower())
        self.assertEqual(state.read_bytes(), before)

    def test_malformed_state_blocks_preflight_and_all_style_writes(self):
        initialized = self.kb("init")
        self.assertEqual(initialized.returncode, 0, initialized.stdout + initialized.stderr)
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        state.write_text("{ definitely not json", encoding="utf-8")
        bad = self.repo / "docs/conf/badstyle.md"
        bad.write_text("# Heading\nbody\n", encoding="utf-8")
        docs = self.repo / "docs/conf"
        before = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in docs.rglob("*.md")}
        state_before = state.read_bytes()
        preflight = self.kb("preflight")
        self.assertEqual(preflight.returncode, 1, preflight.stdout + preflight.stderr)
        self.assertIn("state", preflight.stdout.lower())
        style = self.kb("style")
        self.assertEqual(style.returncode, 1, style.stdout + style.stderr)
        after = {p: hashlib.sha256(p.read_bytes()).hexdigest() for p in docs.rglob("*.md")}
        self.assertEqual(after, before)
        self.assertEqual(state.read_bytes(), state_before)

    def test_missing_scan_cursor_is_not_self_healed(self):
        self.init_and_verify()
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        obj = self.state()
        obj.pop("scanCursor")
        state.write_text(json.dumps(obj), encoding="utf-8")
        before = state.read_bytes()
        for command in ("preflight", "reconcile"):
            result = self.kb(command)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("scancursor", result.stdout.lower())
            self.assertEqual(state.read_bytes(), before)

    def test_symbolic_state_pointers_are_rejected(self):
        self.init_and_verify()
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        obj = self.state()
        obj["scanCursor"] = "main"
        obj["verifiedThrough"] = "main"
        state.write_text(json.dumps(obj), encoding="utf-8")
        before = state.read_bytes()
        for command in ("preflight", "reconcile"):
            result = self.kb(command)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("full hexadecimal commit sha", result.stdout.lower())
            self.assertEqual(state.read_bytes(), before)

    def test_unknown_state_schema_is_rejected_without_downgrade(self):
        self.init_and_verify()
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        obj = self.state()
        obj["schemaVersion"] = 999
        obj["futureField"] = "must survive"
        state.write_text(json.dumps(obj), encoding="utf-8")
        before = state.read_bytes()
        for command in ("preflight", "reconcile"):
            result = self.kb(command)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("schema", result.stdout.lower())
            self.assertEqual(state.read_bytes(), before)

    def test_invalid_cursor_order_blocks_writes_and_does_not_rewrite_state(self):
        self.kb("init")
        seed = self.git("rev-parse", "HEAD")
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("commit", "-am", "business change")
        business = self.git("rev-parse", "HEAD")
        self.add_ledger_row(business, "fed-back")
        state = self.repo / "docs/conf/registry/.reconcile-state.json"
        obj = self.state()
        obj["scanCursor"] = seed
        obj["auditFrom"] = seed
        obj["verifiedThrough"] = business
        obj["includeScanCursor"] = False
        state.write_text(json.dumps(obj), encoding="utf-8")
        before = state.read_bytes()
        for command in ("preflight", "reconcile"):
            result = self.kb(command)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("not an ancestor of scancursor", result.stdout.lower())
            self.assertEqual(state.read_bytes(), before)

    def test_wildcard_anchor_token_is_rejected(self):
        self.kb("init")
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("commit", "-am", "business change")
        sha = self.git("rev-parse", "HEAD")
        self.add_ledger_row(sha, "fed-back", description="change `*/*`")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("ledger-anchor", result.stdout)
        self.assertFalse(self.state()["verifiedThrough"])

    def test_short_identifier_anchor_matches_changed_line(self):
        self.init_and_verify()
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("commit", "-am", "business change")
        sha = self.git("rev-parse", "HEAD")
        self.add_ledger_row(sha, "fed-back", description="change class `Seed`")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.state()["verifiedThrough"], self.git("rev-parse", "HEAD"))

    def test_deleted_identifier_can_anchor_a_deletion_commit(self):
        self.init_and_verify()
        self._write("src/seed.java", "class Seed { int obsoleteField = 1; }\n")
        self.git("commit", "-am", "add obsolete field")
        added = self.git("rev-parse", "HEAD")
        self.add_ledger_row(added, "fed-back", description="added field `obsoleteField`")
        self._write("src/seed.java", "class Seed { int remaining = 1; }\n")
        self.git("commit", "-am", "remove obsolete field")
        removed = self.git("rev-parse", "HEAD")
        self.add_ledger_row(removed, "fed-back", description="removed field `obsoleteField`")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.state()["verifiedThrough"], self.git("rev-parse", "HEAD"))

    def test_hex_only_in_description_does_not_register_a_commit(self):
        self.kb("init")
        self._write("src/seed.java", "class Seed { int changedField = 1; }\n")
        self.git("commit", "-am", "business change")
        business = self.git("rev-parse", "HEAD")
        self.add_ledger_row("-", "fed-back", description=f"mentions {business} only")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("LEDGER GAPS", result.stdout)
        self.assertIn(business[:7], result.stdout)
        self.assertFalse(self.state()["verifiedThrough"])

    def _merge_with_extra_file(self, rel, content):
        self.init_and_verify()
        self.git("switch", "-c", "side")
        self._write("docs/conf/registry/note-side.md", "# side\n")
        self.git("add", "-A")
        self.git("commit", "-m", "KB self side")
        self.git("switch", "main")
        self._write("docs/conf/registry/note-main.md", "# main\n")
        self.git("add", "-A")
        self.git("commit", "-m", "KB self main")
        merge = run(["git", "-C", self.repo, "merge", "--no-ff", "--no-commit", "side"])
        self.assertEqual(merge.returncode, 0, merge.stdout + merge.stderr)
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        self.git("add", rel)
        self.git("commit", "-m", "merge adds merge-only file")
        return self.git("rev-parse", "HEAD")

    def test_binary_merge_only_change_is_a_ledger_gap(self):
        merge = self._merge_with_extra_file("src/merge-only.bin", b"\x00\x01\xffbinary\x00")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("LEDGER GAPS", result.stdout)
        self.assertIn(merge[:7], result.stdout)

    def test_empty_file_merge_only_change_is_a_ledger_gap(self):
        merge = self._merge_with_extra_file("src/merge-only-empty.bin", b"")
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("LEDGER GAPS", result.stdout)
        self.assertIn(merge[:7], result.stdout)

    def test_clean_octopus_merge_does_not_require_a_merge_row(self):
        self.init_and_verify()
        branch_commits = []
        changes = (
            ("one", "class Seed {\n    int a = 1;\n    int b = 0;\n    int c = 0;\n}\n"),
            ("two", "class Seed {\n    int a = 0;\n    int b = 1;\n    int c = 0;\n}\n"),
            ("three", "class Seed {\n    int a = 0;\n    int b = 0;\n    int c = 1;\n}\n"),
        )
        for name, content in changes:
            self.git("switch", "-c", name, "main")
            self._write("src/seed.java", content)
            self.git("commit", "-am", f"branch {name} change")
            branch_commits.append(self.git("rev-parse", "HEAD"))
            self.git("switch", "main")
        for sha in branch_commits:
            self.add_ledger_row(sha, "fed-back", description="change path `src/seed.java`")
        main_parent = self.git("rev-parse", "HEAD")
        self._write(
            "src/seed.java",
            "class Seed {\n    int a = 1;\n    int b = 1;\n    int c = 1;\n}\n",
        )
        self.git("add", "src/seed.java")
        tree = self.git("write-tree")
        merge_sha = self.git(
            "commit-tree", tree, "-p", main_parent,
            "-p", branch_commits[0], "-p", branch_commits[1], "-p", branch_commits[2],
            "-m", "clean octopus merge",
        )
        self.git("update-ref", "refs/heads/main", merge_sha)
        parents = self.git("show", "-s", "--format=%P", merge_sha).split()
        self.assertEqual(len(parents), 4, parents)
        result = self.kb("reconcile")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.state()["verifiedThrough"], merge_sha)

    def test_rule_file_naming_docs_point_gpt_codex_to_agents_md(self):
        skill = (TOOLS.parent.parent / "SKILL.md").read_text(encoding="utf-8")
        structure = (TOOLS.parent.parent / "references" / "structure.md").read_text(
            encoding="utf-8"
        )
        self.assertIn("OpenAI Codex", skill)
        self.assertIn("GPT", skill)
        self.assertIn("AGENTS.md", skill)
        self.assertIn("OpenAI Codex", structure)
        self.assertNotIn("AGENTS.md(一切工具)", skill)
        self.assertNotIn("AGENTS.md                    # 入口(所有 AI 工具)", structure)


if __name__ == "__main__":
    unittest.main(verbosity=2)
