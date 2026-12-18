#!/usr/bin/env python3
"""Offline project structure checks. Delimiters are a smoke test only, not compilation."""
import json
import plistlib
import re
import struct
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parent.parent
project = root / "Beleef.xcodeproj"
text = (project / "project.pbxproj").read_text().split("\n",1)[1]
lex = re.compile(r'\s*("(?:[^"\\]|\\.)*"|[a-zA-Z0-9_]+|[()={},;])')
tokens=[]
pos=0
while text[pos:].strip():
    m=lex.match(text,pos)
    assert m, text[pos:pos+50]
    tokens.append(m[1]);pos=m.end()
tokens.reverse()

def take(tok):
    value=tokens.pop()
    assert value == tok, (value,tok)

def parse():
    t=tokens.pop()
    if t=='{':
        result={}
        while tokens[-1] != '}':
            k=parse()
            assert k not in result,k
            take('=')
            result[k]=parse()
            take(';')
        take('}')
        return result
    if t=='(':
        items=[]
        while tokens[-1]!=')':
            items.append(parse())
            take(',')
        take(')')
        return items
    return json.loads(t) if t.startswith('"') else t

pbx=parse()
assert not tokens
refs=pbx['objects']
p=refs[pbx['rootObject']]
assert p['isa']=='PBXProject'
targets={refs[x]['name']:x for x in p['targets']}
assert set(targets)=={'Beleef','BeleefTests'}
def lookup_settings(name):
    obj=refs[targets[name]] if name else p
    configs=refs[obj['buildConfigurationList']]['buildConfigurations']
    return {refs[c]['name']:refs[c]['buildSettings'] for c in configs}
def members(name,isa):
    values=[]
    for key in refs[targets[name]]['buildPhases']:
        phase=refs[key]
        if phase['isa']!=isa:continue
        for build in phase['files']:
            ref=refs[refs[build]['fileRef']]
            f=root/ref['path']
            assert f.exists()
            values.append(f)
    assert len(values)==len(set(values))
    return set(values)
app_sources=members('Beleef','PBXSourcesBuildPhase')
test_sources=members('BeleefTests','PBXSourcesBuildPhase')
assert app_sources==set((root/'Beleef').rglob('*.swift'))|set((root/'Beleef').rglob('*.c'))
assert test_sources==set((root/'Tests').rglob('*.swift'))|set((root/'DeviceTests').rglob('*.swift'))
assert members('Beleef','PBXResourcesBuildPhase')=={root/'Beleef/Assets.xcassets'}
assert members('BeleefTests','PBXResourcesBuildPhase')=={root/'DeviceTests/Clip12.mp4'}
assert refs[refs[targets['BeleefTests']]['dependencies'][0]]['target']==targets['Beleef']
for mode in ('Debug','Release'):
    app=lookup_settings('Beleef')[mode]; test=lookup_settings('BeleefTests')[mode]
    assert app['PRODUCT_BUNDLE_IDENTIFIER']=='com.example.BeleefFresh'
    assert not app.get('DEVELOPMENT_TEAM')
    assert lookup_settings(None)[mode]['IPHONEOS_DEPLOYMENT_TARGET']=='17.0'
    assert (root/app['SWIFT_OBJC_BRIDGING_HEADER']).is_file()
    assert test['TEST_HOST'].endswith('/Beleef.app/Beleef')
    assert test['BUNDLE_LOADER']=='$(TEST_HOST)'
    info=plistlib.loads((root/app['INFOPLIST_FILE']).read_bytes())
    assert info['NSCameraUsageDescription'] and info['NSPhotoLibraryUsageDescription']
scheme=ET.parse(project/'xcshareddata/xcschemes/Beleef.xcscheme')
for el in scheme.iter('BuildableReference'):
    assert targets[el.get('BlueprintName')]==el.get('BlueprintIdentifier')
assert scheme.find('.//TestableReference/BuildableReference').get('BlueprintName')=='BeleefTests'
for f in (root/'Beleef/Assets.xcassets').rglob('Contents.json'):
    json.loads(f.read_text())
icon=(root/'Beleef/Assets.xcassets/AppIcon.appiconset/Beleef.png').read_bytes()
assert icon[:8]==b'\x89PNG\r\n\x1a\n'
assert struct.unpack('>IIBB',icon[16:26])==(1024,1024,8,2)
print('PASS: parsed OpenStep project, scheme, plist, RGB icon and asset metadata.')
print(f'PASS: {len(app_sources)} app sources, {len(test_sources)} test sources, exact memberships and test-host dependency.')
count=0
for source in list(app_sources|test_sources)+[root/'Package.swift']:
    if source.suffix!='.swift': continue
    lines=source.read_text()
    if source in test_sources:
        count+=len(re.findall(r'\bfunc test\w+\(',lines))
    # Drop strings and comments. This checks brackets in declarations, not interpolation syntax.
    code=re.sub(r'//[^\n]*|/\*.*?\*/|#".*?"#|"(?:[^"\\]|\\.)*"', '', lines, flags=re.S)
    stack=[]
    for char in code:
        if char in '([{':stack.append(char)
        elif char in ')]}':
            assert stack and stack.pop()=='([{'[')]}'.index(char)], str(source)
    assert not stack, (source,stack)
    assert len(re.findall(r'(?m)^\s*#if\b',code))==len(re.findall(r'(?m)^\s*#endif\b',code))
print('PASS: rough Swift delimiter / conditional-directive check. XCTest methods found:',count,'(not executed).')
