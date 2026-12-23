"""Small offline fixtures for Test-SetupResume.ps1: three extraction-capable Player releases and fake disc folders.

Builds on player_updater_fixtures (which also supplies the v0.1.3 legacy manager whose launcher cannot extract).
The release launcher here extracts when SRF_FAIL_EXTRACT is not 1 and fails like the real launcher when it is.
"""
import argparse
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_player_v014 import write_release
from build_player_v013 import sha
import player_updater_fixtures as base

LAUNCHER = b"""#requires -Version 5.1
param($JavaHome, $State, $TrustedRuntimeLockSha256, $RetailFiles, $ExtractionRoot, [string[]]$DiscImages, [switch]$VerifyOnly, [switch]$Native)
if ($ExtractionRoot) {
  Write-Host "Fixture extraction of $($DiscImages.Count) discs."
  if ($env:SRF_FAIL_EXTRACT -eq '1') {
    [Console]::Error.WriteLine('Dart Remaster HD Beta launcher failure: Java exited 1. Review the preflight message or debug.log in ' + $ExtractionRoot + '.')
    exit 2
  }
  [void][IO.Directory]::CreateDirectory((Join-Path $ExtractionRoot 'files'))
  [IO.File]::WriteAllText((Join-Path $ExtractionRoot 'files/version'), '5')
  exit 0
}
if (!$VerifyOnly) { throw 'Fixture launcher is verification-only.' }
Write-Host 'Fixture runtime verified.'
"""

VOLUMES = ('SCUS94491', 'SCUS94584', 'SCUS94585', 'SCUS94586')


def descriptor(volume, system='PLAYSTATION'):
    header = bytearray(72)
    header[0] = 1
    header[1:6] = b'CD001'
    header[6] = 1
    header[8:40] = system.encode('ascii').ljust(32, b' ')
    header[40:72] = volume.encode('ascii').ljust(32, b' ')
    return bytes(header)


def image(volume, layout='raw', system='PLAYSTATION'):
    """A tiny disc image whose sector 16 holds the volume descriptor in the named sector layout."""
    sector, skip = {'raw': (2352, 24), 'cooked': (2048, 0), 'mode1': (2352, 16), 'x2336': (2336, 8)}[layout]
    data = bytearray(sector * 18)
    data[16 * sector + skip:16 * sector + skip + 72] = descriptor(volume, system)
    return bytes(data)


def discs(output):
    def put(folder, name, data):
        path = output / 'discs' / folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    for number, volume in enumerate(VOLUMES, 1):
        put('good', f'Legend of Dragoon (Disc {number}).bin', image(volume))
        put('iso', f'disc{number}.iso', image(volume, 'cooked'))
        put('rawiso', f'disc{number}.iso', image(volume))
        put('cooked', f'disc{number}.bin', image(volume, 'cooked'))
        put('euro', f'disc{number}.bin', image(f'SCES0304{number}'))
        put('dup', f'disc{number}.bin', image(volume))
        put('sub/Disc', f'disc{number}.bin', image(volume))
        if number < 4:
            put('missing', f'disc{number}.bin', image(volume))
            put('other', f'disc{number}.bin', image(volume))
    put('good', 'Legend of Dragoon (Disc 1) (Track 02).bin', bytes(4096))
    put('dup', 'copy of disc1.bin', image(VOLUMES[0]))
    put('other', 'disc4.bin', image('SLUS00123'))
    put('junk', 'noise.bin', bytes(range(256)) * 200)
    put('notps', 'disc1.bin', image(VOLUMES[0], system='NOT A PLAYSTATION'))
    put('mode1', 'disc1.bin', image(VOLUMES[0], 'mode1'))
    put('empty', 'readme.txt', b'nothing here')


def releases(output):
    initial = {
        'runtime/Launch-HDRelease.ps1': LAUNCHER,
        'runtime/runtime-lock.json': b'{"fixture":true}\n',
        'runtime/payload.bin': b'managed payload',
        'state/.hd-state-v1': b'sc-hd-m3-2b',
        'state/gfx/intro.mp4': b'locally supplied intro',
        'state/log4j2.xml': b'packaged logging',
    }
    rows = [dict(path=path, bytes=len(data), sha256=sha(data),
                 kind='local' if path == 'state/gfx/intro.mp4' else 'object') for path, data in initial.items()]
    index = dict(schema='sc-hd-content-addressed-v1',
                 runtime_lock_sha256=sha(initial['runtime/runtime-lock.json']), files=rows)
    for name, version in (('r16', '0.1.6-beta'), ('r17', '0.1.7-beta'), ('r18', '0.1.8-beta')):
        asset = write_release(output / name, dict(index, files=[dict(row) for row in rows]),
                              {sha(data): data for data in initial.values()}, None, version, 'Setup resume fixture')
        with zipfile.ZipFile(asset) as bundle:
            bundle.extractall(output / ('media' + name[1:]))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    arguments = parser.parse_args()
    base.fixtures(arguments.output)
    releases(arguments.output)
    discs(arguments.output)
