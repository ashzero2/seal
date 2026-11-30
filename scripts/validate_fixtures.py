#!/usr/bin/env python3
"""Shape-check spec/fixtures/*.json. Behavioural checks live in each client's own test suite."""
import json
import sys
from pathlib import Path

FIXTURES = Path(__file__).resolve().parent.parent / "spec" / "fixtures"

SHAPES = {
    "tags.json": {"name": str, "input": str, "tags": list},
    "title.json": {"name": str, "input": str, "title": str, "preview": str},
    "todo.json": {"name": str, "input": str, "hasTodo": bool},
    "merge.json": {"name": str, "base": str, "local": str, "remote": str},  # merged: str | null, checked below
    "format.json": {"name": str, "text": str, "selection": list, "command": str},  # result: object | null
    "flags.json": {"name": str, "local": bool, "remote": bool, "merged": bool},  # base: bool | null
    "export.json": {"name": str, "titles": list, "files": list},
}


def main() -> int:
    errors = []
    for fname, shape in SHAPES.items():
        path = FIXTURES / fname
        try:
            doc = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as e:
            errors.append(f"{fname}: {e}")
            continue
        if doc.get("version") != 0:
            errors.append(f"{fname}: unexpected version {doc.get('version')!r}")
        names = set()
        for i, case in enumerate(doc.get("cases", [])):
            where = f"{fname}[{i}] {case.get('name', '?')!r}"
            for key, typ in shape.items():
                if not isinstance(case.get(key), typ):
                    errors.append(f"{where}: '{key}' must be {typ.__name__}")
            if case.get("name") in names:
                errors.append(f"{where}: duplicate name")
            names.add(case.get("name"))
            if fname == "tags.json" and not all(isinstance(t, str) for t in case.get("tags", [])):
                errors.append(f"{where}: tags must be strings")
            if fname == "flags.json" and not (case.get("base") is None or isinstance(case.get("base"), bool)):
                errors.append(f"{where}: 'base' must be bool or null")
        if not names:
            errors.append(f"{fname}: no cases")
    for e in errors:
        print("error:", e, file=sys.stderr)
    if not errors:
        print("fixtures OK")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
