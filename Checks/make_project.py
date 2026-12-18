#!/usr/bin/env python3
"""Maintainer tool. Already generated. Run only to refresh explicit source memberships."""
import hashlib
import json
from pathlib import Path
from collections import OrderedDict
base = Path(__file__).resolve().parent.parent
project = base / 'Beleef.xcodeproj'
scheme_dir = project / 'xcshareddata' / 'xcschemes'
scheme_dir.mkdir(exist_ok=True, parents=True)

def key(name):
    return hashlib.sha256(('Beleef:'+name).encode('utf8')).hexdigest()[:24].upper()

objects = OrderedDict()
def obj(tag, isa, **props):
    oid = key(tag)
    assert oid not in objects
    objects[oid] = dict(isa=isa, **props)
    return oid

def serialize(value, n=0):
    indent='\t' * n
    if isinstance(value,dict):
        return '{\n'+''.join(indent+'\t'+serialize(k)+' = '+serialize(v, n+1)+';\n' for k,v in value.items())+indent+'}'
    if isinstance(value,(list,tuple)):
        return '(\n'+''.join(indent+'\t'+serialize(v, n+1)+',\n' for v in value)+indent+')'
    if isinstance(value,int):return str(value)
    if value.replace('_','').isalnum():return value
    return json.dumps(value)

def settings(kind, mode):
    debug=mode=='Debug'
    if kind=='Project':
        return dict(ALWAYS_SEARCH_USER_PATHS='NO',CLANG_ENABLE_MODULES='YES',CLANG_ENABLE_OBJC_ARC='YES',
                    CLANG_ENABLE_OBJC_WEAK='YES',CLANG_CXX_LANGUAGE_STANDARD='gnu++17',
                    GCC_C_LANGUAGE_STANDARD='gnu11',GCC_NO_COMMON_BLOCKS='YES',
                    GCC_OPTIMIZATION_LEVEL=0 if debug else 's',ENABLE_TESTABILITY='YES' if debug else 'NO',
                    SWIFT_OPTIMIZATION_LEVEL='-Onone' if debug else '-O',
                    DEBUG_INFORMATION_FORMAT='dwarf' if debug else 'dwarf-with-dsym',
                    ENABLE_USER_SCRIPT_SANDBOXING='YES',ONLY_ACTIVE_ARCH='YES' if debug else 'NO',
                    SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG $(inherited)' if debug else '$(inherited)',
                    SDKROOT='iphoneos',IPHONEOS_DEPLOYMENT_TARGET='17.0',SWIFT_VERSION='5.0',
                    SWIFT_STRICT_CONCURRENCY='minimal',SUPPORTED_PLATFORMS='iphoneos iphonesimulator',
                    TARGETED_DEVICE_FAMILY='1',SUPPORTS_MACCATALYST='NO',SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD='NO',
                    HEADER_SEARCH_PATHS=['$(inherited)','$(SRCROOT)/Beleef/Rules/include'])
    opts=dict(CODE_SIGN_STYLE='Automatic',MARKETING_VERSION='0.1.0',CURRENT_PROJECT_VERSION='1',
              LD_RUNPATH_SEARCH_PATHS=['$(inherited)','@executable_path/Frameworks'],
              PRODUCT_NAME='$(TARGET_NAME)', PRODUCT_BUNDLE_IDENTIFIER='com.example.BeleefFresh',
              SWIFT_OBJC_BRIDGING_HEADER='Beleef/Rules/include/FieldRules.h')
    if kind=='Beleef':
        opts.update(INFOPLIST_FILE='Beleef/Info.plist',GENERATE_INFOPLIST_FILE='NO',
                    ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon',
                    ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME='AccentColor',
                    ENABLE_PREVIEWS='YES',PRODUCT_MODULE_NAME='Beleef')
    else:
        opts.update(GENERATE_INFOPLIST_FILE='YES',PRODUCT_BUNDLE_IDENTIFIER='com.example.BeleefFresh.Tests',
                    TEST_HOST='$(BUILT_PRODUCTS_DIR)/Beleef.app/Beleef',BUNDLE_LOADER='$(TEST_HOST)',
                    SKIP_INSTALL='YES',LD_RUNPATH_SEARCH_PATHS=['$(inherited)','@executable_path/Frameworks','@loader_path/Frameworks'])
    return opts

def configs(kind):
    return obj(kind+'Configs','XCConfigurationList',buildConfigurations=[
        obj(kind+mode,'XCBuildConfiguration',buildSettings=settings(kind,mode),name=mode)
        for mode in ['Debug','Release']],defaultConfigurationIsVisible=0,defaultConfigurationName='Release')

app, tests='Beleef','BeleefTests'
def files(folder,glob):
    return sorted(str(p.relative_to(base)) for p in (base/folder).rglob(glob))
