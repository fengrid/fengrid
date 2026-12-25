"""QA-gate watchdog (#172): a test that waits forever must be killed within
its timeout budget with a stack dump naming the hung test, instead of a
silent 30-minute stall with zero I/O.

Two layers are pinned:
1. ini wiring — every pytest run gets the watchdog from pyproject.toml
   (timeout=120, thread method; thread method works through C-extension
   calls a signal-based cancel cannot unwind, which is where the observed
   futex_wait stall lives).
2. the watchdog bites — a subprocess run of a hanging test under
   ``--timeout=1`` dies fast, non-zero, and its output names the test.
"""

import pathlib
import subprocess
import sys
import textwrap
import time

import pytest

QT_DIR = pathlib.Path(__file__).resolve().parent.parent
PYPROJECT = QT_DIR / "pyproject.toml"


def test_watchdog_is_configured_in_pyproject():
    """The ini defaults exist and name the thread method (the #172 ask)."""
    assert "pytest-timeout" in PYPROJECT.read_text(), (
        "pytest-timeout missing from pyproject dev group — the watchdog "
        "must be an explicit dev dependency so uv --frozen CI syncs carry it"
    )
    import tomllib

    ini = tomllib.loads(PYPROJECT.read_text())["tool"]["pytest"]["ini_options"]
    assert ini["timeout"] == 120
    assert ini["timeout_method"] == "thread"


def test_timeout_kills_a_hanging_test_and_names_it(tmp_path):
    """The watchdog bites: a test waiting on an Event forever is terminated
    within its 1 s budget and the output identifies the hung test."""
    hang = tmp_path / "test_hang.py"
    hang.write_text(
        textwrap.dedent(
            """
            import threading

            def test_hang_forever():
                # GIL-released wait: exercises the thread-method path a
                # signal-based cancel cannot service either.
                threading.Event().wait()
            """
        )
    )
    t0 = time.monotonic()
    proc = subprocess.run(
        [
            sys.executable,
            "-m",
            "pytest",
            "-q",
            "-p",
            "no:cacheprovider",
            "--timeout=1",
            "--timeout-method=thread",
            str(hang),
        ],
        capture_output=True,
        text=True,
        timeout=120,
        cwd=str(tmp_path),
    )
    elapsed = time.monotonic() - t0

    assert proc.returncode != 0, "a hung test passed the run"
    # Real budget proof: the kill happened at the ~1 s timeout, not at the
    # subprocess-capture timeout above.
    assert elapsed < 30, f"watchdog took {elapsed:.1f}s to fire"
    assert "test_hang_forever" in proc.stdout + proc.stderr, (
        "timeout dump must NAME the hung test (that is the entire point of "
        "#172) — got:\n" + (proc.stdout + proc.stderr)[-2000:]
    )


def test_timeout_plugin_is_active_under_repo_config():
    """pytest-timeout is an installed, active plugin under the repo's own
    pytest config — without it the ini defaults would be silently ignored
    (an unrecognized-option error, not a watchdog)."""
    # Cheapest possible probe: ask the plugin for its registered options in a
    # subprocess of OUR OWN pytest (same venv, same ini), which fails loudly
    # if the plugin is not installed.
    proc = subprocess.run(
        [sys.executable, "-m", "pytest", "--help", "-q"],
        capture_output=True,
        text=True,
        timeout=60,
        cwd=str(QT_DIR),
    )
    assert proc.returncode == 0
    assert "--timeout" in proc.stdout, (
        "pytest-timeout plugin is not active under the repo's pytest config "
        "— ini defaults would be silently ignored"
    )
