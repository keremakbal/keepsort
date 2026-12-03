#!/usr/bin/env python3
"""Round-trip the app's texts through one JSON file, for review by a translator.

  scripts/i18n.py export [file]   write App/Keepsort/Localizable.xcstrings as JSON (default docs/i18n/translations.json)
  scripts/i18n.py import [file]   apply the JSON back into the catalog; checks placeholders and plural forms first

Format per key: {"en": "text", "tr": "text"}. Keys with a number that drives a plural use
{"plural": true, "en": {"one": "...", "other": "..."}, "tr": {"other": "..."}}.
Placeholders (%lld, %@, %1$lld) must stay; their order may change only with positional form (%1$@).
Edit only "en" and "tr" values ("where" and "placeholders" are hints and ignored on import). Keys are fixed: the app's code refers to them.
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "App/Keepsort/Localizable.xcstrings"
DEFAULT = ROOT / "docs/i18n/translations.json"
PH = re.compile(r"%(?:(\d+)\$)?(lld|@)")


CONTEXT = {
    "stage": "sidebar stage names and their tooltips", "footer": "bottom status bar", "setup": "Setup screen (folders, options, messages)",
    "issue": "Setup problem messages next to a field", "panel": "folder picker window text", "pick": "folder picker errors",
    "restore": "notice about an earlier run on the Setup screen", "unrelated": "why files in the work folder belong to another run (follows 'restore.*')",
    "review": "Review screen (toolbar, columns, bottom bar, detail pane)", "group": "Review group names and counts", "filter": "Review filter menu",
    "sort": "Review sort menu", "col": "Review table column headers", "ctx": "Review context menu", "a11y": "VoiceOver labels",
    "insp": "Review detail pane", "status": "Review status line", "help": "tooltips", "toolbar": "Review toolbar",
    "reason": "Why column: reason text per row", "skip": "Why column: reason a row is skipped", "change": "Change Destination sheet",
    "sub": "Change Destination: subfolder name problems", "prob": "row problems found before Apply", "blocked": "why Apply is unavailable",
    "apply": "Apply screen and its confirmation sheet", "resume": "Apply screen when resuming an interrupted run", "rule": "plan rule names in the Apply summary",
    "verify": "Verify screen", "vi": "Verify problem reasons", "undo": "Undo sheet and report", "uk": "why an item could not be restored",
    "err": "error messages", "settings": "Settings popover", "lang": "language names", "appearance": "appearance names",
}


def unit(v):
    return {"stringUnit": {"state": "translated", "value": v}}


def read_catalog():
    return json.loads(CATALOG.read_text(encoding="utf-8"))


def export(path):
    cat = read_catalog()
    out = {}
    for key, entry in sorted(cat["strings"].items()):
        locs = entry["localizations"]
        item = {}
        if "variations" in locs["en"]:
            item["plural"] = True
            for lang in ("en", "tr"):
                forms = locs[lang]["variations"]["plural"]
                item[lang] = {c: v["stringUnit"]["value"] for c, v in forms.items() if lang == "en" or c == "other"}
        else:
            for lang in ("en", "tr"):
                item[lang] = locs[lang]["stringUnit"]["value"]
        item = {"where": CONTEXT.get(key.split(".")[0], ""), **item}
        phs = sorted(set(m.group(0) for m in PH.finditer(json.dumps(item, ensure_ascii=False))))
        if phs:
            item["placeholders"] = phs
        out[key] = item
    doc = {"_readme": "Edit only the en and tr values. Keep placeholders such as %lld (number) and %@ (text). Do not rename keys. Plural keys: en needs one and other; tr needs other. Then run scripts/i18n.py import.",
           "strings": out}
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    Path(path).write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"exported {len(out)} keys to {path}")


def phs(s):
    return sorted((m.group(1) or "", m.group(2)) for m in PH.finditer(s))


def import_(path):
    cat = read_catalog()
    new = json.loads(Path(path).read_text(encoding="utf-8"))["strings"]
    errors = []
    if set(new) != set(cat["strings"]):
        errors.append(f"keys differ: missing {sorted(set(cat['strings']) - set(new))}, unknown {sorted(set(new) - set(cat['strings']))}")
    changed = 0
    for key, item in new.items():
        item = {k: v for k, v in item.items() if k not in ("where", "placeholders")}
        if key not in cat["strings"]:
            continue
        old = cat["strings"][key]["localizations"]
        is_plural = "variations" in old["en"]
        if bool(item.get("plural")) != is_plural:
            errors.append(f"{key}: plural flag changed"); continue
        built = {}
        for lang in ("en", "tr"):
            v = item.get(lang)
            if is_plural:
                need = ("one", "other") if lang == "en" else ("other",)
                if not isinstance(v, dict) or any(not str(v.get(c, "")).strip() for c in need):
                    errors.append(f"{key}.{lang}: needs {need}"); continue
                forms = dict(v)
                if lang == "tr": forms["one"] = forms["other"]
                built[lang] = {"variations": {"plural": {c: unit(t) for c, t in forms.items() if c in ("one", "other")}}}
                texts = list(forms.values())
            else:
                if not isinstance(v, str) or not v.strip():
                    errors.append(f"{key}.{lang}: empty"); continue
                built[lang] = unit(v); texts = [v]
            ref = old["en"]["variations"]["plural"]["other"]["stringUnit"]["value"] if is_plural else old["en"]["stringUnit"]["value"]
            for t in texts:
                if phs(t) != phs(ref):
                    errors.append(f"{key}.{lang}: placeholders {phs(t)} differ from {phs(ref)}")
        if len(built) == 2 and built != old:
            cat["strings"][key]["localizations"] = built; changed += 1
    if errors:
        print("not applied:\n  " + "\n  ".join(errors)); sys.exit(1)
    CATALOG.write_text(json.dumps(cat, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"applied: {changed} keys changed")


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("export", "import"):
        sys.exit(__doc__)
    (export if sys.argv[1] == "export" else import_)(sys.argv[2] if len(sys.argv) > 2 else DEFAULT)
