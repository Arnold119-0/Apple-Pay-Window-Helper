"""Check the published macOS archive without launching an app. 仅校验，不启动应用。"""
from hashlib import sha256
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parent.parent
VERSIONS = (
    "1.0.0", "1.0.1", "1.0.2", "1.1.0", "1.2.0", "1.2.1",
    "2.0.0", "2.1.0", "2.2.0", "2.3.0", "3.0.0", "3.0.1",
    "3.0.2", "3.0.3", "3.0.4", "3.1",
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(version, archive, expected):
    require(archive.stat().st_size < 8_000_000, archive.name)
    require(sha256(archive.read_bytes()).hexdigest() == expected, archive.name)
    base = ROOT / "versions" / version
    source = version != "1.0.0"
    require((base / "build.sh").is_file() == source, f"{version} build script")
    require(bool(list(base.glob("*.swift"))) == source, f"{version} source")
    name = f"Apple Pay Window Helper {version}"
    prefix = name + ".app/Contents/"
    exe = prefix + "MacOS/WindowHelper"
    paths = {exe, prefix + "Info.plist", prefix + "Resources/WindowHelper.icns",
             prefix + "_CodeSignature/CodeResources"}
    with ZipFile(archive) as z, tempfile.TemporaryDirectory() as tmp:
        require(len(z.namelist()) == len(paths) and set(z.namelist()) == paths, archive.name)
        for item in z.infolist():
            mode = item.external_attr >> 16
            require(stat.S_ISREG(mode) and item.file_size < 8_000_000, item.filename)
            require(bool(mode & 0o111) == (item.filename == exe), item.filename)
            out = Path(tmp) / item.filename
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_bytes(z.read(item))
            out.chmod(0o755 if item.filename == exe else 0o644)
        info = plistlib.loads(z.read(prefix + "Info.plist"))
        require(info == plistlib.loads((base / "Info.plist").read_bytes()), version)
        require(info["CFBundleShortVersionString"] == version, version)
        require(info["CFBundleDisplayName"] == name, version)
        require(info["CFBundleExecutable"] == "WindowHelper", version)
        if sys.platform == "darwin":
            program = str(Path(tmp) / exe)
            bundle = str(Path(tmp) / (name + ".app"))
            arch = subprocess.check_output(["/usr/bin/lipo", "-archs", program]).strip()
            require(arch == b"arm64", version)
            subprocess.run(["/usr/bin/codesign", "--verify", "--strict", bundle], check=True)
    print(f"OK  {version}  {expected[:12]}")


def main():
    builds = ROOT / "builds"
    lines = (builds / "SHA256SUMS").read_text().splitlines()
    entries = dict(line.split("  ", 1)[::-1] for line in lines)
    packages = {f"Apple-Pay-Window-Helper-{v}-macOS-arm64.zip": v for v in VERSIONS}
    require(len(lines) == len(packages) and set(entries) == set(packages), "SHA256SUMS")
    require({p.name for p in builds.glob("*.zip")} == set(packages), "ZIP list")
    for filename, version in packages.items():
        verify(version, builds / filename, entries[filename])
    for doc in ROOT.rglob("*.md"):
        for link in re.findall(r"\]\(([^)]+)\)", doc.read_text()):
            path = link.split("#")[0]
            if path and not path.startswith(("https://", "http://")):
                target = (doc.parent / path).resolve()
                require(ROOT in target.parents and target.exists(), f"{doc.name} -> {path}")
    print("Local Markdown links OK")
    if sys.platform != "darwin":
        print("Skipped macOS-only architecture and code signature checks.")


if __name__ == "__main__":
    main()
