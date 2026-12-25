"""Validate the distribution archive against the same checkout that passed make check."""
from pathlib import Path
import re
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOCS = ('SellThat/SellThat_Vanilla.toc', 'SellThat/SellThat_Camelot.toc')
REQUIRED = TOCS + (
    'SellThat/embeds.xml',
    'SellThat/Libs/LibStub/LibStub.lua',
    'SellThat/Libs/LibThatThat-1.0/LibThatThat-1.0.lua',
    'SellThat/Libs/LibThatThat-1.0/LICENSE',
    'SellThat/Media/icon.tga',
    'SellThat/LICENSE',
    'SellThat/THIRD_PARTY.md',
)

def manifest():
    names = subprocess.check_output(['git', 'ls-files', 'SellThat'], cwd=ROOT, text=True).splitlines()
    files = {name: (ROOT / name).read_bytes() for name in names}
    for name in ('LICENSE', 'THIRD_PARTY.md', 'CHANGELOG.md'):
        files['SellThat/' + name] = (ROOT / name).read_bytes()
    return files

def project_ids(toc):
    return re.findall(rb'^## (X-Curse-Project-ID|X-Wago-ID):[ \t]*([^\r\n]*)', toc, re.MULTILINE)

def check(path, expected):
    absent = [name for name in REQUIRED if name not in expected]
    if absent:
        raise ValueError('Checkout lacks required files: ' + ', '.join(absent))
    # The packager takes the first ID it finds in either TOC, so a difference is a mistake.
    if sorted(project_ids(expected[TOCS[0]])) != sorted(project_ids(expected[TOCS[1]])):
        raise ValueError('The TOC files have different store project IDs')
    with zipfile.ZipFile(path) as archive:
        names = [f.filename for f in archive.infolist() if not f.is_dir()]
        if len(names) != len(set(names)):
            raise ValueError('Duplicate archive entries')
        diff = set(names) ^ expected.keys()
        if diff:
            raise ValueError('Missing or unexpected package files: ' + ', '.join(sorted(diff)))
        for name, data in expected.items():
            if archive.read(name) != data:
                raise ValueError('Packaged file differs from checked source: ' + name)

if __name__ == '__main__':
    check(sys.argv[1], manifest())
    print('Verified distribution ZIP:', sys.argv[1])
