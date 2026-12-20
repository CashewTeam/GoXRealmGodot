"""Install only the official Godot 4.8 files needed by this runner."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

# godotengine/godot-builds, 4.8-stable SHA512-SUMS.txt
HASHES = {
    "export_templates.tpz": "1a9f118018565249d83751c9278940b08c1c00bf5c02951a55741a122cefed497fe7178832ec3818b3887f7adab03b0e4f07b0526080325292d2a08679f7e307",
    "win64.exe.zip": "77434f7784af1cdec189904028a8ba1fe491c101d95eed480f9fe09d960eb33c06bd1115b03f5ad70a644315973b869296eb1cc9b8be45940b0acce4a0dd9b7a",
    "macos.arm64.zip": "3df1db4f3b3ecfaf9d759166e3129881a3cf88e3c2ad9190cbd6d7831c42826aa13aa468e71d83c27368c6fabd0f5689b6902ce3ce350e60a04ac081ae8991b5",
}
TEMP = Path(os.environ["RUNNER_TEMP"]) / "godot-4.8"


def download(suffix):
    name = "Godot_v4.8-stable_" + suffix
    url = "https://github.com/godotengine/godot-builds/releases/download/4.8-stable/" + name
    path = TEMP / name
    subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", str(path), url], check=True)
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha512").hexdigest()
    if digest != HASHES[suffix]:
        raise ValueError(f"Checksum mismatch for {name}")
    return path


def install(target):
    TEMP.mkdir(parents=True, exist_ok=True)
    if target == "macos":
        archive = download("macos.arm64.zip")
        subprocess.run(["ditto", "-x", "-k", archive, TEMP], check=True)
        editor = next(TEMP.glob("*.app/Contents/MacOS/Godot"))
        settings = Path.home() / "Library/Application Support/Godot"
        template = "macos.zip"
    else:
        with zipfile.ZipFile(download("win64.exe.zip")) as archive:
            archive.extractall(TEMP)
        editor = next(TEMP.glob("*_console.exe"))
        settings = Path(os.environ["APPDATA"]) / "Godot"
        template = "android_source.zip" if target == "quest" else "windows_release_x86_64.exe"

    templates = settings / "export_templates/4.8.stable"
    templates.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(download("export_templates.tpz")) as archive:
        with archive.open("templates/" + template) as src, (templates / template).open("wb") as dst:
            shutil.copyfileobj(src, dst)
    if target == "quest":
        java = Path(os.environ["JAVA_HOME"]).as_posix()
        sdk = Path(os.environ["ANDROID_HOME"]).as_posix()
        (settings / "editor_settings-4.8.tres").write_text(
            '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
            f'export/android/java_sdk_path = "{java}"\n'
            f'export/android/android_sdk_path = "{sdk}"\n',
            encoding="utf-8",
        )
    with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as env:
        print(f"GODOT={editor}", file=env)


if __name__ == "__main__":
    install(sys.argv[1])
