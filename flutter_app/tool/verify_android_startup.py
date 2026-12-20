"""Check reflective Android startup constructors in the optimized base module."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile


def verify_startup(bundle, manifest):
    android = '{http://schemas.android.com/apk/res/android}'
    required = {'androidx.work.impl.WorkDatabase_Impl',
                'androidx.work.WorkManagerInitializer'}
    required.update(m.attrib[android + 'name'] for m in manifest.iter('meta-data')
                    if m.get(android + 'value') == 'androidx.startup')
    sdk = Path(os.environ.get('ANDROID_HOME') or os.environ['ANDROID_SDK_ROOT'])
    versions = [p for p in (sdk / 'build-tools').glob('*/dexdump')
                if re.fullmatch(r'\d+\.\d+\.\d+', p.parent.name)]
    tool = max(versions, key=lambda p: tuple(map(int, p.parent.name.split('.'))))
    found = set()
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(bundle) as z:
        for name in z.namelist():
            if not re.fullmatch(r'base/dex/classes\d*\.dex', name):
                continue
            dex = z.extract(name, tmp)
            root = ET.fromstring(subprocess.check_output([tool, '-l', 'xml', dex]))
            for cls in root.iter('class'):
                if cls.get('abstract') != 'false' or cls.get('visibility') != 'public':
                    continue
                for ctor in cls.findall('constructor'):
                    if (ctor.get('static') == 'false' and ctor.get('visibility') == 'public'
                            and ctor.find('parameter') is None):
                        found.add(ctor.attrib['type'])
    if required - found:
        raise SystemExit('Missing public no-arg startup constructor: ' +
                         ', '.join(sorted(required - found)))
    print('Verified startup constructors:', ', '.join(sorted(required)))
