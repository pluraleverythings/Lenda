#!/usr/bin/env python3
"""Fails if a text of the app has no translation in one of the project's languages.

Run it from the root of the repository. Xcode finds the texts, in the code and in the catalogs.
"""
import glob, re, subprocess, sys, tempfile
import xml.etree.ElementTree as xml

NS = {"x": "urn:oasis:names:tc:xliff:document:1.2"}
project = open("Lenda.xcodeproj/project.pbxproj").read()
regions = re.findall(r"[\w-]+", re.search(r"knownRegions = \((.*?)\)", project, re.S).group(1))
languages = [region for region in regions if region not in ("en", "Base")]

missing = []
with tempfile.TemporaryDirectory() as folder:
    export = ["xcodebuild", "-exportLocalizations", "-project", "Lenda.xcodeproj", "-localizationPath", folder, "CODE_SIGNING_ALLOWED=NO"]
    for language in languages:
        export += ["-exportLanguage", language]
    result = subprocess.run(export, capture_output=True, text=True)
    if result.returncode:
        sys.exit(result.stdout[-3000:] + result.stderr[-3000:])
    for language in languages:
        files = glob.glob(f"{folder}/{language}.xcloc/**/*.xliff", recursive=True)
        if not files:
            sys.exit(f"Nothing was exported for {language}")
        for unit in xml.parse(files[0]).getroot().iterfind(".//x:trans-unit", NS):
            if unit.get("translate") != "no" and unit.find("x:target", NS) is None:
                missing.append(f"{language}: {unit.get('id')!r}")

print("\n".join(missing) or f"All translated: {', '.join(languages)}")
sys.exit(bool(missing))
