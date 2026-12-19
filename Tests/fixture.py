"""Construct a one-bone 3.8 test rig using the original sample's paw attachment."""
import json
import shutil
import struct
from pathlib import Path
from sys import argv

root = Path(argv[1])
folder = root / 'models' / 'fixture'
folder.mkdir(parents=True, exist_ok=True)

def string(text):
    return bytes([len(text)+1])+text.encode('ascii')

def floats(*numbers):
    return struct.pack('>'+'f'*len(numbers), *numbers)

data = string('test')+string('3.8.99')+floats(0,0,46,46)+bytes([0,1])+string('paw')
data += bytes([1])+string('root')+floats(0,0,0,1,1,0,0,0)+bytes([0,0])
data += bytes([1])+string('slot')+bytes([0])+bytes([255]*8)+bytes([1,0])
data += bytes([0,0,0,1,0,1,1,0,0,0])+floats(0,0,0,1,1,46,46)+bytes([255]*4)
data += bytes([0,0,1])+string('Idle')+bytes([0,1,0,1,0,2])
data += floats(0,0)+bytes([0])+floats(1,360)+bytes(6)
(folder/'Sample.skel').write_bytes(data)
src = Path('dist/ArkMates.app/Contents/Resources/Example')
shutil.copyfile(src/'Mochi.atlas',folder/'Sample.atlas')
shutil.copyfile(src/'Mochi.png',folder/'Mochi.png')
files = {'.atlas':['Sample.atlas'],'.skel':['Sample.skel'],'.png':['Mochi.png']}
(root/'models_data.json').write_text(json.dumps({'data':{'fixture':{'name':'Test','assetList':files}}}))
