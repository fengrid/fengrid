"""build-windows.ps1 must be pure ASCII.

Windows PowerShell 5.1 (the `shell: powershell` the CI build step uses)
reads UTF-8-without-BOM scripts in the system's ANSI codepage. A multi-byte
character inside a code string decodes into bytes that can include 0x94 /
0x93 (curly quotes in cp1252), which PowerShell accepts as string
DELIMITERS - so an em-dash in a throw message silently terminates the
string mid-expression and the whole script fails to parse (found in
CI on #175: both Windows matrix rows died at parse while every other
target was green).

Recurrence guard: fail any tracked .ps1 that is not pure ASCII. Comments
are included on purpose - they are byte-mangled too, and clean ASCII keeps
the file safe under any legacy codepage.
"""

from pathlib import Path

import pytest

_REPO_ROOT = Path(__file__).resolve().parents[2]


def _tracked_ps1_files():
    import subprocess

    out = subprocess.run(
        ["git", "ls-files", "*.ps1"],
        cwd=_REPO_ROOT,
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return [line.strip() for line in out.splitlines() if line.strip()]


@pytest.mark.parametrize("relpath", _tracked_ps1_files())
def test_ps1_is_pure_ascii(relpath):
    path = _REPO_ROOT / relpath
    assert path.exists(), f"tracked file missing: {relpath}"
    data = path.read_bytes()
    bad = [(i, b) for i, b in enumerate(data) if b > 0x7F]
    assert not bad, (
        f"{relpath} contains non-ASCII bytes at offsets "
        f"{[off for off, _ in bad][:10]} - Windows PowerShell 5.1 reads "
        "this file in an ANSI codepage; curly-quote bytes can terminate "
        "code strings mid-expression. Use ASCII (write '-' not an em-dash)."
    )
