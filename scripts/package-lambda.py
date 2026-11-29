#!/usr/bin/env python3
import pathlib
import sys
import zipfile

root = pathlib.Path(__file__).resolve().parents[1]
if len(sys.argv) != 2:
    raise SystemExit("Usage: package-lambda.py DEPENDENCY_DIRECTORY")
dependencies = pathlib.Path(sys.argv[1])
if not (dependencies / "boto3").is_dir():
    raise SystemExit("Install cloud/requirements.txt into the dependency directory first")

with zipfile.ZipFile(root / ".local/function.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    for base in (dependencies, root / "cloud/lambda"):
        for path in sorted(base.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts or path.suffix == ".pyc":
                continue
            if base == dependencies and path.relative_to(base).parts[0] == "bin":
                continue
            info = zipfile.ZipInfo(path.relative_to(base).as_posix(), (2020, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            archive.writestr(info, path.read_bytes())
