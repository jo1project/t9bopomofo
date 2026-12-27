#!/usr/bin/env python3
"""Resolve the next App Store MARKETING_VERSION and build number.

Queries App Store Connect (via JWT signed with the .p8 API key using openssl)
to find the highest existing App Store / TestFlight version. If project.yml's
MARKETING_VERSION is less than or equal to the highest ASC version, bumps the
patch segment by 1; if project.yml is already strictly newer, keeps it as-is
so AI/manual bumps and CI never double-bump.
"""

from __future__ import annotations

import argparse
import base64
import functools
import json
import os
import pathlib
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION_RE = re.compile(r"^\d+(?:\.\d+)*$")
MARKETING_VERSION_LINE_RE = re.compile(r'^(?P<prefix>\s*MARKETING_VERSION:\s*")(?P<value>[^"]*)(?P<suffix>")', re.MULTILINE)
BUILD_NUMBER_LINE_RE = re.compile(r'^(?P<prefix>\s*CURRENT_PROJECT_VERSION:\s*")(?P<value>[^"]*)(?P<suffix>")', re.MULTILINE)


def parse_version(raw: str) -> tuple[int, ...] | None:
    s = raw.strip()
    if not s or not VERSION_RE.match(s):
        return None
    return tuple(int(part) for part in s.split("."))


def compare_versions(a: str, b: str) -> int:
    ta = parse_version(a)
    tb = parse_version(b)
    if ta is None or tb is None:
        raise ValueError(f"Invalid version comparison: {a!r} vs {b!r}")
    width = max(len(ta), len(tb))
    pa = ta + (0,) * (width - len(ta))
    pb = tb + (0,) * (width - len(tb))
    if pa < pb:
        return -1
    if pa > pb:
        return 1
    return 0


def bump_patch(version: str) -> str:
    parsed = parse_version(version)
    if parsed is None:
        raise ValueError(f"Invalid version: {version!r}")
    parts = list(parsed)
    while len(parts) < 3:
        parts.append(0)
    parts[-1] += 1
    return ".".join(str(p) for p in parts)


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _read_asn1_len(data: bytes, offset: int) -> tuple[int, int]:
    if offset >= len(data):
        raise ValueError("Truncated ASN.1 length")
    first = data[offset]
    if first < 0x80:
        return first, offset + 1
    num_bytes = first & 0x7F
    if num_bytes == 0 or offset + 1 + num_bytes > len(data):
        raise ValueError("Invalid ASN.1 length encoding")
    length = int.from_bytes(data[offset + 1 : offset + 1 + num_bytes], "big")
    return length, offset + 1 + num_bytes


def der_to_raw_es256(der: bytes) -> bytes:
    """Convert an ASN.1 DER ECDSA P-256 signature to raw 64-byte r||s format."""
    if not der or der[0] != 0x30:
        raise ValueError("DER signature must start with SEQUENCE (0x30)")
    seq_len, pos = _read_asn1_len(der, 1)
    seq_end = pos + seq_len
    if seq_end > len(der):
        raise ValueError("Truncated DER SEQUENCE")

    ints: list[bytes] = []
    for _ in range(2):
        if pos >= seq_end or der[pos] != 0x02:
            raise ValueError("Expected ASN.1 INTEGER (0x02)")
        int_len, val_start = _read_asn1_len(der, pos + 1)
        val_end = val_start + int_len
        if val_end > seq_end:
            raise ValueError("Truncated ASN.1 INTEGER")
        raw_int = der[val_start:val_end].lstrip(b"\x00")
        if len(raw_int) > 32:
            raise ValueError(f"ES256 integer exceeds 32 bytes ({len(raw_int)})")
        ints.append(raw_int.rjust(32, b"\x00"))
        pos = val_end

    if pos != seq_end:
        raise ValueError("Unexpected trailing data in DER signature")
    return ints[0] + ints[1]


def make_asc_jwt(key_id: str, issuer_id: str, key_path: str) -> str:
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": now,
        "exp": now + 600,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        f"{_b64url(json.dumps(header, separators=(',', ':')).encode('utf-8'))}."
        f"{_b64url(json.dumps(payload, separators=(',', ':')).encode('utf-8'))}"
    )
    proc = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signing_input.encode("ascii"),
        check=True,
        capture_output=True,
    )
    raw_sig = der_to_raw_es256(proc.stdout)
    return f"{signing_input}.{_b64url(raw_sig)}"


def _asc_get_json(url: str, token: str) -> dict:
    req = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _fetch_paginated_versions(initial_url: str, attr_name: str, token: str, max_pages: int = 5) -> list[str]:
    versions: list[str] = []
    next_url: str | None = initial_url
    pages = 0
    while next_url and pages < max_pages:
        data = _asc_get_json(next_url, token)
        for item in data.get("data", []):
            attrs = item.get("attributes") or {}
            value = attrs.get(attr_name)
            if isinstance(value, str) and parse_version(value) is not None:
                versions.append(value.strip())
        links = data.get("links") or {}
        nxt = links.get("next")
        next_url = nxt if isinstance(nxt, str) and nxt else None
        pages += 1
    return versions


