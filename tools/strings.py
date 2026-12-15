#!/usr/bin/env python3
"""Compares the strings the compiler found with tools/translations.json and writes Localizable.xcstrings.
   strings.py list   prints every key in use      strings.py   checks and writes"""
import json, pathlib, re, sys
R = pathlib.Path(__file__).parent.parent
LANGS = ["el", "es", "it", "ja"]
keys = {"Worldwide", "UK Wide", "Greece"}   # talkgroup names, looked up at run time
for f in (R / "build/DerivedData/Build/Intermediates.noindex").rglob("KymataDigital.build/**/*.stringsdata"):
    if "Tests" in str(f): continue
    for table in json.loads(f.read_text()).get("tables", {}).values(): keys |= {e["key"] for e in table}
keys.discard("")
if sys.argv[1:] == ["list"]: print("\n".join(sorted(keys))); sys.exit()
T = json.loads((R / "tools/translations.json").read_text())
bad = [f"not translated: {k!r}" for k in keys if k not in T] + [f"not used: {k!r}" for k in T if k not in keys]
spec = lambda s: sorted(re.sub(r"\d+\$", "", x) for x in re.findall(r"%(?:\d+\$)?(?:lld|@|%)", s))
out = {}
for k in sorted(keys & T.keys()):
    if len(T[k]) != 4: bad.append(f"needs four languages: {k!r}"); continue
    loc = {}
    for lang, v in zip(LANGS, T[k]):
        if spec(v) != spec(k): bad.append(f"{lang} placeholders differ: {k!r}")
        loc[lang] = {"stringUnit": {"state": "translated", "value": v}}
    out[k] = {"extractionState": "manual", "localizations": loc}
(R / "App/Resources/Localizable.xcstrings").write_text(json.dumps({"sourceLanguage": "en", "strings": out, "version": "1.0"}, ensure_ascii=False, indent=2) + "\n")
print(len(out), "strings written"); print("\n".join(bad)); sys.exit(bool(bad))
