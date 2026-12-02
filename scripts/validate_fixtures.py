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
    "retag.json": {"name": str, "input": str, "tag": str, "output": str},  # to: str | null
    "tagicon.json": {"name": str, "path": str},  # icon: str | null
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
            if fname == "merge.json":
                if "merged" not in case or not (case["merged"] is None or isinstance(case["merged"], str)):
                    errors.append(f"{where}: 'merged' must be a string or null")
            if fname == "format.json":
                selection = case.get("selection")
                if not (isinstance(selection, list) and len(selection) == 2 and all(isinstance(n, int) for n in selection)):
                    errors.append(f"{where}: 'selection' must be two integers")
                if "result" not in case:
                    errors.append(f"{where}: 'result' is required (null or an object)")
                result = case.get("result")
                if result is not None:
                    if not isinstance(result, dict) or not isinstance(result.get("text"), str):
                        errors.append(f"{where}: 'result.text' must be a string")
                    elif not (
                        isinstance(result.get("selection"), list)
                        and len(result["selection"]) == 2
                        and all(isinstance(n, int) for n in result["selection"])
                    ):
                        errors.append(f"{where}: 'result.selection' must be two integers")
            if fname == "retag.json" and not ("to" in case and (case["to"] is None or isinstance(case["to"], str))):
                errors.append(f"{where}: 'to' must be a string or null")
            if fname == "tagicon.json" and not ("icon" in case and (case["icon"] is None or isinstance(case["icon"], str))):
                errors.append(f"{where}: 'icon' must be a string or null")
            if fname == "export.json":
                for key in ("titles", "files"):
                    if not all(isinstance(t, str) for t in case.get(key, [])):
                        errors.append(f"{where}: '{key}' must be strings")
        if not names:
            errors.append(f"{fname}: no cases")
    for e in errors:
        print("error:", e, file=sys.stderr)
    if not errors:
        print("fixtures OK")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
