"""Build the LOD HD Player v0.2.0-beta Full-ZIP release and its latest.json on top of the published v0.1.9-beta ZIP.

Same method as build_player_v018.py. The base is the exact published Player v0.1.9 ZIP. Only the engine, the launcher
files and built-in NPC batches may change: every other catalog asset, state file and dependency must already be in the
base. The engine is a clean offline build of HEAD.

    python -I build_player_v020.py <Windows x64 Java 25 folder> <v0.1.9 ZIP> <new output folder> --npc-packages <AI_Models/NPC>
"""
import argparse
import json
import subprocess
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_player_v014 as release
import whats_new
from build_player_v013 import CATALOG, TOOL, require, sha
from stage_player_v016 import build_jar

_shared_wrapper = release.wrapper


def wrapper(action):
    """Play HD ends its batch context before the manager runs, as Update and Uninstall do, so that an update started from
    the Play HD message can replace this file while it is running. A failure still holds the window open."""
    if action != 'PlayHD':
        return _shared_wrapper(action)
    prefix, command = release.legacy_wrapper(action).split(b'"%PS51%" -NoProfile', 1)
    launch, _ = command.split(b'\r\n', 1)
    return prefix + b'(goto) 2>nul & "%PS51%" -NoProfile' + launch + b' || (pause & "%ComSpec%" /d /c exit 2)\r\n'


release.wrapper = wrapper

BASE_SHA = '49710099511ba8f512232bd81d22f84e06b5b3fd31f524e474fc310edf68d5cd'
BASE_RELEASE = 'sc-hd-player-v0.1.9-beta'
VERSION = '0.2.0-beta'
SUMMARY = 'Optional HD menus, battle text, dialogue boxes, battle arenas, interface mods and 60 FPS (Experimental) battles, and straighter standing villagers. Play HD can now tell you when a newer version is out (on by default, one daily check, can be turned off).'
# Tracked runtime files under these folders are shipped as state files. A catalog pin that differs from the base ZIP (a changed
# file) or a pinned file the base never had (an added one) is taken from the built commit, in the line-ending form the pin
# names. After the package is assembled every tracked file is checked again, and the build stops on any gap.
STATE_PREFIXES = ('gfx/', 'lang/', 'patches/')
LAUNCHERS = ('Launch-HDRelease.ps1', 'HD Backgrounds.cmd', 'Scenery-Configuration.ps1',
             'scenery-seed.json', 'Scenery-Configurator.ps1', 'Scenery-Window.ps1', 'Scenery-Window-Model.ps1', 'scenery-window-text.json',
             'Cast-Drawing.xaml', 'Set up the 4K pack.html')


def add_start_tip(manager):
    """The one-time 4K pack tip goes behind the updater part's empty Show-StartTip, so the shared updater files stay as they are.
    The rendered manager is bytes (as the shared builder writes it); text is accepted too."""
    as_bytes = isinstance(manager, bytes)
    text = manager.decode('utf-8') if as_bytes else manager
    stub = 'function Show-StartTip([string]$Root) { }'
    require(text.count(stub) == 1, 'The start tip hook is missing or repeated in the manager')
    tip = (TOOL / 'Player-StartTip.ps1.in').read_text(encoding='utf-8')
    require(tip.isascii(), 'The start tip must be plain ASCII')
    text = text.replace(stub, tip[tip.index('function Show-StartTip'):].rstrip())
    return text.encode('utf-8') if as_bytes else text


def tracked(commit, prefixes):
    out = subprocess.run(['git', '-C', str(TOOL.parents[1]), 'ls-tree', '-r', '--name-only', commit, *prefixes], check=True,
                         capture_output=True, text=True).stdout
    return [line for line in out.split('\n') if line]


