"""The updater functions as the builder puts them into the manager, for Test-UpdateOffer.ps1 and Test-UpdateDownload.ps1.

render_updater.py <folder>          english.ps1, chinese.ps1, and their check scripts
render_updater.py <folder> <port>   the same, but the release addresses lead to update_server.py on this PC, and the fixture
                                    releases site-14 (installed with Setup), and served/v0.1.15-beta and served/v0.1.16-beta
"""
import json
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_player_v014 as release

LOCAL = (
    ('$repository = "https://github.com/', '$repository = "http://127.0.0.1:{port}/'),
    ("$To.Scheme -cne 'https' -or !$To.IsDefaultPort -or", "$To.Scheme -cne 'http' -or"),
    ("$From.Host -cne 'github.com'", "$From.Host -cne '127.0.0.1'"),
    ("return $To.Host -ceq 'github.com'", "return $To.Host -ceq '127.0.0.1'"),
    ("$To.Host -cin 'release-assets.githubusercontent.com','objects.githubusercontent.com'", "$To.Host -ceq 'localhost'"),
    ("if ($next.Host -ceq 'github.com')", "if ($next.Host -ceq '127.0.0.1')"),
)
shared_part = release.part


def use_local_server(port):
    def part(name):
        text = shared_part(name)
        if name == 'Player-Release.ps1.in':
            for old, new in LOCAL:
                assert text.count(old) == 1, old
                text = text.replace(old, new.format(port=port))
        return text
    release.part = part


def render(output):
    # The Chinese settings of its own project, or the copy kept for the tests where there is no such project
    chinese = release.TOOL / 'chinese/update-settings.json'
    if not chinese.exists():
        chinese = release.TOOL / 'tests/fixtures/chinese-update-settings.json'
    for name, settings in (('english', release.TOOL / 'update-settings.json'), ('chinese', chinese)):
        release.UPDATE_SETTINGS = settings
        parts = [part for part in release.MANAGER_PARTS if part not in ('Player-Upgrade.ps1.in', 'Player-Manager-Main.ps1.in')]
        (output / f'{name}.ps1').write_bytes('\n'.join(map(release.part, parts)).encode('ascii'))
        (output / f'{name}-check.ps1').write_bytes(release.update_check())


def releases(output, port):
    import player_updater_fixtures as fixtures
    release.UPDATE_SETTINGS = release.TOOL / 'update-settings.json'
    files = {
        'runtime/Launch-HDRelease.ps1': fixtures.LAUNCHER, 'runtime/runtime-lock.json': b'{"fixture":true}\n',
        'runtime/replaced.bin': b'original content', 'state/.hd-state-v1': b'sc-hd-m3-2b',
        'state/gfx/intro.mp4': b'locally supplied intro',
        # Random, so that the ZIP stays about 3 MB
        'runtime/large.bin': __import__('random').Random(1).randbytes(3 << 20),
    }
    for number in (14, 15, 16):
        version = f'0.1.{number}-beta'
        mapping = dict(files, **{'runtime/replaced.bin': f'content {number}'.encode()})
        rows = [dict(path=path, bytes=len(data), sha256=release.sha(data),
                     kind='local' if path == 'state/gfx/intro.mp4' else 'object') for path, data in mapping.items()]
        index = dict(schema='sc-hd-content-addressed-v1', runtime_lock_sha256=release.sha(files['runtime/runtime-lock.json']), files=rows)
        folder = output / 'served' / f'v{version}'
        news = [dict(version=version, en=[f'News of {number}', 'Second line', 'Third line'])]
        asset = release.write_release(folder, index, {release.sha(data): data for data in mapping.values()}, None, version, 'Fixture', news=news)
        manifest = json.loads((folder / 'latest.json').read_bytes())
        manifest['download_url'] = manifest['download_url'].replace('https://github.com/', f'http://127.0.0.1:{port}/')
        (folder / 'latest.json').write_bytes(release.encoded(manifest))
        if number == 14:
            with zipfile.ZipFile(asset) as bundle:
                bundle.extractall(output / 'site-14')


if __name__ == '__main__':
    output = Path(sys.argv[1])
    output.mkdir(parents=True, exist_ok=True)
    if len(sys.argv) > 2:
        use_local_server(sys.argv[2])
        releases(output, sys.argv[2])
    render(output)
