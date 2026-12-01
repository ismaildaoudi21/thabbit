#!/usr/bin/env python3
"""Build-time workaround for the iOS ONNX Runtime Swift package.

flutter_onnxruntime 1.8.3 depends on masicai/onnxruntime-swift-package-manager
1.23.1. Besides the ONNX Runtime binary the app links, that package declares an
`onnxruntime_extensions` binary hosted on download.onnxruntime.ai. The app never
uses it, but Xcode downloads every binary target in the package graph, and since
2026-11-21 that host serves a certificate for *.azureedge.net only, so package
resolution fails with "The certificate for this server is invalid".

This script clones the same tagged package (verified by commit), keeps only the
`onnxruntime` product, and points the plugin's Package.swift at that local copy.
The ONNX Runtime binary is still the pinned, checksummed GitHub release asset.

Run it after `flutter pub get` and before `flutter build ios` / `flutter build ipa`.
Remove it and its CI steps once download.onnxruntime.ai serves a valid
certificate again, or when flutter_onnxruntime no longer pulls in the extensions.
"""

import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import urllib.parse
import urllib.request

ORT_REPO = "https://github.com/masicai/onnxruntime-swift-package-manager.git"
ORT_TAG = "1.23.1"
ORT_COMMIT = "57f28b1fdd6fe33585370b146a46c597d6750953"

# The plugin refers to the product by package identity, which for a path
# dependency is the directory name, so keep the repository's name.
LOCAL_DIR = "onnxruntime-swift-package-manager"
REMOTE_DEPENDENCY = (
    '.package(url: "https://github.com/masicai/onnxruntime-swift-package-manager", '
    'exact: "1.23.1")'
)
LOCAL_DEPENDENCY = f'.package(path: "{LOCAL_DIR}")'

# Same as the upstream manifest at ORT_COMMIT, minus the extensions product,
# the extensions targets and the test targets.
TRIMMED_MANIFEST = """// swift-tools-version: 5.9

// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License.
//
// Trimmed by tools/ios/use_local_onnxruntime_spm.py (Thabbit): only the
// onnxruntime product, without the unused onnxruntime_extensions binary.

import PackageDescription

let package = Package(
    name: "onnxruntime",
    platforms: [.iOS(.v15),
                .macOS(.v14)],
    products: [
        .library(name: "onnxruntime",
                 type: .static,
                 targets: ["OnnxRuntimeBindings"]),
    ],
    dependencies: [],
    targets: [
        .target(name: "OnnxRuntimeBindings",
                dependencies: ["onnxruntime"],
                path: "objectivec",
                exclude: ["ReadMe.md", "format_objc.sh", "test", "docs",
                            "ort_checkpoint.mm",
                            "ort_checkpoint_internal.h",
                            "ort_training_session_internal.h",
                            "ort_training_session.mm",
                            "include/ort_checkpoint.h",
                            "include/ort_training_session.h",
                            "include/onnxruntime_training.h"],
                cxxSettings: [
                    .define("SPM_BUILD"),
                ]),
        .binaryTarget(name: "onnxruntime",
                      url: "https://github.com/masicai/onnxruntime-swift-package-manager/releases/download/1.23.1/onnxruntime-libs-1.23.0.zip",
                      checksum: "4bd86356e2d5aab1b8ece609bb9caa63161a6d79d21244da007f9fda6830ff3b"),
    ],
    cxxLanguageStandard: .cxx17
)
"""


def remove_tree(path: pathlib.Path) -> None:
    """rmtree that also deletes read-only files (git pack files on Windows)."""

    def make_writable(function, target, _info):
        os.chmod(target, stat.S_IWRITE)
        function(target)

    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=make_writable)
    else:
        shutil.rmtree(path, onerror=make_writable)


def plugin_package_dir(project: pathlib.Path) -> pathlib.Path:
    config_path = project / ".dart_tool" / "package_config.json"
    if not config_path.is_file():
        sys.exit(f"{config_path} is missing: run `flutter pub get` first.")
    config = json.loads(config_path.read_text(encoding="utf-8"))
    for package in config["packages"]:
        if package["name"] == "flutter_onnxruntime":
            root_uri = package["rootUri"]
            if root_uri.startswith("file:"):
                root = pathlib.Path(
                    urllib.request.url2pathname(urllib.parse.urlparse(root_uri).path)
                )
            else:  # relative to .dart_tool/
                root = (config_path.parent / root_uri).resolve()
            return root / "ios" / "flutter_onnxruntime"
    sys.exit("flutter_onnxruntime is not in .dart_tool/package_config.json.")


def main() -> None:
    project = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
    package_dir = plugin_package_dir(project)
    manifest = package_dir / "Package.swift"
    text = manifest.read_text(encoding="utf-8")
    if REMOTE_DEPENDENCY in text:
        text = text.replace(REMOTE_DEPENDENCY, LOCAL_DEPENDENCY)
    elif LOCAL_DEPENDENCY not in text:
        sys.exit(
            f"{manifest} no longer pins masicai/onnxruntime-swift-package-manager "
            f"{ORT_TAG}. The plugin changed: check whether this workaround is still needed."
        )

    local = package_dir / LOCAL_DIR
    if local.exists():
        remove_tree(local)
    subprocess.run(
        ["git", "-c", "advice.detachedHead=false", "clone", "--quiet", "--depth", "1",
         "--branch", ORT_TAG, ORT_REPO, str(local)],
        check=True,
    )
    head = subprocess.run(
        ["git", "-C", str(local), "rev-parse", "HEAD"],
        check=True, capture_output=True, text=True,
    ).stdout.strip()
    if head != ORT_COMMIT:
        sys.exit(f"{ORT_REPO} tag {ORT_TAG} is at {head}, expected {ORT_COMMIT}.")
    remove_tree(local / ".git")

    (local / "Package.swift").write_bytes(TRIMMED_MANIFEST.encode("utf-8"))
    manifest.write_bytes(text.encode("utf-8"))
    print(f"flutter_onnxruntime now uses {local} (no onnxruntime_extensions binary).")


if __name__ == "__main__":
    main()
