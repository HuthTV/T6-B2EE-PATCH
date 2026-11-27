"""Build B2EE.gsc as one script with the B2 core inlined.

gsc-tool cannot pull one .gsc into another (#inline only takes .gsh headers, and a
header may not hold function bodies), so the core's functions are pasted into the
patch before compiling:

    compiled/stage/B2EE.gsc        patch source + core function bodies
    compiled/stage/core/b2core.gsh core macros and strings (from the submodule)
    compiled/stage/core/b2.gsh     B2EE's own core configuration (b2.gsh here)

The core is the git submodule in b2core/ (B2ORG/T6-B2CORE). B2EE.gsc carries the
two #inline lines itself; this script only merges the core's #include lines into the
patch's and appends the core's functions. Output: compiled/t6/B2EE.gsc.

Usage:
    python compile.py [--gsc-tool PATH]

gsc-tool is taken from --gsc-tool, then the GSC_TOOL environment variable, then
gsc-tool.exe in this folder or its parent, then PATH.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PATCH = "B2EE.gsc"
CONFIG = "b2.gsh"
CORE_DIR = ROOT / "b2core" / "core"
STAGE = ROOT / "compiled" / "stage"
OUTPUT = ROOT / "compiled" / "t6" / PATCH


def fail(message: str) -> None:
    sys.exit(f"compile: {message}")


def find_gsc_tool(explicit: str | None) -> Path:
    candidates = [explicit, os.environ.get("GSC_TOOL"), str(ROOT / "gsc-tool.exe"), str(ROOT.parent / "gsc-tool.exe"),
                  shutil.which("gsc-tool"), shutil.which("gsc-tool.exe")]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return Path(candidate).resolve()
    fail("gsc-tool not found, pass --gsc-tool PATH or set GSC_TOOL")
    raise AssertionError


def read_lines(path: Path) -> list[str]:
    # split on \n only: the core's crc32 table holds \x0b and \x0c inside string literals
    return path.read_text(encoding="utf-8").replace("\r\n", "\n").split("\n")


def merge(patch: list[str], core: list[str]) -> list[str]:
    patch_includes = [line for line in patch if line.startswith("#include")]
    extra = [line for line in core if line.startswith("#include") and line not in patch_includes]
    body = [line for line in core if not line.startswith(("#include", "#inline"))]
    out = []
    for line in patch:
        out.append(line)
        if extra and line == patch_includes[-1]:
            out.extend(extra)
    banner = ["", "/*", " " + "*" * 70, " " + " B2 CORE (b2core submodule, inlined by compile.py) ".center(70, "*"), " " + "*" * 70, "*/", ""]
    return out + banner + body


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--gsc-tool", help="path to gsc-tool")
    args = parser.parse_args()

    if not (CORE_DIR / "b2core.gsc").is_file():
        fail("core missing, run: git submodule update --init")
    tool = find_gsc_tool(args.gsc_tool)

    if STAGE.exists():
        shutil.rmtree(STAGE)
    (STAGE / "core").mkdir(parents=True)
    shutil.copy2(CORE_DIR / "b2core.gsh", STAGE / "core" / "b2core.gsh")
    shutil.copy2(ROOT / CONFIG, STAGE / "core" / "b2.gsh")

    patch = read_lines(ROOT / PATCH)
    if not any(line.startswith("#inline core\\b2core") for line in patch):
        fail(f"{PATCH} must contain #inline core\\b2; and #inline core\\b2core;")
    (STAGE / PATCH).write_bytes("\r\n".join(merge(patch, read_lines(CORE_DIR / "b2core.gsc"))).encode("utf-8"))

    if OUTPUT.exists():
        OUTPUT.unlink()
    proc = subprocess.run([str(tool), "-m", "comp", "-g", "t6", "-s", "pc", "-w", ".", PATCH],
                          cwd=STAGE, capture_output=True, text=True)
    output = (proc.stdout + proc.stderr).strip()
    compiled = STAGE / "compiled" / "t6" / PATCH
    if proc.returncode != 0 or "[ERROR]" in output or not compiled.is_file() or compiled.stat().st_size == 0:
        fail(f"compiling {PATCH} failed:\n{output}")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(compiled, OUTPUT)
    core_rev = subprocess.run(["git", "-C", str(CORE_DIR.parent), "rev-parse", "--short", "HEAD"],
                              capture_output=True, text=True).stdout.strip() or "unknown"
    print(f"compiled {OUTPUT.relative_to(ROOT)} ({OUTPUT.stat().st_size} bytes, core {core_rev})")


if __name__ == "__main__":
    main()
