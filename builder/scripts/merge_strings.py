#!/usr/bin/env python3
"""Merge a strings.xml.part override file into a decoded strings.xml.

Every <string> in the part file overrides the entry with the same name in the
target file, or is appended when the target has no such entry. If the target
file does not exist yet, the part file is used as-is.
"""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: merge_strings.py <part.xml> <target strings.xml>", file=sys.stderr)
        return 2
    part_path, target_path = Path(sys.argv[1]), Path(sys.argv[2])
    part_root = ET.parse(part_path).getroot()

    if not target_path.exists():
        target_path.parent.mkdir(parents=True, exist_ok=True)
        target_path.write_bytes(part_path.read_bytes())
        return 0

    tree = ET.parse(target_path)
    root = tree.getroot()
    # Index existing entries by (tag, name) so plurals/arrays can be overridden too.
    existing = {(el.tag, el.get("name")): el for el in root}
    for new_el in part_root:
        key = (new_el.tag, new_el.get("name"))
        old_el = existing.get(key)
        if old_el is not None:
            index = list(root).index(old_el)
            root.remove(old_el)
            root.insert(index, new_el)
        else:
            root.append(new_el)
        existing[key] = new_el
    tree.write(target_path, encoding="utf-8", xml_declaration=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
