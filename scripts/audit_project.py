#!/usr/bin/env python3
"""Automated Phase 3 RC zero-PII, secret, local-path, and compliance gate for Plovren."""

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

REQUIRED_FILES = [
    "APP_DEVELOPMENT_MASTER_BLUEPRINT.md",
    "Package.swift",
    "README.md",
    "PRIVACY.md",
    "SECURITY.md",
    "TRADEMARK_NOTICE.md",
    "THIRD_PARTY_NOTICES.md",
    "sbom.cdx.json",
    "Sources/PlovrenApp/Resources/PrivacyInfo.xcprivacy",
    "docs/USER_GUIDE_V0_1.md",
    "docs/CLEAN_ACCOUNT_PREFLIGHT_CHECKLIST.md",
    "scripts/build_app.sh",
    "scripts/notarize_macos.sh",
]

FORBIDDEN_PATTERNS = [
    ("local_macos_user_path", re.compile(r"/Users/[A-Za-z0-9._-]+")),
    ("private_key_block", re.compile(r"BEGIN (RSA|EC|OPENSSH|PRIVATE) KEY")),
    ("github_pat", re.compile(r"ghp_[A-Za-z0-9]{20,}")),
    ("google_api_key", re.compile(r"AIza[0-9A-Za-z_-]{35}")),
    ("retired_blog_domain", re.compile(r"curatedtech\.au", re.IGNORECASE)),
    ("enterprise_url_in_repo", re.compile(r"github\.com/enterprises/", re.IGNORECASE)),
]

SKIP_PATHS = {
    ".githooks/pre-commit",
    "scripts/audit_project.py",
}


def get_tracked_and_source_files() -> list[Path]:
    result = subprocess.run(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    files = []
    for line in result.stdout.splitlines():
        rel = line.strip()
        if not rel or rel in SKIP_PATHS:
            continue
        p = ROOT / rel
        if p.is_file():
            files.append(p)
    return files


def scan_text(label: str, text: str, findings: list[str]) -> None:
    for name, regex in FORBIDDEN_PATTERNS:
        for match in regex.finditer(text):
            findings.append(f"[{name}] in {label}: matched '{match.group(0)}'")


def main() -> int:
    findings: list[str] = []

    for req in REQUIRED_FILES:
        if not (ROOT / req).is_file():
            findings.append(f"[missing_required_file] {req}")

    for path in get_tracked_and_source_files():
        rel = path.relative_to(ROOT).as_posix()
        try:
            content = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        scan_text(rel, content, findings)

    # Scan full git commit history diff for zero-PII & secret hygiene
    git_log = subprocess.run(
        ["git", "log", "-p", "--", ".", ":!.githooks/pre-commit", ":!scripts/audit_project.py"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
    )
    scan_text("git_log_history", git_log.stdout, findings)

    if findings:
        print("PLOVREN RC AUDIT FAILED:")
        for item in findings:
            print(f"  - {item}")
        return 1

    print("PLOVREN RC AUDIT PASSED: 0 PII/secret/path findings, all required compliance files present.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