def fetch_asc_versions(bundle_id: str, token: str) -> list[str]:
    encoded_bundle_id = urllib.parse.quote(bundle_id, safe="")
    apps_url = f"https://api.appstoreconnect.apple.com/v1/apps?filter[bundleId]={encoded_bundle_id}"
    apps_data = _asc_get_json(apps_url, token)
    items = apps_data.get("data") or []
    if not items:
        raise ValueError(f"App not found in App Store Connect for bundleId={bundle_id}")
    app_id = items[0]["id"]

    versions: list[str] = []
    store_url = (
        f"https://api.appstoreconnect.apple.com/v1/apps/{app_id}/appStoreVersions"
        "?fields[appStoreVersions]=versionString&limit=200"
    )
    prerelease_url = (
        f"https://api.appstoreconnect.apple.com/v1/preReleaseVersions"
        f"?filter[app]={app_id}&fields[preReleaseVersions]=version&limit=200"
    )
    versions.extend(_fetch_paginated_versions(store_url, "versionString", token))
    versions.extend(_fetch_paginated_versions(prerelease_url, "version", token))
    return versions


def resolve_version(project_version: str, asc_versions: list[str], override: str = "") -> tuple[str, str | None]:
    valid_asc = [v.strip() for v in asc_versions if parse_version(v) is not None]
    asc_max = max(valid_asc, key=functools.cmp_to_key(compare_versions)) if valid_asc else None

    clean_override = override.strip()
    if clean_override:
        if parse_version(clean_override) is None:
            raise ValueError(f"Invalid override version: {clean_override!r}")
        return clean_override, asc_max

    if parse_version(project_version) is None:
        raise ValueError(f"Invalid project MARKETING_VERSION: {project_version!r}")

    if asc_max is not None and compare_versions(project_version, asc_max) <= 0:
        return bump_patch(asc_max), asc_max
    return project_version.strip(), asc_max


def read_project_versions(text: str) -> tuple[str, int]:
    mv_match = MARKETING_VERSION_LINE_RE.search(text)
    if not mv_match:
        raise ValueError("MARKETING_VERSION not found in project.yml")
    bv_match = BUILD_NUMBER_LINE_RE.search(text)
    if not bv_match:
        raise ValueError("CURRENT_PROJECT_VERSION not found in project.yml")
    return mv_match.group("value").strip(), int(bv_match.group("value").strip())


def apply_to_project_yml(text: str, marketing_version: str, build_number: int) -> str:
    updated = MARKETING_VERSION_LINE_RE.sub(
        lambda m: f"{m.group('prefix')}{marketing_version}{m.group('suffix')}",
        text,
    )
    updated = BUILD_NUMBER_LINE_RE.sub(
        lambda m: f"{m.group('prefix')}{build_number}{m.group('suffix')}",
        updated,
    )
    return updated


def main() -> int:
    parser = argparse.ArgumentParser(description="Resolve next App Store marketing version and build number.")
    parser.add_argument("--project-yml", default="project.yml")
    parser.add_argument("--bundle-id", default="com.jo1project.t9bopomofo")
    parser.add_argument("--key-id", default=os.environ.get("API_KEY_ID", ""))
    parser.add_argument("--issuer-id", default=os.environ.get("ISSUER_ID", ""))
    parser.add_argument("--key-path", default="")
    parser.add_argument("--override-version", default="")
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--github-env", default="")
    args = parser.parse_args()

    project_path = pathlib.Path(args.project_yml)
    text = project_path.read_text(encoding="utf-8")
    project_version, current_build = read_project_versions(text)

    override = args.override_version.strip()
    if override and parse_version(override) is None:
        print(f"ERROR: Invalid --override-version: {override!r}", file=sys.stderr)
        return 1

    key_id = args.key_id.strip()
    issuer_id = args.issuer_id.strip()
    key_path = args.key_path.strip() or (
        str(pathlib.Path.home() / "private_keys" / f"AuthKey_{key_id}.p8") if key_id else ""
    )

    asc_versions: list[str] = []
    if key_id and issuer_id and key_path and pathlib.Path(key_path).is_file():
        try:
            token = make_asc_jwt(key_id, issuer_id, key_path)
            asc_versions = fetch_asc_versions(args.bundle_id, token)
        except (OSError, subprocess.SubprocessError, urllib.error.URLError, ValueError, KeyError, json.JSONDecodeError) as exc:
            print(f"WARNING: Failed to query App Store Connect versions ({exc}); falling back to project.yml.", file=sys.stderr)
    else:
        print("WARNING: App Store Connect credentials missing; falling back to project.yml.", file=sys.stderr)

    resolved_version, asc_max = resolve_version(project_version, asc_versions, override=override)
    new_build = current_build + 1

    if args.apply:
        new_text = apply_to_project_yml(text, resolved_version, new_build)
        project_path.write_text(new_text, encoding="utf-8")

    if args.github_env:
        env_path = pathlib.Path(args.github_env)
        with env_path.open("a", encoding="utf-8") as fh:
            fh.write(f"RESOLVED_MARKETING_VERSION={resolved_version}\n")
            fh.write(f"RESOLVED_BUILD_NUMBER={new_build}\n")

    print(
        f"Resolved version: project.yml={project_version}, asc_max={asc_max or 'N/A'}, "
        f"override={override or 'none'} -> {resolved_version} ({new_build})",
        file=sys.stderr,
    )
    print(f"MARKETING_VERSION={resolved_version}")
    print(f"BUILD_NUMBER={new_build}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
