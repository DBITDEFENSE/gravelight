#!/usr/bin/env python3
"""T-598: the import presets of the pictures on 3D surfaces (data/gravelight/texture_presets.json has the rule).

    python -I tools/texture_presets.py          lists the pictures whose presets break the rule (exit 1 if any)
    python -I tools/texture_presets.py --fix    sets them; then run the import (godot --headless --import), which
                                                compresses the pictures and rewrites the rest of each .import file

Only the [params] lines the rule names are changed. A picture without an .import file is reported and left: import
the project once first.
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
RULES = json.loads((ROOT / "data/gravelight/texture_presets.json").read_text(encoding="utf-8"))
PICTURES = (".png", ".jpg", ".jpeg", ".webp", ".tga")


def kind_of(rel):
    """The kind of surface texture the picture at `rel` (repository path, forward slashes) is, or None."""
    if rel in RULES["files"]:
        return RULES["files"][rel]
    if not any(rel.startswith(folder.rstrip("/") + "/") for folder in RULES["folders"]):
        return None
    stem = pathlib.PurePosixPath(rel).stem.lower()
    for kind, words in RULES["kinds"].items():
        for word in words:
            if stem == word or stem.endswith("_" + word):
                return kind
    return None


def text_of(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, float) and value == int(value):
        return str(int(value))
    return str(value)


def presets(group, kind):
    out = dict(RULES[group]["all"])
    out.update(RULES[group][kind])
    return {key: text_of(value) for key, value in out.items()}


def params_of(text):
    out = {}
    inside = False
    for line in text.splitlines():
        if line.startswith("["):
            inside = line.strip() == "[params]"
        elif inside and "=" in line:
            key, value = line.split("=", 1)
            out[key] = value
    return out


def with_params(text, want):
    lines = text.split("\n")
    inside = False
    seen = set()
    last = -1
    for i, line in enumerate(lines):
        if line.startswith("["):
            inside = line.strip() == "[params]"
        elif inside and "=" in line:
            key = line.split("=", 1)[0]
            last = i
            if key in want:
                lines[i] = key + "=" + want[key]
                seen.add(key)
    missing = [key + "=" + want[key] for key in want if key not in seen]
    if missing:
        at = last + 1 if last >= 0 else len(lines)
        lines[at:at] = missing
    return "\n".join(lines)


def pictures():
    seen = set()
    for folder in RULES["folders"]:
        for path in sorted((ROOT / folder).rglob("*")):
            if path.suffix.lower() in PICTURES and path.is_file():
                seen.add(path.relative_to(ROOT).as_posix())
    seen.update(RULES["files"].keys())
    return sorted(seen)


def main():
    fix = "--fix" in sys.argv[1:]
    wrong = 0
    checked = 0
    for rel in pictures():
        kind = kind_of(rel)
        if kind is None:
            continue
        checked += 1
        imp = ROOT / (rel + ".import")
        if not imp.is_file():
            print("%s: no .import file" % rel)
            wrong += 1
            continue
        text = imp.read_text(encoding="utf-8")
        have = params_of(text)
        must = presets("must", kind)
        broken = ["%s=%s (the rule: %s)" % (key, have.get(key, "not set"), must[key]) for key in must if have.get(key) != must[key]]
        if not broken:
            continue
        wrong += 1
        print("%s (%s): %s" % (rel, kind, ", ".join(broken)))
        if fix:
            want = presets("also", kind)
            want.update(must)
            with open(imp, "w", encoding="utf-8", newline="\n") as f:
                f.write(with_params(text, want))
    if fix:
        print("%d surface textures checked, %d set: now run the import" % (checked, wrong))
        return 0
    print("%d surface textures checked, %d break the rule%s" % (checked, wrong, " (--fix sets them)" if wrong else ""))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
