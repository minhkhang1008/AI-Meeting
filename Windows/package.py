"""Build and verify a portable Windows x64 release with the same model as setup.sh."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import urllib.request
import zipfile

root = Path(__file__).resolve().parent.parent
setup = (root / "scripts/setup.sh").read_text(encoding="utf-8")
source = re.search(r"^source=(https://huggingface.co/\S+)", setup, re.M)[1]
files = dict(re.findall(r'^fetch ([a-f0-9]{64}) "\$model/([^"]+)"', setup, re.M))
if len(files) != 4:
    raise RuntimeError("Check model manifest in setup.sh")

def valid(path, digest):
    if not path.is_file():
        return False
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest() == digest

cache = Path.home() / "Library/Application Support/AI Meeting/models/gipformer1.5-68M-rnnt"
if not cache.is_dir():
    cache = root / "vendor/gipformer1.5-68M-rnnt"
    cache.mkdir(parents=True, exist_ok=True)
dist = root / "dist"
dist.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=dist) as tmp:
    app = Path(tmp) / "AI-Meeting-Windows"
    subprocess.run(["dotnet", "publish", str(root / "Windows/AIMeeting.csproj"), "-c", "Release",
                    "--self-contained", "true", "-o", str(app)], check=True)
    model = app / "model"
    model.mkdir()
    for digest, name in files.items():
        path = cache / name
        if not valid(path, digest):
            part = path.with_suffix(".part")
            urllib.request.urlretrieve(f"{source}/{name}", part)
            if not valid(part, digest):
                raise RuntimeError(f"Invalid download: {name}")
            os.replace(part, path)
        shutil.copyfile(path, model / name)
    shutil.copyfile(root / "Windows/README.md", app / "HUONG_DAN.txt")
    shutil.copyfile(root / "THIRD_PARTY.md", app / "Licenses.txt")
    shutil.copytree(root / "Windows/Licenses", app / "Licenses")
    archive = Path(tmp) / "AI-Meeting-Windows-x64.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as out:
        for item in app.rglob("*"):
            if item.is_file() and item.suffix != ".pdb":
                out.write(item, item.relative_to(tmp))
    with zipfile.ZipFile(archive) as release:
        for file in ["AIMeeting.exe", "sherpa-onnx-c-api.dll", "onnxruntime.dll", "UIAutomationClient.dll", "System.Security.Cryptography.ProtectedData.dll", "model/encoder.onnx"]:
            release.getinfo(f"{app.name}/{file}")
        if release.testzip() is not None:
            raise RuntimeError("Invalid ZIP")
    print(archive.replace(dist / archive.name))
