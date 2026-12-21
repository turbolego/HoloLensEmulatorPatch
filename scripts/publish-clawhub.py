#!/usr/bin/env python3
"""Release the HoloLens 1 emulator skill to ClawHub."""
import argparse
import hashlib
import json
import os
import re
import sys
import time
import uuid
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent.parent
SKILL_DIR = ROOT / ".github" / "skills" / "hololens-1-emulator"
SKILL_FILE = SKILL_DIR / "SKILL.md"
SLUG = "hololens-1-emulator"
OWNER = "turbolego"
REGISTRY = "https://clawhub.ai"
SEMVER = re.compile(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)")


def read_version() -> str:
    text = SKILL_FILE.read_text()
    frontmatter = re.match(r"\A---\n(.*?)\n---(?:\n|$)", text, re.DOTALL)
    if not frontmatter:
        raise SystemExit("SKILL.md is missing YAML frontmatter.")
    metadata = re.search(
        r"(?m)^metadata:\s*\n((?:[ \t]+[^\n]*\n?)*)", frontmatter.group(1)
    )
    version = (
        re.search(r"(?m)^  version: ([^\s]+)\s*$", metadata.group(1))
        if metadata
        else None
    )
    if not version or not SEMVER.fullmatch(version.group(1)):
        raise SystemExit("SKILL.md metadata.version must use MAJOR.MINOR.PATCH.")
    return version.group(1)


def replace_version(version: str) -> None:
    if not SEMVER.fullmatch(version):
        raise SystemExit(f"Invalid semantic version: {version}")
    text = SKILL_FILE.read_text()
    updated, count = re.subn(
        r"(?m)^(  version: )[^\s]+$",
        rf"\g<1>{version}",
        text,
        count=1,
    )
    if count != 1:
        raise SystemExit("Could not update SKILL.md metadata.version.")
    SKILL_FILE.write_text(updated)


def token() -> str:
    value = os.environ.get("CLAWHUB_TOKEN", "").strip()
    if not value:
        raise SystemExit("Set the CLAWHUB_TOKEN GitHub Actions secret.")
    return value


def api_call(
    method: str,
    path: str,
    body: dict | None = None,
    auth: bool = True,
    allow_not_found: bool = False,
):
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Accept": "application/json"}
    if body is not None:
        headers["Content-Type"] = "application/json"
    if auth:
        headers["Authorization"] = f"Bearer {token()}"
    request = Request(REGISTRY.rstrip("/") + path, data=data, method=method, headers=headers)
    attempts = 4 if method == "GET" else 1
    for attempt in range(1, attempts + 1):
        try:
            with urlopen(request, timeout=60) as response:
                raw = response.read()
            break
        except HTTPError as error:
            if error.code == 404 and allow_not_found:
                return None
            detail = error.read().decode(errors="replace")[:500]
            message = f"ClawHub API {method} {path} returned HTTP {error.code}: {detail}"
            if method != "GET" or error.code not in {429, 500, 502, 503, 504} or attempt == attempts:
                raise SystemExit(message) from error
        except (URLError, TimeoutError) as error:
            message = f"Could not reach ClawHub API: {error}"
            if method != "GET" or attempt == attempts:
                raise SystemExit(message) from error
        print(f"{message}; retrying ({attempt}/{attempts - 1})", flush=True)
        time.sleep(5 * attempt)
    if not raw:
        return {}
    try:
        return json.loads(raw)
    except json.JSONDecodeError as error:
        raise SystemExit(f"ClawHub API {method} {path} returned invalid JSON.") from error


def publication(version: str) -> dict:
    path = (
        f"/api/v1/skills/{quote(SLUG, safe='')}/versions/{quote(version, safe='')}"
        f"/publication?{urlencode({'ownerHandle': OWNER})}"
    )
    data = api_call("GET", path, allow_not_found=True)
    if data is None:
        return {}
    result = data.get("publication") if isinstance(data, dict) else None
    if not isinstance(result, dict) or result.get("version") != version:
        raise SystemExit(f"ClawHub returned an invalid publication record: {data}")
    return data


