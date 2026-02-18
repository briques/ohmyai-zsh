#!/usr/bin/env python3
"""
ohmyai setup - ensures jq, curl, and fzf are installed.
Run: python3 setup.py
"""
import shutil
import subprocess
import sys
import platform

DEPS = ["jq", "curl", "fzf"]


def check(dep: str) -> bool:
    return shutil.which(dep) is not None


def install_macos(dep: str) -> bool:
    if dep == "curl":
        return True  # curl is built-in on macOS
    try:
        subprocess.run(
            ["brew", "install", dep],
            check=True,
            capture_output=True,
            text=True,
        )
        return True
    except (subprocess.CalledProcessError, FileNotFoundError):
        return False


def install_linux(dep: str) -> bool:
    try:
        subprocess.run(
            ["sudo", "apt-get", "install", "-y", dep],
            check=True,
            capture_output=True,
            text=True,
        )
        return True
    except (subprocess.CalledProcessError, FileNotFoundError):
        try:
            subprocess.run(
                ["sudo", "dnf", "install", "-y", dep],
                check=True,
                capture_output=True,
                text=True,
            )
            return True
        except (subprocess.CalledProcessError, FileNotFoundError):
            return False


def main() -> int:
    missing = [d for d in DEPS if not check(d)]
    if not missing:
        print("✓ All dependencies installed: jq, curl, fzf")
        return 0

    system = platform.system()
    if system == "Darwin":
        if not shutil.which("brew"):
            print("Error: Homebrew required. Install from https://brew.sh")
            return 1
        installer = install_macos
    elif system == "Linux":
        installer = install_linux
    else:
        print(f"Unsupported OS: {system}. Install manually: {', '.join(missing)}")
        return 1

    for dep in missing:
        if dep == "curl" and system == "Darwin":
            print("Note: curl is built-in on macOS, skipping.")
            continue
        print(f"Installing {dep}...")
        if installer(dep):
            print(f"  ✓ {dep} installed")
        else:
            print(f"  ✗ Failed to install {dep}")
            return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
