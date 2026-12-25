"""make package-check: the archive check, the release channels and the workflow rules. Standard library only."""
import io
import os
from pathlib import Path
import re
import subprocess
import unittest
import zipfile

from check_package import ROOT, TOCS, check, manifest

WORKFLOWS = ROOT / '.github' / 'workflows'


def run(*args, **env):
    return subprocess.run(args, cwd=ROOT, env=dict(os.environ, **env), capture_output=True, text=True)


class PackageTest(unittest.TestCase):
    def validate(self, contents, expected):
        out = io.BytesIO()
        with zipfile.ZipFile(out, 'w') as archive:
            for name, data in contents.items():
                archive.writestr(name, data)
        check(out, expected)

    def test_distribution(self):
        files = manifest()
        self.validate(files, files)
        for name, value in (
            ('SellThat/Libs/LibStub/LibStub.lua', None),
            ('SellThat/Media/icon.tga', None),
            ('SellThat/LICENSE', None),
            ('SellThat/THIRD_PARTY.md', None),
            ('SellThat/SellThat_Camelot.toc', None),
            ('SellThat/SellThat_Vanilla.toc', files[TOCS[0]] + b'changed'),
            ('SellThat/Makefile', b''),
            ('SellThat/SellThat/extra', b''),
            ('evidence/save.lua', b''),
        ):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, name):
                changed = files.copy()
                if value is None:
                    del changed[name]
                else:
                    changed[name] = value
                self.validate(changed, files)

    def test_file_missing_from_checkout(self):
        files = manifest()
        del files['SellThat/Media/icon.tga']
        with self.assertRaisesRegex(ValueError, 'Checkout lacks required files'):
            self.validate(files, files)

    def test_project_ids_match(self):
        files = manifest()
        files[TOCS[0]] += b'## X-Wago-ID: example\n'
        with self.assertRaisesRegex(ValueError, 'different store project IDs'):
            self.validate(files, files)


class ChannelTest(unittest.TestCase):
    def test_channels(self):
        for tag, channel in (
            ('v1.0.0', 'stable'), ('v0.36.2', 'stable'),
            ('v1.0.0-rc1', 'candidate'), ('v1.0.0-beta.2', 'candidate'), ('v1.0.0-alpha', 'candidate'),
            ('companion-v1.0.0', None), ('v1.0', None), ('1.0.0', None), ('v1.0.0-final', None),
            ('v01.0.0', None), ('', None),
        ):
            with self.subTest(tag=tag):
                result = run('sh', 'tools/release_channel.sh', tag)
                self.assertEqual(result.returncode == 0, channel is not None)
                self.assertEqual(result.stdout.strip(), channel or '')

    def test_publish_refused(self):
        for event, ref in (
            ('push', 'v1.0.0-rc1'), ('workflow_dispatch', 'v1.0.0'), ('push', 'companion-v1.0.0'),
        ):
            with self.subTest(event=event, ref=ref):
                result = run('bash', 'tools/package.sh', os.devnull, '--publish',
                             GITHUB_EVENT_NAME=event, GITHUB_REF='refs/tags/' + ref, GITHUB_REF_NAME=ref)
                self.assertNotEqual(result.returncode, 0)
                self.assertRegex(result.stderr, 'Publish only|never uploaded')


class WorkflowTest(unittest.TestCase):
    def read(self, name):
        return (WORKFLOWS / name).read_text(encoding='utf-8')

    def test_actions_are_pinned(self):
        for path in WORKFLOWS.glob('*.yml'):
            for action in re.findall(r'uses:\s*(\S+)', path.read_text(encoding='utf-8')):
                with self.subTest(workflow=path.name, action=action):
                    self.assertRegex(action, r'@[0-9a-f]{40}$')

    def test_one_checkthat_pin(self):
        pins = [re.findall(r'repository: NullStatBonus/wow-checkthat\s+ref: ([0-9a-f]{40})', self.read(name))
                for name in ('ci.yml', 'release.yml')]
        self.assertEqual(len(pins[0]), 1)
        self.assertEqual(pins[0], pins[1])

    def test_release_gates_and_tags(self):
        text = self.read('release.yml')
        for gate in ('make test ', 'make check ', 'make mutate', 'make test-ct ', 'make plan ', 'make test-size ',
                     'make package-check', 'check-version.sh', 'check-companion'):
            with self.subTest(gate=gate):
                self.assertLess(text.index(gate), text.index('tools/package.sh'))
        self.assertIn('tags: ["v*"]', text)
        self.assertNotIn('continue-on-error', text)
        self.assertNotIn('tags: ["v*"', self.read('companion-release.yml'))
        self.assertIn('--notes-file companion/RELEASE_NOTES.md', self.read('companion-release.yml'))
        self.assertTrue((ROOT / 'companion/RELEASE_NOTES.md').is_file())


if __name__ == '__main__':
    unittest.main()
