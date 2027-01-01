"""Build the LOD HD Player v0.3.2-beta Full-ZIP and latest.json from the published v0.3.1-beta ZIP.

The three promoted Dart derivatives must match the committed catalog. Other runtime assets and dependencies
come from the exact published v0.3.1-beta base. The engine is a clean offline build of HEAD.

    python -I -B build_player_v032.py <Windows x64 Java 25 folder> <v0.3.1 ZIP> <new output folder> --ai-models <AI_Models>
"""
import argparse
import json
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_player_v014 as release
import build_player_v021 as v021
import build_player_v030 as v030
import whats_new
from build_player_v013 import CATALOG, TOOL, require, sha
from stage_player_v016 import build_jar

release.wrapper = v021.wrapper

# Published US v0.3.1-beta ZIP SHA-256.
BASE_SHA = '5198788b6174a3564dcd57ea9438622c8394b22cd43bcd7f3ad23b88810540dd'
BASE_RELEASE = 'sc-hd-player-v0.3.1-beta'
VERSION = '0.3.2-beta'
SUMMARY = 'Smoother battle animations, upgraded HD effects, and updated skin and hair for HD Dart.'
MAX_INDEX_BYTES = v030.MAX_INDEX_BYTES

STATE_PREFIXES = v021.STATE_PREFIXES
LAUNCHERS = v021.LAUNCHERS

PROMOTED_FOLDERS = {
    'assets/p218/runtime-rig-v6/': 'Dart/V3/Field/Derivatives/runtime-rig-v6',
    'assets/p218/runtime-rig-v6-weapon/': 'Dart/V3/Field/Derivatives/runtime-rig-v6-weapon',
    'assets/p219/battle-rig-v3/': 'Dart/V3/Battle/Derivatives/battle-rig-v3',
}
REPLACED_PREFIXES = (
    'assets/p218/runtime-rig-v5/',
    'assets/p218/runtime-rig-v3/',
    'assets/p219/battle-rig-v2/',
)


