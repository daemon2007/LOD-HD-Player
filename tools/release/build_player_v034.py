"""Build the US Player from the published v0.3.2-beta ZIP. Run with JDK, base ZIP and a fresh output directory."""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_player_v032 as previous
import whats_new
from build_player_v013 import TOOL, require

BASE_SHA = 'bd829c57e184be0e074bc66bc01b7d33ef9436a49f5ae3d294e0b5e58b81e974'
BASE_RELEASE = 'sc-hd-player-v0.3.2-beta'
VERSION = '0.3.4-beta'
SUMMARY = "HD Backgrounds can now download, verify and install qmqz's optional 4K pack."


def pack_files():
    """Reuse the updater's transfer routines locally. Its routing and settings stay GitHub-only."""
    config = (TOOL / 'pack.json').read_bytes()
    pin = json.loads(config)
    require(len(bytes.fromhex(pin['sha256'])) == 32 and min(pin['archiveBytes'], pin['unpackedBytes']) > 0,
            'Missing verified pack metadata')
    download = (TOOL / 'Player-Download.ps1.in').read_text(encoding='utf-8')
    transfer = (download[:download.index('# The unfinished file')] +
                download[download.index('function Get-FileLength'):download.index('function Remove-PartialDownloads')] +
                download[download.index('function Get-ReleaseZipFolders'):download.index('function Find-ReleaseZip')] +
                download[download.index('function Wait-Download'):download.index('# ---- Progress')])
    # Only the installer may delete its own partial, after extraction and a successful scan.
    require(transfer.count('[IO.File]::Delete($Path)') == 3, 'Review transfer cleanup before packaging')
    transfer = transfer.replace('[IO.File]::Delete($Path)', "Stop-Update 'wrongFile'")
    script = (TOOL / 'Scenery-Pack.ps1').read_text(encoding='utf-8')
    require(script.count('# @PACK_TRANSFER@') == 1, 'Missing transfer insertion point')
    script = script.replace('# @PACK_TRANSFER@', transfer)
    return {'Scenery-Pack.ps1': script.encode('ascii'), 'ExtractPack.java': (TOOL / 'ExtractPack.java').read_bytes(),
            'pack.json': config}


def build(jdk, base, output):
    settings = previous.release.update_settings()
    require(settings['repository'] == 'daemon2007/LOD-HD-Player' and 'mirrorBaseUrl' not in settings,
            'US Player updates must stay on GitHub')
    history = json.loads((TOOL / 'whats-new.json').read_bytes())
    news = whats_new.check([dict(version=VERSION, en=[
        SUMMARY,
        'Fixes HD character display for Rose on the Phantom Ship and for Rose, Shana and Kongol in Fueno.',
        'Choose a folder outside Player. Interrupted downloads can resume there.',
        'Player can reuse a matching ZIP and keeps your original file.'
    ])] + history, VERSION, ['en'])
    # All catalog assets must already match the published ZIP. No new model inputs.
    return previous.build(jdk, base, output, None, base_sha=BASE_SHA, base_release=BASE_RELEASE,
                          version=VERSION, summary=SUMMARY, extra_runtime=pack_files(), news=news)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('jdk', 'base', 'output'):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    package = build(args.jdk.resolve(), args.base, args.output)
    print(f'{package} ({package.stat().st_size:,} bytes)')
