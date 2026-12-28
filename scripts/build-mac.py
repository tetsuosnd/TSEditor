"""Assemble a local, ad-hoc signed Electron application on macOS."""
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

project = Path(__file__).resolve().parents[1]
pkg = json.loads((project / 'package.json').read_text())
runtime = next((d for d in (project / '.runtime', project / 'node_modules/electron/dist')
                if (d / 'Electron.app').is_dir()), None)
if not runtime:
    raise SystemExit('Run npm install first.')
if (runtime / 'version').read_text().strip().lstrip('v') != pkg['devDependencies']['electron']:
    raise SystemExit('Electron version mismatch')
dist = project / 'dist'
dist.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir="/tmp") as tmp:
    bundle = Path(tmp) / 'TSEditor.app'
    subprocess.run(['ditto','--norsrc','--noextattr', runtime / 'Electron.app', bundle], check=True)
    contents = bundle / 'Contents'
    resources = contents / 'Resources'
    (resources / 'default_app.asar').unlink()
    shutil.copyfile(project / 'Assets/AppIcon.icns', resources / 'AppIcon.icns')
    app = resources / 'app'
    app.mkdir()
    for name in ('package.json main.js preload.js frame.js ui.js workspace.js templates.js preambles.js tex.js '
                 'workspace.html index.html bridge.lua lab.py').split():
        shutil.copy2(project / name, app / name)
    for name in ['LICENSE', 'LICENSES.chromium.html']:
        shutil.copy2(runtime / name, resources / name)
    plist = contents / 'Info.plist'
    info = plistlib.loads(plist.read_bytes())
    info.pop('ElectronAsarIntegrity',None)
    info.update(CFBundleIconFile='AppIcon.icns', CFBundleDisplayName='TSEditor', CFBundleName='TSEditor',
                CFBundleIdentifier='com.tetsuosnd.tseditor', CFBundleExecutable='TSEditor',
                CFBundleShortVersionString=pkg['version'], CFBundleVersion=pkg['version'])
    plist.write_bytes(plistlib.dumps(info))
    (contents / 'MacOS/Electron').rename(contents / 'MacOS/TSEditor')
    subprocess.run(['codesign','--force','--deep','--sign','-',bundle],check=True)
    subprocess.run(['codesign','--verify','--strict','--deep',bundle],check=True)
    final = dist / bundle.name
    with tempfile.TemporaryDirectory(dir=dist) as stage:
        new = Path(stage) / bundle.name
        subprocess.run(['ditto','--norsrc','--noextattr',bundle,new],check=True)
        subprocess.run(['codesign','--verify','--deep',new],check=True)
        if final.exists():
            final.rename(Path(stage) / 'previous.app')
        new.rename(final)
    print(final)