def blobs(commit, paths):
    """Contents of the given files at the commit, read with one git process."""
    process = subprocess.Popen(['git', '-C', str(TOOL.parents[1]), 'cat-file', '--batch'], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    found = {}
    for path in paths:
        process.stdin.write(f'{commit}:{path}\n'.encode('utf-8'))
        process.stdin.flush()
        header = process.stdout.readline().split()
        require(len(header) == 3 and header[1] == b'blob', f'Not a file in the built commit: {path}')
        found[path] = process.stdout.read(int(header[2]))
        process.stdout.read(1)
    process.stdin.close()
    process.wait()
    return found


BINARY_SUFFIXES = ('.png', '.jpg', '.jpeg', '.mp4', '.jar', '.ogg', '.bin', '.ttf', '.zip', '.tim')


def is_binary(path):
    return path.lower().endswith(BINARY_SUFFIXES)


def plain_text(data, path):
    # Only text files may differ in line endings; a binary file (png, mp4) is compared byte for byte.
    return data if is_binary(path) else data.replace(b'\r\n', b'\n')


def line_forms(data, path=''):
    if is_binary(path):
        return (data,)
    plain = data.replace(b'\r\n', b'\n')
    return data, plain, plain.replace(b'\n', b'\r\n')


def check_state_files(commit, catalog, rows, content):
    """Stops when a tracked runtime file is unpinned, missing from the package, or differs from the built commit."""
    paths = tracked(commit, STATE_PREFIXES)
    committed = blobs(commit, paths)
    for path in paths:
        require(path in catalog['state_files'], f'Tracked runtime file is not in the release catalog: {path}')
        row = rows.get('state/' + path)
        require(row is not None, f'Tracked runtime file is missing from the package: {path}')
        require(row['sha256'] == catalog['state_files'][path], f'Package copy differs from the catalog pin: {path}')
        if row['kind'] != 'object':
            continue  # supplied at install time (gfx/intro.mp4); the pin is checked at launch
        require(plain_text(content(row['sha256']), path) == plain_text(committed[path], path),
                f'Package copy differs from the built commit: {path}')
    print(f'STATE_FILES_CHECKED={len(paths)}')


def build(jdk, base_path, output, npc_packages=None):
    require(sha(base_path) == BASE_SHA, f'Expected the exact published {BASE_RELEASE} ZIP')
    require('severed_chains_windows' not in str(output.resolve()).casefold(), 'Refusing the protected installation')
    require(not release.git('status', '--porcelain'), 'Commit every change before packaging')
    commit = release.git('rev-parse', 'HEAD')
    jar = build_jar(jdk, commit)
    catalog = json.loads(CATALOG.read_bytes())
    sources = {}

    with zipfile.ZipFile(base_path) as base:
        index = json.loads(base.read('distribution-index.json'))
        require(index['release'] == BASE_RELEASE, 'Unexpected base release')
        rows = {row['path']: row for row in index['files']}

        def add(path, data):
            digest = sha(data)
            rows[path] = dict(path=path, bytes=len(data), kind='object', sha256=digest)
            sources[digest] = data

        # Built-in NPC batches are the only assets that may be newer than the base.
        npc = 'assets/npc/'
        for path in [path for path in rows if path.startswith('runtime/' + npc) and path.removeprefix('runtime/') not in catalog['assets']]:
            del rows[path]
        for prefix, files in (('runtime/', catalog['assets']), ('state/', catalog['state_files'])):
            for path, digest in files.items():
                if path.startswith(npc) and rows.get(prefix + path, {}).get('sha256') != digest:
                    require(npc_packages is not None, f'Give --npc-packages for the new asset {path}')
                    data = (npc_packages / path.removeprefix(npc)).read_bytes()
                    require(sha(data) == digest, f'NPC package differs from the catalog: {path}')
                    add(prefix + path, data)
                if prefix == 'state/' and path.startswith(STATE_PREFIXES) and rows.get(prefix + path, {}).get('sha256') != digest:
                    committed = blobs(commit, [path])[path]
                    data = next((form for form in line_forms(committed, path) if sha(form) == digest), None)
                    require(data is not None, f'The built commit does not match the catalog pin: {path}')
                    add(prefix + path, data)
                    print(f'STATE_FILE_UPDATED={path}')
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
        # write_release adds this release's copies of these.
        for front in (*release.installed_front(), 'runtime/commands/backgrounds.cmd.txt'):
            del rows[front]
        check_state_files(commit, catalog, rows, lambda digest: sources[digest] if digest in sources else base.read(release.object_name(digest)))
        index.update(built_commit=commit, runtime_lock_sha256=rows['runtime/runtime-lock.json']['sha256'],
                     catalog_sha256=sha(CATALOG), files=list(rows.values()))
        # The test fixture of the Chinese project's settings must never reach players, and the English updater has no Chinese in it.
        require(not any('fixtures' in path.lower() or 'chinese' in path.lower() for path in rows), 'A test fixture or Chinese file is in the package')
        for part in (*release.MANAGER_PARTS, 'Update-Check.ps1.in'):
            text = release.part(part)
            require(text.isascii() and not any(name in text for name in ('Player-Chinese', 'player-chinese')), f'Chinese text or address in {part}')
        news = whats_new.read(TOOL / 'whats-new.json', VERSION, ['en'])
        return release.write_release(output, index, sources, base, VERSION, SUMMARY, news=news, edit=add_start_tip)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('jdk', type=Path)
    parser.add_argument('base', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--npc-packages', type=Path, help='folder written by add_npc_batch.py')
    arguments = parser.parse_args()
    package = build(arguments.jdk.resolve(), arguments.base, arguments.output, arguments.npc_packages)
    print(f'{package} ({package.stat().st_size:,} bytes)')