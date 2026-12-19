"""Write the original sample's region rig in 3.8 binary form for end-to-end testing.

This is intentionally specific to our small example. No runtime or editor is required.
"""
import json
import struct
from pathlib import Path

base = Path(__file__).resolve().parent.parent / "Examples/models/mochi_sunset"
doc = json.loads((base / "Mochi.json").read_text())
payload = bytearray()


def small(*numbers):
    assert all(0 <= n < 128 for n in numbers)
    payload.extend(numbers)


def word(value):
    encoded = value.encode()
    small(len(encoded) + 1)
    payload.extend(encoded)


def floats(*values):
    payload.extend(struct.pack(">" + "f" * len(values), *values))


word("ArkMates")
word("3.8.99")
floats(-114, -6, 246, 258)
small(0)
slots = doc["slots"]
parts = sorted({s["attachment"] for s in slots})
small(len(parts))
for part in parts:
    word(part)

bones = doc["bones"]
indices = {b["name"]: i for i, b in enumerate(bones)}
small(len(bones))
for bone in bones:
    word(bone["name"])
    if "parent" in bone:
        small(indices[bone["parent"]])
    floats(0, bone.get("x", 0), bone.get("y", 0), 1, 1, 0, 0, 0)
    small(0, 0)

small(len(slots))
for slot in slots:
    word(slot["name"])
    small(indices[slot["bone"]])
    payload.extend(bytes([255])*8)
    small(parts.index(slot["attachment"]) + 1, 0)

small(0, 0, 0, len(slots))
for index, slot in enumerate(slots):
    name = slot["attachment"]
    region = doc["skins"][0]["attachments"][slot["name"]][name]
    small(index, 1, parts.index(name) + 1, 0, 0, 0)
    floats(0, 0, 0, 1, 1, region["width"], region["height"])
    payload.extend(bytes([255])*4)

small(0, 0, len(doc["animations"]))
for name, clip in doc["animations"].items():
    word(name)
    small(0, len(clip["bones"]))
    for bone, tracks in clip["bones"].items():
        small(indices[bone], len(tracks))
        for kind, frames in tracks.items():
            small(["rotate", "translate", "scale"].index(kind), len(frames))
            for i, frame in enumerate(frames):
                if i:
                    small(0)
                floats(frame["time"])
                if kind == "rotate":
                    floats(frame["angle"])
                else:
                    floats(frame.get("x", 0), frame["y"])
    small(0, 0, 0, 0, 0, 0)
(base / "Mochi#1.skel").write_bytes(payload)
