#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Run local development with temporary files and caches on a verified volume."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
CACHES = {
    'XDG_CACHE_HOME': 'xdg', 'PYTHONPYCACHEPREFIX': 'python',
    'PIP_CACHE_DIR': 'pip', 'UV_CACHE_DIR': 'uv',
    'npm_config_cache': 'npm', 'GOCACHE': 'go',
    'GOMODCACHE': 'go-modules', 'CCACHE_DIR': 'ccache',
    'HOMEBREW_CACHE': 'homebrew', 'CLANG_MODULE_CACHE_PATH': 'clang',
    'SWIFT_MODULECACHE_PATH': 'swift',
    'ZGTA_DEVELOPMENT_CACHE_DIRECTORY': 'foundation',
}


def internal_device():
    internal = Path('/System/Volumes/Data')
    if not internal.exists():
        internal = Path.home()
    return internal.stat().st_dev


def require_external(volume, paths):
    """Validate before creating directories, including resolved symlink targets."""
    volume = volume.resolve()
    if not volume.is_mount() or volume.stat().st_dev == internal_device():
        raise ValueError(f'The external development volume is not mounted: {volume}')
    for path in paths:
        resolved = path.resolve()
        existing = next(p for p in (resolved, *resolved.parents) if p.exists())
        if not resolved.is_relative_to(volume) or existing.stat().st_dev != volume.stat().st_dev:
            raise ValueError(f'Development path is outside the external volume: {path}')


def run(command, volume, root=ROOT):
    volume = volume.expanduser().resolve()
    cache = volume / '.zgtasa-development-cache'
    scratch = root / 'local-only/process-tmp'
    require_external(volume, [root, Path.cwd(), cache, scratch])
    cache.mkdir(exist_ok=True)
    scratch.mkdir(parents=True, exist_ok=True)
    environment = dict(os.environ, ZGTA_BUILD_VOLUME=str(volume),
                       ZGTA_EXTERNAL_DEVELOPMENT_ACTIVE='1')
    for variable, name in CACHES.items():
        folder = cache / name
        require_external(volume, [folder])
        folder.mkdir(exist_ok=True)
        environment[variable] = str(folder)
    with tempfile.TemporaryDirectory(prefix='run-', dir=scratch) as temporary:
        environment.update(TMPDIR=temporary + os.sep, TMP=temporary, TEMP=temporary)
        result = subprocess.run(command, env=environment)
    return result.returncode if result.returncode >= 0 else 128 - result.returncode


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--volume', type=Path, help='External mount, or use local-only/build-volume')
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    command = args.command[1:] if args.command[:1] == ['--'] else args.command
    if not command:
        parser.error('Supply a command after --')
    volume = args.volume or os.environ.get('ZGTA_BUILD_VOLUME')
    if volume is None:
        config = ROOT / 'local-only/build-volume'
        volume = config.read_text().strip() if config.is_file() else ''
    if not str(volume).strip():
        parser.error('Configure the external mount in local-only/build-volume or --volume')
    try:
        return run(command, Path(volume))
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == '__main__':
    raise SystemExit(main())
