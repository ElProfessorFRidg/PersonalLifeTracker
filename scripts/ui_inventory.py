#!/usr/bin/env python3
"""Inventaire des actions et libellés de l'interface, pour vérifier qu'une refonte ne perd rien.

ui_inventory.py > avant.txt            liste dossier par dossier
ui_inventory.py --diff avant.txt       libellés disparus depuis l'inventaire
"""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent / "App/Features"
STR = r'"((?:[^"\\]|\\.)*)"'
PATTERNS = {
    "action": re.compile(r'(?:Button|Link|Toggle|Picker|PLTPickerRow|PLTStepperRow|Stepper|DatePicker|Menu|PLTIconButton|confirmationDialog|alert)\(\s*(?:systemName:\s*"[^"]*",\s*label:\s*)?' + STR),
    "ligne": re.compile(r'PLTRow\([^)]*?title:\s*' + STR, re.S),
    "vers": re.compile(r'NavigationLink\s*(?:\(\s*destination:\s*|\{\s*)([A-Z]\w+)\('),
    "feuille": re.compile(r'\.sheet\([^{]*\{[^}]*?\b([A-Z]\w+(?:View|Sheet))\(', re.S),
}
def inventory():
    out = set()
    for f in sorted(root.rglob("*.swift")):
        rel = f.relative_to(root).parts
        zone = "/".join(rel[:2]) if rel[0] == "Modules" else rel[0]
        s = f.read_text(encoding="utf-8")
        for kind, rx in PATTERNS.items():
            for m in rx.finditer(s):
                if m.group(1).strip(): out.add(f"{zone}\t{kind}\t{m.group(1)}")
    return out
now = inventory()
if len(sys.argv) == 3 and sys.argv[1] == "--diff":
    before = set(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8").splitlines())
    names = {l.split("\t", 1)[1] for l in now}
    source = "\n".join(f.read_text(encoding="utf-8") for f in root.rglob("*.swift"))
    gone = sorted(l for l in before if l.split("\t", 1)[1] not in names)
    # Un libellé encore écrit ailleurs dans l'interface est « déplacé », sinon « disparu ».
    for l in gone: print(("déplacé " if l.split("\t")[2] in source else "DISPARU ") + l)
    print(f"{len(gone)} à vérifier sur {len(before)}")
else: print("\n".join(sorted(now)))
