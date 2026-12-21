#!/usr/bin/env python3
"""Update local-presets/manifest.json with the 12 new .tsl files.

Run from the project root:
  python3 script/update_manifest.py

It reads each .tsl in local-presets/mk2/, computes sha256, extracts the
device + tone names from PatchName hex, and appends any missing entries.
Existing entries are left untouched. Safe to re-run (it skips files
already in the manifest by source path).
"""
import hashlib
import json
import pathlib

PROJECT = pathlib.Path(__file__).resolve().parent.parent
BASE = PROJECT / "local-presets"
MANIFEST = BASE / "manifest.json"
MK2 = BASE / "mk2"

NEW_FILES = [
    "00s.tsl",
    "60s.tsl",
    "70s.tsl",
    "80s.tsl",
    "90s.tsl",
    "JSO-100.tsl",
    "Valco X _1.tsl",
    "JSB-DUAL-REC _1.tsl",
    "JSM-800.tsl",
    "JSF-DLX _65 _1.tsl",
    "TSR Free Pack.tsl",
    "fancy stuf.tsl",
]


def decode_patch_name(hex_list):
    try:
        raw = bytes(int(x, 16) for x in hex_list)
        return raw.decode("ascii", errors="ignore").strip().strip("\x00").strip()
    except Exception:
        return ""


def extract_tones(data):
    tones = []
    groups = data.get("data", [])
    # .tsl data is [[patch, patch, ...]] — one group, many patches.
    # Flatten defensively in case the shape varies.
    patches = []
    for g in groups:
        if isinstance(g, list):
            patches.extend(g)
        elif isinstance(g, dict):
            patches.append(g)
    for p in patches:
        param_set = p.get("paramSet", {}) if isinstance(p, dict) else {}
        hex_list = param_set.get("UserPatch%PatchName", [])
        name = decode_patch_name(hex_list)
        if name:
            tones.append(name)
    return tones


def main():
    manifest = json.loads(MANIFEST.read_text())
    have = {e.get("source") for e in manifest}
    added = []
    for filename in NEW_FILES:
        source = str(pathlib.Path.home() / "Downloads" / filename)
        if source in have:
            print(f"skip (already in manifest): {filename}")
            continue
        path = MK2 / filename
        if not path.exists():
            print(f"MISSING in mk2/: {filename} — copy it first, skipping")
            continue
        blob = path.read_bytes()
        sha = hashlib.sha256(blob).hexdigest()
        try:
            data = json.loads(blob.decode("utf-8"))
        except Exception as e:
            print(f"WARN {filename}: could not parse JSON ({e}) — tones left empty")
            data = {}
        device = data.get("device", "") if isinstance(data, dict) else ""
        tones = extract_tones(data) if isinstance(data, dict) else []
        entry = {
            "source": source,
            "copy": str(path),
            "device": device,
            "tones": tones,
            "sha256": sha,
        }
        manifest.append(entry)
        added.append((filename, device, tones))
        if device != "KATANA MkII":
            print(f"NOTE {filename}: device is '{device}' — move it to other-devices/ if needed")

    MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"\nAdded {len(added)} entries, manifest now has {len(manifest)} total.")
    for filename, device, tones in added:
        print(f"  {filename} [{device}] tones={tones}")


if __name__ == "__main__":
    main()
