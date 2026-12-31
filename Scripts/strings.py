#!/usr/bin/env python3
"""Lists the interface strings found in the sources that a language lacks, and translations no longer used."""
import pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
CALLS = (r'(?:Text|Button|Toggle|Picker|Section|LabeledContent|Label|TextField|Menu|ContentUnavailableView|String\(localized:|'
         r'\.help|\.alert|\.confirmationDialog|recorder|figure|heading|prompt: Text|description: Text)\(?\s*')
found = set()
for path in (root / "Sources").rglob("*.swift"):
    text = path.read_text()
    found |= set(re.findall(CALLS + r'"((?:[^"\\]|\\\((?:[^()]|\([^()]*\))*\)|\\.)+)"', text))
    # Ternaries and switch arms that return a LocalizedStringKey.
    found |= set(re.findall(r'\? "([A-Z][^"\\]+)" : "', text)) | set(re.findall(r'\? "[A-Z][^"\\]+" : "([A-Z][^"\\]+)"', text))
    if "LocalizedStringKey {" in text:
        found |= set(re.findall(r'case \.\w+: "([A-Z][^"]+)"', text))

    # Helpers that take a title and a description.
    found |= set(re.findall(r'\b(?:heading|profile)\((?:\.\w+, )?"[^"]+", "([^"]+)"\)', text))
    found |= set(re.findall(r'\bprofile\(\.\w+, "([^"]+)"', text))

def key(source):
    integers = r'(budget\.fps|step|\$0|Int\()'
    def placeholder(match):
        return "%lld" if re.match(integers, match.group(1)) and "String" not in match.group(1) else "%@"
    result = re.sub(r'\\\(((?:[^()]|\([^()]*(?:\([^()]*\))?[^()]*\))*)\)', placeholder, source)
    return result.replace(" % ", " %% ") if "%lld" in result or "%@" in result else result

keys = {key(s) for s in found if re.search("[A-Za-z]{2}", s)} - {"Estran"}
failed = False
for table in sorted(root.glob("Resources/*.lproj/Localizable.strings")):
    language = table.parent.stem
    if language == "en":
        continue
    pairs = dict(re.findall(r'^"((?:[^"\\]|\\.)+)" = "((?:[^"\\]|\\.)+)";$', table.read_text(), re.M))
    problems = [f"missing: {k}" for k in sorted(keys - set(pairs))] + [f"unused: {k}" for k in sorted(set(pairs) - keys)]
    # A lost or reordered placeholder would crash or show the wrong value.
    marks = lambda text: re.findall(r"%(?:lld|@|%)", text)
    problems += [f"placeholders differ: {k}" for k, v in pairs.items() if marks(k) != marks(v)]
    for problem in problems:
        print(language, problem)
    failed |= bool(problems)
sys.exit(failed)
