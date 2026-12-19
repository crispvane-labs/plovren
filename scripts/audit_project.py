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
    "scripts/build_dmg.sh",
    "scripts/notarize_macos.sh",
]

FORBIDDEN_PATTERNS = [
    ("local_macos_user_path", re.compile(r"/Users/[A-Za-z0-9._-]+")),
    ("local_home_path", re.compile(r"(/home/[A-Za-z0-9._-]+/|[A-Za-z]:\\Users\\[A-Za-z0-9._-]+)")),
    ("local_temp_path", re.compile(r"(/private/tmp/|/private/var/folders/|/var/folders/[A-Za-z0-9_]{2}/)")),
    # Matches "BEGIN PRIVATE KEY" as well as "BEGIN RSA / EC / DSA / OPENSSH / ENCRYPTED PRIVATE KEY".
    ("private_key_block", re.compile(r"BEGIN [A-Z0-9 ]{0,24}PRIVATE KEY")),
    ("github_token", re.compile(r"(gh[ousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})")),
    ("aws_access_key_id", re.compile(r"\b(AKIA|ASIA)[0-9A-Z]{16}\b")),
    ("slack_token", re.compile(r"xox[abprs]-[A-Za-z0-9-]{10,}")),
    ("github_pat", re.compile(r"ghp_[A-Za-z0-9]{20,}")),
    ("google_api_key", re.compile(r"AIza[0-9A-Za-z_-]{35}")),
    ("retired_blog_domain", re.compile(r"curatedtech\.au", re.IGNORECASE)),
    ("enterprise_url_in_repo", re.compile(r"github\.com/enterprises/", re.IGNORECASE)),
]

SKIP_PATHS = {
    ".githooks/pre-commit",
    "scripts/audit_project.py",
}

# Email addresses are personal data unless they belong to one of these role/no-reply domains.
EMAIL_PATTERN = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")
ALLOWED_EMAIL_DOMAINS = ("users.noreply.github.com", "example.com", "example.org")

# Directories that never hold reviewable source (build caches and packaged binaries).
SKIP_DIRECTORIES = {".git", ".build", ".swiftpm", "dist", "dmg", "DerivedData", "__pycache__"}
SKIP_FILE_NAMES = {".DS_Store"}

# Zero-PII / Zero-Keystroke-Capture / zero-network gate for the Swift sources (comments excluded).
FORBIDDEN_SOURCE_TOKENS = [
    "keyboardGetUnicodeString",
    "keyboardSetUnicodeString",
    "UCKeyTranslate",
    "charactersIgnoringModifiers",
    "kAXValueAttribute",
    "kAXTitleAttribute",
    "kAXDescriptionAttribute",
    "kAXSelectedTextAttribute",
    "AXUIElementCopyParameterizedAttributeValue",
    "NSPasteboard",
    "CGWindowListCopyWindowInfo",
    "URLSession",
    "URLRequest",
    "NWConnection",
    "import Network",
    "CFNetwork",
    "CFSocket",
    "WKWebView",
    "NSAppleScript",
]


def is_git_checkout() -> bool:
    """True when ROOT is inside a Git work tree (a source export or tarball is not)."""
    try:
        result = subprocess.run(
            ["git", "rev-parse", "--is-inside-work-tree"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
    except OSError:
        return False
    return result.returncode == 0 and result.stdout.strip() == "true"


def walk_source_files() -> list[Path]:
    files = []
    for directory, subdirectories, names in os.walk(ROOT):
        subdirectories[:] = sorted(d for d in subdirectories if d not in SKIP_DIRECTORIES)
        for name in sorted(names):
            if name in SKIP_FILE_NAMES:
                continue
            path = Path(directory) / name
            if path.is_symlink() or not path.is_file():
                continue
            files.append(path)
    return files


def get_tracked_and_source_files(use_git: bool) -> list[Path]:
    if use_git:
        result = subprocess.run(
            ["git", "ls-files", "--cached", "--others", "--exclude-standard"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=True,
        )
        candidates = [ROOT / line.strip() for line in result.stdout.splitlines() if line.strip()]
    else:
        candidates = walk_source_files()

    files = []
    for path in candidates:
        if path.relative_to(ROOT).as_posix() in SKIP_PATHS:
            continue
        if path.is_file() and not path.is_symlink():
            files.append(path)
    return files


def redact(name: str, matched: str) -> str:
    """Never echo a suspected secret or personal identifier into build logs."""
    if name in ("local_macos_user_path", "local_home_path", "local_temp_path",
                "retired_blog_domain", "enterprise_url_in_repo"):
        return matched
    return matched[:4] + "…(redacted)"


def scan_text(label: str, text: str, findings: list[str]) -> None:
    for name, regex in FORBIDDEN_PATTERNS:
        for match in regex.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            findings.append(f"[{name}] in {label}:{line}: matched '{redact(name, match.group(0))}'")

    for match in EMAIL_PATTERN.finditer(text):
        domain = match.group(0).rsplit("@", 1)[1].lower()
        if domain in ALLOWED_EMAIL_DOMAINS or domain.endswith(tuple("." + d for d in ALLOWED_EMAIL_DOMAINS)):
            continue
        line = text.count("\n", 0, match.start()) + 1
        findings.append(f"[email_address] in {label}:{line}: matched '…@{domain}'")


def strip_swift_comments(text: str) -> str:
    """Drops // comments (but not the // in URLs) so documentation may name what the code avoids."""
    lines = []
    for line in text.splitlines():
        lines.append(re.sub(r"(?<!:)//.*$", "", line))
    return "\n".join(lines)


def scan_swift_source(label: str, text: str, findings: list[str]) -> None:
    code = strip_swift_comments(text)
    for token in FORBIDDEN_SOURCE_TOKENS:
        if token in code:
            findings.append(f"[forbidden_api] in {label}: uses '{token}'")


def main() -> int:
    findings: list[str] = []
    use_git = is_git_checkout()

    for req in REQUIRED_FILES:
        if not (ROOT / req).is_file():
            findings.append(f"[missing_required_file] {req}")

    scanned = 0
    for path in get_tracked_and_source_files(use_git):
        rel = path.relative_to(ROOT).as_posix()
        # Binary files are scanned too (lossy decode): embedded build paths must not slip through.
        content = path.read_bytes().decode("utf-8", errors="replace")
        scanned += 1
        scan_text(rel, content, findings)
        if rel.startswith("Sources/") and rel.endswith(".swift"):
            scan_swift_source(rel, content, findings)

    if use_git:
        # Scan full git commit history diff for zero-PII & secret hygiene
        git_log = subprocess.run(
            ["git", "log", "-p", "--", ".", ":!.githooks/pre-commit", ":!scripts/audit_project.py"],
            cwd=ROOT,
            capture_output=True,
            text=True,
            errors="replace",
            check=True,
        )
        scan_text("git_log_history", git_log.stdout, findings)
        history_note = "git history scanned"
    else:
        history_note = "no Git checkout: working tree scanned, history scan skipped"

    if findings:
        print("PLOVREN RC AUDIT FAILED:")
        for item in findings:
            print(f"  - {item}")
        return 1

    print(
        "PLOVREN RC AUDIT PASSED: 0 PII/secret/path findings, 0 forbidden-API findings, "
        f"all required compliance files present ({scanned} files scanned; {history_note})."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
