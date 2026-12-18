#!/usr/bin/env python3
"""Pass legacy observations through the exact C functions linked to the phone target.
These are geometric diagnostics. No physical verification is implied."""
from ctypes import CDLL, c_double as Real, c_int32 as Int, Structure, POINTER
import json
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
import argparse
import sys
import os
import replay

class Wall(Structure):
    _fields_=[(k,Real) for k in ('ax','ay','bx','by')]

def run(paths):
    root=Path(__file__).resolve().parent.parent
    walls_total=total=groups=0
    with TemporaryDirectory() as t:
        shared=Path(t)/('field.dylib' if sys.platform=='darwin' else 'field.so')
        subprocess.run([os.environ.get('CC','cc'),'-std=c11','-fPIC',
                        '-dynamiclib' if sys.platform=='darwin' else '-shared',
                        '-I'+str(root/'Beleef/Rules/include'),str(root/'Beleef/Rules/FieldRules.c'),
                        '-o',str(shared),'-lm'],check=True)
        lib=CDLL(str(shared))
        lib.bl_usable.argtypes=[Real]*6
        lib.bl_usable.restype=Int
        for fn in [lib.bl_open_ends,lib.bl_duplicate_pairs]:
            fn.argtypes=[POINTER(Wall),Int,Real]
            fn.restype=Int
        for path in paths:
            for piece in replay.run(path):
                for story in piece["groups"]:
                    groups+=1
                    export=Path(t)/f'part-{groups}.json'
                    replay.run(path,piece["piece"],story["story"],export)
                    parts=json.loads(export.read_text())['segments']
                    walls=[]
                    for s in parts:
                        args=[s[k][axis] for k in ['start','end'] for axis in ['x','y']]
                        assert lib.bl_usable(*args,s["base"],s["height"])==1, "Unexpected rejected measurement"
                        if s['kind']=='wall': walls.append(Wall(*args))
                    a=(Wall*len(walls))(*walls)
                    original=bytes(a)
                    ends=lib.bl_open_ends(a,len(a),.10)
                    pairs=lib.bl_duplicate_pairs(a,len(a),.04)
                    assert 0 <= ends <= len(walls)*2
                    assert 0 <= pairs <= len(walls)*(len(walls)-1)//2
                    assert bytes(a)==original
                    total+=len(parts)
                    walls_total+=len(walls)
                    print(f'Part {groups}: {len(walls)} walls; {ends} isolated endpoints; {pairs} possible duplicate pairs')
    assert (groups,walls_total,total)==(7,155,213)
    print('PASS: 213 observed segments passed native validation, 155 walls checked for gaps and duplicates without mutation.')
if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('paths',type=Path,nargs=3)
    run(parser.parse_args().paths)
