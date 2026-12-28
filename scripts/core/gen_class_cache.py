"""Rebuild .godot/global_script_class_cache.cfg without running the editor/--import.

Godot only resolves `class_name` globals from this cache, and the cache is normally written by an editor scan.
Agents may not run --import, so run this after adding a script with class_name:
    python scripts/core/gen_class_cache.py
"""
import os, re, sys

root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
entries = []
for d, dirs, files in os.walk(root):
    dirs[:] = [x for x in dirs if not x.startswith(".") and x not in ("build", "_staging", "assets")]
    for f in files:
        if not f.endswith(".gd"):
            continue
        p = os.path.join(d, f)
        try:
            src = open(p, encoding="utf-8").read()
        except Exception:
            continue
        cn = re.search(r"^class_name\s+(\w+)", src, re.M)
        if not cn:
            continue
        ex = re.search(r"^extends\s+(\w+)", src, re.M)
        base = ex.group(1) if ex else "RefCounted"
        rel = "res://" + os.path.relpath(p, root).replace("\\", "/")
        entries.append((cn.group(1), base, rel, bool(re.search(r"^@tool", src, re.M))))
entries.sort()
out = []
for name, base, rel, tool in entries:
    out.append('{\n"base": &"%s",\n"class": &"%s",\n"icon": "",\n"is_abstract": false,\n"is_tool": %s,\n"language": &"GDScript",\n"path": "%s"\n}' % (base, name, "true" if tool else "false", rel))
os.makedirs(os.path.join(root, ".godot"), exist_ok=True)
with open(os.path.join(root, ".godot", "global_script_class_cache.cfg"), "w", encoding="utf-8", newline="\n") as fh:
    fh.write("list=[" + ", ".join(out) + "]\n")
print("class cache:", ", ".join(e[0] for e in entries))