app_files=files('Beleef','*.swift')+files('Beleef','*.c')
test_files=files('Tests','*.swift')+files('DeviceTests','*.swift')
assets='Beleef/Assets.xcassets'
clip='DeviceTests/Clip12.mp4'
extra_files=[clip,assets,'Beleef/Info.plist','Beleef/Rules/include/FieldRules.h']
types={'mp4':'file', 'swift':'sourcecode.swift','c':'sourcecode.c.c','h':'sourcecode.c.h',
       'plist':'text.plist.xml','xcassets':'folder.assetcatalog'}
for path in app_files+test_files+extra_files:
    obj(path,'PBXFileReference',lastKnownFileType=types[path.rsplit('.',1)[1]],name=Path(path).name,
        path=path,sourceTree='<group>')
    if path not in extra_files or path in [assets,clip]:
        obj('build '+path,'PBXBuildFile',fileRef=key(path))
for name,ext,typ in [(app,'.app','wrapper.application'),(tests,'.xctest','wrapper.cfbundle')]:
    obj(name+'Product','PBXFileReference',explicitFileType=typ,includeInIndex=0,path=name+ext,
        sourceTree='BUILT_PRODUCTS_DIR')

def group(title,sub):
    return obj('Group '+title,'PBXGroup',children=sub,name=title,sourceTree='<group>')
groups=[]
for label in ['App','Capture','Core','Design','Export','Inspection','Plan','Storage','Video','Rules']:
    groups.append(group(label,[key(p) for p in app_files+extra_files if p.startswith('Beleef/'+label+'/')]))
groups += [key(assets), key('Beleef/Info.plist')]
obj('mainGroup','PBXGroup',children=[
    group('Beleef',groups),group('Tests',[key(p) for p in test_files+[clip]]),
    group('Products',[key(app+'Product'),key(tests+'Product')])],sourceTree='<group>')
proxy=obj('Proxy','PBXContainerItemProxy',containerPortal=key('Project'),proxyType=1,
          remoteGlobalIDString=key(app),remoteInfo=app)
dependency=obj('Dependency','PBXTargetDependency',target=key(app),targetProxy=proxy)
for name,sources,kind in [(app,app_files,'application'),(tests,test_files,'bundle.unit-test')]:
    phases=[]
    for label,paths in [('Sources',sources),('Frameworks',[]),('Resources',[assets] if name==app else [clip])]:
        phases.append(obj(name+label,'PBX'+label+'BuildPhase',buildActionMask=2147483647,
                   files=[key('build '+p) for p in paths],runOnlyForDeploymentPostprocessing=0))
    obj(name,'PBXNativeTarget',buildConfigurationList=configs(name),buildPhases=phases,buildRules=[],
        dependencies=[] if name==app else [dependency],name=name,productName=name,
        productReference=key(name+'Product'),productType='com.apple.product-type.'+kind)
obj('Project','PBXProject',attributes={'BuildIndependentTargetsInParallel':'YES','LastSwiftUpdateCheck':'1600',
    'LastUpgradeCheck':'1600','TargetAttributes':{key(app):{'CreatedOnToolsVersion':'16.0'},
    key(tests):{'CreatedOnToolsVersion':'16.0','TestTargetID':key(app)}}},
    buildConfigurationList=configs('Project'),compatibilityVersion='Xcode 14.0',developmentRegion='en',
    hasScannedForEncodings=0,knownRegions=['en','Base'],mainGroup=key('mainGroup'),productRefGroup=key('Group Products'),
    projectDirPath='',projectRoot='',targets=[key(app),key(tests)])
contents={'archiveVersion':1,'classes':{},'objectVersion':56,'objects':objects,'rootObject':key('Project')}
(project/'project.pbxproj').write_text('// !$*UTF8*$!\n'+serialize(contents)+'\n',encoding='utf-8')

def reference(name):
    suffix='.app' if name==app else '.xctest'
    return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{key(name)}" BuildableName="{name}{suffix}" BlueprintName="{name}" ReferencedContainer="container:Beleef.xcodeproj"/>'
A,T=reference(app),reference(tests)
scheme=f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries>
      <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{A}</BuildActionEntry>
      <BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">{T}</BuildActionEntry>
    </BuildActionEntries>
  </BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
    <Testables><TestableReference skipped="NO" parallelizable="NO">{T}</TestableReference></Testables>
    <MacroExpansion>{A}</MacroExpansion>
  </TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
    <BuildableProductRunnable runnableDebuggingMode="0">{A}</BuildableProductRunnable>
  </LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">
    <BuildableProductRunnable runnableDebuggingMode="0">{A}</BuildableProductRunnable>
  </ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
(scheme_dir/'Beleef.xcscheme').write_text(scheme)
print('Wrote Xcode project:',len(app_files),'app sources,',len(test_files),'test sources.')