def remote_versions() -> list[str]:
    path = f"/api/v1/skills/{quote(SLUG, safe='')}/versions"
    versions = []
    seen_cursors = set()
    while True:
        data = api_call("GET", path, auth=False, allow_not_found=True)
        if data is None:
            if not versions:
                return []
            raise SystemExit("ClawHub version history disappeared during pagination.")
        items = data.get("items")
        if not isinstance(items, list):
            raise SystemExit("ClawHub returned an invalid version list.")
        for item in items:
            version = item.get("version") if isinstance(item, dict) else None
            if not isinstance(version, str) or not SEMVER.fullmatch(version):
                raise SystemExit(f"ClawHub returned an invalid version: {item!r}")
            versions.append(version)
        cursor = data.get("nextCursor")
        if cursor is None:
            return versions
        if not isinstance(cursor, str) or not cursor or cursor in seen_cursors:
            raise SystemExit("ClawHub returned an invalid pagination cursor.")
        seen_cursors.add(cursor)
        path = (
            f"/api/v1/skills/{quote(SLUG, safe='')}/versions?"
            f"{urlencode({'cursor': cursor})}"
        )


def next_version() -> str:
    current = read_version()
    recorded = publication(current)
    if recorded and recorded.get("publication", {}).get("stage") != "published":
        raise SystemExit(
            f"ClawHub already has {SLUG} {current} pending or blocked publication; "
            "retry that version with bump_version=false before creating another release."
        )
    current_parts = tuple(map(int, current.split(".")))
    versions = remote_versions()
    remote_parts = [tuple(map(int, version.split("."))) for version in versions]
    highest = max([current_parts, *remote_parts])
    if recorded or current in versions or current_parts <= max(remote_parts, default=(0, 0, 0)):
        return f"{highest[0]}.{highest[1]}.{highest[2] + 1}"
    return current


def skill_files() -> list[tuple[str, bytes]]:
    files = []
    for path in sorted(SKILL_DIR.rglob("*")):
        if path.is_file() and not any(part.startswith(".") for part in path.relative_to(SKILL_DIR).parts):
            files.append((path.relative_to(SKILL_DIR).as_posix(), path.read_bytes()))
    if not any(path == "SKILL.md" for path, _ in files):
        raise SystemExit("The ClawHub bundle must contain SKILL.md.")
    return files


def build_payload(version: str, files: list[tuple[str, bytes]]) -> dict:
    return {
        "slug": SLUG,
        "displayName": "HoloLens 1 Patched Emulator",
        "version": version,
        "changelog": "",
        "acceptLicenseTerms": True,
        "tags": ["latest"],
        "categories": ["development"],
        "topics": ["hololens", "mixed-reality", "windows-development"],
        "files": [
            {
                "path": path,
                "size": len(content),
                "sha256": hashlib.sha256(content).hexdigest(),
            }
            for path, content in files
        ],
    }


