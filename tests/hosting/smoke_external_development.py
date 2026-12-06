#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise mount refusal, child cache routing and temporary-file cleanup."""
import importlib.util
import ast
import os
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('external_development', ROOT / 'tools/development/run_external.py')
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


def main():
    output = ROOT / 'local-only/research/external-development'
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output, prefix='checks-') as name:
        base = Path(name)
        marker = base / 'unexpected-command'
        command = [sys.executable, '-c', f'from pathlib import Path; Path({str(marker)!r}).touch()']
        for invalid in [base / 'absent-volume', Path('/')]:
            try:
                runner.run(command, invalid)
            except ValueError:
                pass
            else:
                raise AssertionError('An absent or internal volume was accepted')
            assert not marker.exists() and not (invalid / '.zgtasa-development-cache').exists()
        fake = base / 'volume'
        fake.mkdir()
        # A mocked external mount still exercises real containment and symlinks.
        with patch.object(Path, 'is_mount', return_value=True), patch.object(runner, 'internal_device', return_value=-1):
            runner.require_external(fake, [fake / 'future/output'])
            for path in [base / 'outside', fake / 'escape/output']:
                if path.name == 'output':
                    (fake / 'escape').symlink_to(base, target_is_directory=True)
                try:
                    runner.require_external(fake, [path])
                except ValueError:
                    pass
                else:
                    raise AssertionError('An escaping path was accepted')
        root = fake / 'checkout'
        root.mkdir()
        # Only the volume authority is mocked here. A real child process proves
        # tempfile and inherited cache destinations, exit status, and cleanup.
        child = """import os,tempfile,pathlib
volume=pathlib.Path(os.environ['ZGTA_BUILD_VOLUME'])
assert os.environ['ZGTA_EXTERNAL_DEVELOPMENT_ACTIVE']=='1'
for key in %r:
    assert pathlib.Path(os.environ[key]).is_relative_to(volume),key
assert pathlib.Path(tempfile.gettempdir()).is_relative_to(volume)
with tempfile.NamedTemporaryFile() as f:
    assert pathlib.Path(f.name).is_file()
raise SystemExit(7)
""" % list(runner.CACHES)
        with patch.object(runner, 'require_external'):
            assert runner.run([sys.executable, '-c', child], fake, root) == 7
        assert not list((root / 'local-only/process-tmp').iterdir())
        assert all((fake / '.zgtasa-development-cache' / value).is_dir() for value in runner.CACHES.values())
        # These used to bypass TMPDIR with persistent boot-disk compiler caches
        # and two debug output trees. Inspect arguments, not comments or fixtures.
        legacy_prefix = '/private' + '/tmp/'
        for path in (ROOT / 'tests').rglob('*.py'):
            for value in ast.walk(ast.parse(path.read_text())):
                if isinstance(value, ast.Constant) and isinstance(value.value, str):
                    assert not value.value.startswith(legacy_prefix), (path, value.value)
    # A direct build invocation must refuse a missing configured drive before
    # doing even dependency checks. This exercises the actual shell entry point.
    if sys.platform == 'darwin':
        import subprocess
        environment = dict(os.environ, ZGTA_BUILD_VOLUME=str(output / 'absent-volume'))
        environment.pop('ZGTA_EXTERNAL_DEVELOPMENT_ACTIVE', None)
        failed = subprocess.run(['/bin/zsh', str(ROOT / 'build_native.sh'), '--help'],
                                env=environment, capture_output=True, text=True, timeout=60)
        assert failed.returncode != 0 and 'not mounted' in failed.stderr, failed
        assert not (output / 'absent-volume').exists()
    print('PASS external development: invalid mounts and symlink escapes refused; real child caches/temp on configured volume; temporary files removed; exit code preserved')


if __name__ == '__main__':
    main()
