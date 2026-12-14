#!/usr/bin/env python3
"""Verify release APK signing, manifest metadata, and DEX plugin integrity."""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

EXPECTED_RELEASE_SHA256 = (
    "6ffc4372ce67c7372726bf8975abc3f1b612d5fb45849ae3d04d9b9f307c73e9"
)

REQUIRED_PLUGINS = [
    "FlutterSecureStoragePlugin",
    "SqflitePlugin",
    "VideoPlayerPlugin",
    "FlutterLocalNotificationsPlugin",
    "InAppWebViewFlutterPlugin",
    "WorkmanagerPlugin",
    "UrlLauncherPlugin",
    "SharePlusPlugin",
    "ConnectivityPlugin",
    "ImagePickerPlugin",
    "PackageInfoPlugin",
    "FFmpegKitFlutterPlugin",
]


def _find_build_tool(name: str) -> str:
    sdk_root = Path(
        os.environ.get(
            "ANDROID_HOME",
            os.environ.get("ANDROID_SDK_ROOT", Path.home() / "Library/Android/sdk"),
        )
    )
    build_tools = sdk_root / "build-tools"
    if not build_tools.is_dir():
        raise FileNotFoundError(f"Android build-tools directory not found: {build_tools}")
    versions = sorted(p for p in build_tools.iterdir() if p.is_dir())
    for version_dir in reversed(versions):
        candidate = version_dir / name
        if candidate.is_file():
            return str(candidate)
    raise FileNotFoundError(f"{name} not found under {build_tools}")


def _build_env() -> dict[str, str]:
    env = os.environ.copy()
    java_home = env.get(
        "JAVA_HOME",
        "/Applications/Android Studio.app/Contents/jbr/Contents/Home",
    )
    if Path(java_home).is_dir():
        env["JAVA_HOME"] = java_home
        env["PATH"] = f"{java_home}/bin:{env.get('PATH', '')}"
    return env


def _run(cmd: list[str], env: dict[str, str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        env=env,
        text=True,
        capture_output=True,
        check=False,
    )


def verify_apk(
    apk_path: Path,
    *,
    expect_release_cert: bool,
    expect_version_name: str | None,
    expect_version_code: str | None,
    apksigner: str,
    aapt2: str,
    dexdump: str,
    env: dict[str, str],
) -> tuple[bool, list[str]]:
    errors: list[str] = []

    if not apk_path.is_file():
        return False, [f"File not found: {apk_path}"]

    # 1. Signature verification.
    sig = _run([apksigner, "verify", "--print-certs", str(apk_path)], env)
    sig_out = f"{sig.stdout}\n{sig.stderr}"
    if sig.returncode != 0:
        errors.append(f"apksigner failed: {sig_out.strip()}")
    if expect_release_cert and EXPECTED_RELEASE_SHA256 not in sig_out:
        errors.append(
            f"missing expected release SHA-256 ({EXPECTED_RELEASE_SHA256[:12]}...)"
        )

    # 2. Badging / version / non-debuggable check.
    badging = _run([aapt2, "dump", "badging", str(apk_path)], env)
    if badging.returncode != 0:
        errors.append(f"aapt2 failed: {badging.stderr.strip()}")
    else:
        first_line = badging.stdout.splitlines()[0] if badging.stdout else ""
        ver_name_m = re.search(r"versionName='([^']*)'", first_line)
        ver_code_m = re.search(r"versionCode='([^']*)'", first_line)
        actual_name = ver_name_m.group(1) if ver_name_m else None
        actual_code = ver_code_m.group(1) if ver_code_m else None
        if expect_version_name and actual_name != expect_version_name:
            errors.append(
                f"versionName={actual_name!r}, expected {expect_version_name!r}"
            )
        if expect_version_code:
            base = int(expect_version_code)
            allowed = {str(base), str(1000 + base), str(2000 + base), str(4000 + base)}
            if actual_code not in allowed:
                errors.append(
                    f"versionCode={actual_code!r}, expected one of {sorted(allowed)}"
                )
        if "application-debuggable" in badging.stdout:
            errors.append("application-debuggable flag is present in release APK")

    # 3. Inspect DEX bytecode for GeneratedPluginRegistrant and plugins.
    with zipfile.ZipFile(apk_path) as zf:
        dex_names = sorted(
            n for n in zf.namelist() if re.fullmatch(r"classes\d*\.dex", n)
        )
        if not dex_names:
            errors.append("no classes*.dex found in APK")
            return False, errors

        dex_bytes_list = [zf.read(n) for n in dex_names]
        combined_bytes = b"".join(dex_bytes_list)

        has_registrant_class = False
        has_register_with = False
        with tempfile.TemporaryDirectory(prefix="verify_apk_") as tmpdir:
            for idx, data in enumerate(dex_bytes_list):
                dex_file = Path(tmpdir) / f"classes_{idx}.dex"
                dex_file.write_bytes(data)
                if b"Lio/flutter/plugins/GeneratedPluginRegistrant;" not in data:
                    continue
                dump = _run([dexdump, str(dex_file)], env)
                if dump.returncode != 0:
                    errors.append(f"dexdump failed on {dex_names[idx]}: {dump.stderr.strip()}")
                    continue
                class_marker = "Class descriptor  : 'Lio/flutter/plugins/GeneratedPluginRegistrant;'"
                if class_marker in dump.stdout:
                    has_registrant_class = True
                    # Inspect the GeneratedPluginRegistrant class section.
                    section = dump.stdout.split(class_marker, 1)[1].split(
                        "Class descriptor  :", 1
                    )[0]
                    if "name          : 'registerWith'" in section:
                        has_register_with = True

        if not has_registrant_class:
            errors.append("missing class Lio/flutter/plugins/GeneratedPluginRegistrant; in DEX")
        elif not has_register_with:
            errors.append("GeneratedPluginRegistrant missing registerWith method in DEX")

        missing_plugins = [
            p for p in REQUIRED_PLUGINS if p.encode("ascii") not in combined_bytes
        ]
        if missing_plugins:
            errors.append(f"missing plugins in DEX: {', '.join(missing_plugins)}")

        integ_hits = combined_bytes.count(b"IntegrationTestPlugin")
        if integ_hits != 0:
            errors.append(f"IntegrationTestPlugin found in release DEX ({integ_hits} hits)")

    return len(errors) == 0, errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apks", nargs="+", type=Path, help="APK paths to verify")
    parser.add_argument(
        "--expect-release-cert",
        action="store_true",
        help="Require production release keystore SHA-256",
    )
    parser.add_argument("--expect-version-name", default=None)
    parser.add_argument("--expect-version-code", default=None)
    args = parser.parse_args()

    env = _build_env()
    apksigner = _find_build_tool("apksigner")
    aapt2 = _find_build_tool("aapt2")
    dexdump = _find_build_tool("dexdump")

    all_ok = True
    for apk in args.apks:
        ok, errs = verify_apk(
            apk,
            expect_release_cert=args.expect_release_cert,
            expect_version_name=args.expect_version_name,
            expect_version_code=args.expect_version_code,
            apksigner=apksigner,
            aapt2=aapt2,
            dexdump=dexdump,
            env=env,
        )
        status = "PASS" if ok else "FAIL"
        print(f"[{status}] {apk}")
        for err in errs:
            print(f"       - {err}")
        if not ok:
            all_ok = False

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())