def upload(version: str, files: list[tuple[str, bytes]], payload: dict) -> None:
    boundary = f"----ClawHubUpload{uuid.uuid4().hex[:12]}"
    body = bytearray()

    def add(value: str | bytes) -> None:
        body.extend(value.encode() if isinstance(value, str) else value)

    add(f"--{boundary}\r\n")
    add('Content-Disposition: form-data; name="payload"\r\n')
    add("Content-Type: application/json\r\n\r\n")
    add(json.dumps(payload, separators=(",", ":")))
    add("\r\n")
    for path, content in files:
        add(f"--{boundary}\r\n")
        add(f'Content-Disposition: form-data; name="files"; filename="{path}"\r\n')
        add("Content-Type: application/octet-stream\r\n\r\n")
        add(content)
        add("\r\n")
    add(f"--{boundary}--\r\n")

    request = Request(
        f"{REGISTRY}/api/v1/skills",
        data=bytes(body),
        method="POST",
        headers={
            "Authorization": f"Bearer {token()}",
            "Accept": "application/json",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
    )
    try:
        with urlopen(request, timeout=120) as response:
            raw = response.read()
    except HTTPError as error:
        detail = error.read().decode(errors="replace")[:1000]
        raise SystemExit(f"ClawHub upload failed with HTTP {error.code}: {detail}") from error
    except (URLError, TimeoutError) as error:
        raise SystemExit(f"ClawHub upload failed: {error}") from error
    try:
        result = json.loads(raw)
    except json.JSONDecodeError as error:
        raise SystemExit("ClawHub upload returned invalid JSON.") from error
    if not isinstance(result, dict) or not result.get("ok") or result.get("version", version) != version:
        raise SystemExit(f"ClawHub rejected or mismatched the upload: {result}")
    status = result.get("publicationStatus", result.get("status"))
    if status not in {"pending", "published"}:
        raise SystemExit(f"Unexpected ClawHub publication status: {status!r}")
    print(f"ClawHub accepted {SLUG} {version} ({status}).")


def wait_until_published(version: str, timeout: int = 600) -> None:
    deadline = time.monotonic() + timeout
    path = (
        f"/api/v1/skills/{quote(SLUG, safe='')}/versions/{quote(version, safe='')}"
        f"/publication?{urlencode({'ownerHandle': OWNER})}"
    )
    while True:
        data = api_call("GET", path)
        state = data.get("publication", {})
        stage = state.get("stage")
        print(f"ClawHub publication stage: {stage}")
        if state.get("version") != version:
            raise SystemExit(f"ClawHub returned the wrong publication version: {state}")
        if stage == "published":
            return
        if stage in {"failed", "blocked", "expired", "unavailable"}:
            raise SystemExit(f"ClawHub could not publish {version}: {state}")
        if stage in {"checks_failed", "checks_incomplete"} and not state.get("retrying"):
            raise SystemExit(f"ClawHub publication checks failed for {version}: {state}")
        if stage not in {
            "pending_checks", "checks_failed", "checks_incomplete",
            "ready_to_finalize", "finalizing",
        }:
            raise SystemExit(f"Unknown ClawHub publication stage: {stage!r}")
        if time.monotonic() >= deadline:
            raise SystemExit(f"ClawHub publication is still {stage!r}: {state}")
        time.sleep(10)


def sync_latest(version: str, timeout: int = 120) -> None:
    api_call(
        "POST",
        f"/api/v1/skills/{quote(SLUG, safe='')}/tags/latest",
        {"version": version},
    )
    deadline = time.monotonic() + timeout
    while True:
        data = api_call(
            "GET", f"/api/v1/skills/{quote(SLUG, safe='')}", auth=False
        )
        live = (data.get("latestVersion") or {}).get("version")
        latest = (data.get("skill") or {}).get("tags", {}).get("latest")
        if live == version and latest == version:
            print(f"Verified ClawHub live version and latest tag: {version}.")
            return
        if time.monotonic() >= deadline:
            raise SystemExit(
                f"ClawHub live={live!r}, latest={latest!r}; expected {version!r}."
            )
        time.sleep(10)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)
    version_parser = subparsers.add_parser("version", help="Print the declared version.")
    bump_parser = subparsers.add_parser("bump", help="Resolve the next non-colliding version.")
    bump_parser.add_argument("--write", action="store_true", help="Write the version to SKILL.md.")
    publish_parser = subparsers.add_parser("publish", help="Publish and verify a release.")
    publish_parser.add_argument("--version", help="Expected version (defaults to SKILL.md).")
    publish_parser.add_argument("--dry-run", action="store_true", help="Preview bundle without uploading.")
    args = parser.parse_args()

    if args.command == "version":
        print(read_version())
        return
    if args.command == "bump":
        version = next_version()
        if args.write:
            replace_version(version)
        print(version)
        return

    version = args.version or read_version()
    if not args.dry_run and version != read_version():
        raise SystemExit(f"SKILL.md has version {read_version()}, expected {version}.")
    files = skill_files()
    payload = build_payload(version, files)
    print(f"Bundle: {len(files)} file(s), {sum(len(data) for _, data in files):,} bytes.")
    for path, content in files:
        print(f"  {path} ({len(content):,} bytes)")
    if args.dry_run:
        print(json.dumps(payload, indent=2))
        return

    state = publication(version)
    if not state:
        upload(version, files, payload)
    wait_until_published(version)
    sync_latest(version)


if __name__ == "__main__":
    main()