def build(jdk, base_path, output, ai_models, *, base_sha=BASE_SHA, base_release=BASE_RELEASE,
          version=VERSION, summary=SUMMARY, extra_runtime=None, news=None):
    require(sha(base_path) == base_sha, f'Expected the exact published {base_release} ZIP')
    require('severed_chains_windows' not in str(output.resolve()).casefold(), 'Refusing the protected installation')
    require(not release.git('status', '--porcelain'), 'Commit every change before packaging')
    commit = release.git('rev-parse', 'HEAD')
    jar = build_jar(jdk, commit)
    catalog = json.loads(CATALOG.read_bytes())
    v030.validate_hd_actors(catalog, None, allow_partial_dragoons=False)
    sources = {}

    with zipfile.ZipFile(base_path) as base:
        index = json.loads(base.read('distribution-index.json'))
        require(index['release'] == base_release, 'Unexpected base release')
        rows = {row['path']: row for row in index['files']}
        for path in list(rows):
            if path.startswith('runtime/') and path.removeprefix('runtime/').startswith(REPLACED_PREFIXES):
                require(path.removeprefix('runtime/') not in catalog['assets'], f'Retired asset still pinned: {path}')
                del rows[path]

        def add(path, data):
            digest = sha(data)
            rows[path] = dict(path=path, bytes=len(data), kind='object', sha256=digest)
            sources[digest] = data

        for prefix, files in (('runtime/', catalog['assets']), ('state/', catalog['state_files'])):
            for path, digest in files.items():
                current = rows.get(prefix + path, {}).get('sha256')
                if prefix == 'runtime/' and current != digest:
                    for promoted_prefix, folder in PROMOTED_FOLDERS.items():
                        if path.startswith(promoted_prefix):
                            require(ai_models is not None, f'Expected the base to supply the catalog asset: {path}')
                            source_file = ai_models / folder / path.removeprefix(promoted_prefix)
                            require(source_file.is_file() and not source_file.is_symlink(), f'Missing promoted asset: {path}')
                            data = source_file.read_bytes()
                            require(sha(data) == digest, f'Promoted asset differs from the catalog: {path}')
                            add(prefix + path, data)
                            print(f'RUNTIME_ASSET_PROMOTED={path}')
                            break
                if prefix == 'state/' and path.startswith(STATE_PREFIXES) and current != digest:
                    committed = v021.blobs(commit, [path])[path]
                    data = next((form for form in v021.line_forms(committed, path) if sha(form) == digest), None)
                    require(data is not None, f'The built commit does not match the catalog pin: {path}')
                    add(prefix + path, data)
                    print(f'STATE_FILE_UPDATED={path}')
                require(prefix + path in rows, f'Missing catalog file in package: {path}')
                require(rows[prefix + path]['sha256'] == digest, f'Catalog file differs from the base: {path}')

        lock = json.loads(base.read(release.object_name(rows['runtime/runtime-lock.json']['sha256'])))
        engine = lock['classpath'][0]
        require(engine['role'] == 'engine', 'Unexpected base runtime lock')
        del rows['runtime/' + engine['path']]
        name = f'lod-game-{commit}.jar'
        data = jar.read_bytes()
        engine.update(component=commit, file=name, path=name, bytes=len(data), sha256=sha(data))
        add('runtime/' + name, data)
        add('runtime/runtime-lock.json', json.dumps(lock, indent=2).encode('utf-8'))
        for launcher in LAUNCHERS:
            add('runtime/' + launcher, (TOOL / launcher).read_bytes())
        for path, data in (extra_runtime or {}).items():
            add('runtime/' + path, data)
        # write_release adds this release's copies of these.
        for front in (*release.installed_front(), 'runtime/commands/backgrounds.cmd.txt',
                      'runtime/Update-Check.ps1', 'runtime/Player-Window.ps1', 'runtime/Style.xaml'):
            del rows[front]
        v030.check_unlisted_rows(rows, catalog, name)
        v021.check_state_files(commit, catalog, rows,
                               lambda digest: sources[digest] if digest in sources else base.read(release.object_name(digest)))
        index.update(built_commit=commit, runtime_lock_sha256=rows['runtime/runtime-lock.json']['sha256'],
                     catalog_sha256=sha(CATALOG), files=list(rows.values()))
        # The test fixture of the Chinese project's settings must never reach players, and the English updater has no Chinese in it.
        require(not any('fixtures' in path.lower() or 'chinese' in path.lower() for path in rows),
                'A test fixture or Chinese file is in the package')
        for part in (*release.MANAGER_PARTS, 'Update-Check.ps1.in'):
            text = release.part(part)
            require(text.isascii() and not any(item in text for item in ('Player-Chinese', 'player-chinese')),
                    f'Chinese text or address in {part}')
        if news is None:
            news = whats_new.read(TOOL / 'whats-new.json', version, ['en'])
        v030.check_index_size(index, version)
        target_path = release.write_release(output, index, sources, base, version, summary, news=news, edit=v021.add_start_tip)
        with zipfile.ZipFile(target_path) as bundle:
            index_size = bundle.getinfo('distribution-index.json').file_size
        if index_size > MAX_INDEX_BYTES:
            for written in (target_path, output / 'latest.json', output / 'SHA256SUMS.txt'):
                if written.exists():
                    written.unlink()
            sys.exit(f'distribution-index.json is too large for the updaters ({index_size} bytes > {MAX_INDEX_BYTES})')
        return target_path


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('jdk', type=Path)
    parser.add_argument('base', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--ai-models', type=Path, required=True, help='AI_Models folder containing the approved Dart V3 derivatives')
    arguments = parser.parse_args()
    package = build(arguments.jdk.resolve(), arguments.base, arguments.output, arguments.ai_models.resolve())
    print(f'{package} ({package.stat().st_size:,} bytes)')
