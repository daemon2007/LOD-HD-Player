"""Play HD's new-version message, a stopped download and the start of the new version, in a real console window that stays hidden.

    python test_update_console.py <new folder>            the English build
    python test_update_console.py <new folder> <JDK 25>   the Chinese-disc build

These use the text window only (LOD_HD_TEXT_UPDATER=1), as when the updater's own window can't open. test_update_window.py is for that one.

The questions only appear in a real window, so the other updater tests can't reach them. This types keys into the window's
own input and reads its text. It uses the fixtures of render_updater.py and the server on this PC, and never the desktop.
"""
import ctypes
import json
import os
import random
import subprocess
import sys
import time
from ctypes import wintypes
from pathlib import Path

HERE = Path(__file__).resolve().parent
kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.CreateFileW.restype = wintypes.HANDLE


class Key(ctypes.Structure):
    _fields_ = [('type', wintypes.WORD), ('pad', wintypes.WORD), ('down', wintypes.BOOL), ('repeat', wintypes.WORD), ('code', wintypes.WORD),
                ('scan', wintypes.WORD), ('letter', wintypes.WCHAR), ('state', wintypes.DWORD)]


class Info(ctypes.Structure):
    _fields_ = [('size', wintypes._COORD), ('cursor', wintypes._COORD), ('attributes', wintypes.WORD), ('window', wintypes.SMALL_RECT),
                ('maximum', wintypes._COORD)]


# Runs in a process of its own, because a process can only be attached to one console.
def attached(pid, keys):
    kernel.FreeConsole()
    if not kernel.AttachConsole(pid):
        return
    share = 3
    if keys:
        handle = wintypes.HANDLE(kernel.CreateFileW('CONIN$', 0xC0000000, share, None, 3, 0, None))
        for letter in keys:
            code = {'\r': 13, '\x1b': 27}.get(letter, ord(letter.upper()))
            for down in (1, 0):
                kernel.WriteConsoleInputW(handle, ctypes.byref(Key(1, 0, down, 1, code, 0, letter, 0)), 1, ctypes.byref(wintypes.DWORD()))
        return
    handle = wintypes.HANDLE(kernel.CreateFileW('CONOUT$', 0xC0000000, share, None, 3, 0, None))
    info = Info()
    kernel.GetConsoleScreenBufferInfo(handle, ctypes.byref(info))
    lines = []
    for row in range(info.cursor.Y + 1):
        text = ctypes.create_unicode_buffer(info.size.X + 1)
        kernel.ReadConsoleOutputCharacterW(handle, text, info.size.X, wintypes._COORD(0, row), ctypes.byref(wintypes.DWORD()))
        lines.append(text.value.rstrip())
    sys.stdout.reconfigure(encoding='utf-8')
    print('\n'.join(lines))


class Window:
    def __init__(self, command, env):
        start = subprocess.STARTUPINFO(dwFlags=subprocess.STARTF_USESHOWWINDOW, wShowWindow=0)
        self.child = subprocess.Popen(f'cmd /d /c "mode con cols=150 lines=200 & "{command}""', env=env, startupinfo=start,
                                      creationflags=subprocess.CREATE_NEW_CONSOLE)
        self.text = ''

    def call(self, keys=''):
        return subprocess.run([sys.executable, __file__, '--attached', str(self.child.pid), keys], capture_output=True).stdout.decode('utf-8')

    def wait(self, part, seconds=30):
        end = time.time() + seconds
        while time.time() < end:
            text = self.call()
            self.text = text if text.strip() else self.text
            if part in self.text:
                return
            time.sleep(0.2)
        raise SystemExit(f'Not shown in {seconds} s: {part!r}\n{self.text}')

    def close(self):
        # Only the processes this test started
        subprocess.run(['taskkill', '/t', '/f', '/pid', str(self.child.pid)], capture_output=True)


def chinese_player(scratch, server, jdk):
    """Installs the Chinese-disc build with the fixture game of Test-ChineseSetup.ps1. The server offers a newer version."""
    import chinese_setup_fixtures as fixtures
    import render_updater
    os.chdir(scratch)  # With another USERPROFILE, PowerShell may put its module cache in the current folder.
    port = server.stdout.readline().strip()
    render_updater.use_local_server(port)
    # Random, so that the ZIP is large enough to stop its download
    fixtures.EXTRA['runtime/large.bin'] = random.Random(1).randbytes(3 << 20)
    fixtures.new_release(scratch, jdk)
    fixtures.folders(scratch)
    for name in ('new', 'next'):
        manifest = json.loads((scratch / f'zip-{name}/latest.json').read_bytes())
        manifest['download_url'] = manifest['download_url'].replace('https://github.com/', f'http://127.0.0.1:{port}/')
        (scratch / f'zip-{name}/latest.json').write_text(json.dumps(manifest, ensure_ascii=False), encoding='utf-8')
        (scratch / f'zip-{name}').rename(scratch / 'served' / manifest['tag'])
    old, new = 'v0.2.0-beta', manifest['tag']
    for name in ('places', 'desktop', 'temp', 'AppData'):
        (scratch / name).mkdir()
    env = {key: value for key, value in os.environ.items() if key != 'LOD_HD_UNATTENDED'}
    env.update(LOCALAPPDATA=str(scratch / 'AppData'), LOD_HD_TEST_PLACES=str(scratch / 'places'), LOD_HD_TEST_DESKTOP=str(scratch / 'desktop'),
               LOD_HD_LANGUAGE='zh-CN', LOD_HD_TEXT_UPDATER='1', USERPROFILE=str(scratch), TEMP=str(scratch / 'temp'), TMP=str(scratch / 'temp'))
    folders = ('-LocalSupport', scratch / 'support/good', '-JavaHome', jdk, '-DiscFolder', scratch / 'discs/one folder')
    command = ' '.join(f'"{part}"' for part in (scratch / 'media-new' / 'Setup.cmd', *folders))
    setup = subprocess.run(f'cmd /d /s /c "{command}"', env=env, input=b'\r\nN\r\n', capture_output=True)
    assert not setup.returncode, setup.stdout.decode('utf-8', 'replace')
    root = scratch / 'AppData/LOD HD Player Chinese'
    (scratch / 'served/latest.txt').write_text(new)

    def installed():
        return json.loads((root / '.hd-control/active.json').read_text(encoding='utf-8-sig'))['release']

    def play(serve):
        (scratch / 'served/mode.txt').write_text(serve)
        (root / '.hd-control/update-check.json').unlink(missing_ok=True)
        return Window(root / 'Play HD.cmd', env)
    return root, env, old, new, installed, play


def chinese(scratch, server, jdk):
    """The same for the Chinese-disc build. Every message is there in English too."""
    root, env, old, new, installed, play = chinese_player(scratch, server, jdk)
    started = 'The game will open shortly'

    def steps(window, *pairs):
        for text, keys in pairs:
            window.wait(text)
            window.call(keys)

    window = play('slow 1')
    try:
        steps(window, ('just press Enter to play', 'Y\r'), ('MB  ', '\x1b'), ('type D', '\r'), (started, ''))
        assert 'The download was stopped.' in window.text and "- News three" in window.text and installed().endswith(old), window.text
        window.close()
        print('PASS Chinese: the message, a stopped download, and the game starts', flush=True)
        window = play('dead 2')
        steps(window, ('just press Enter to play', 'Y\r'))
        window.wait(started, 60)
        assert 'The connection kept dropping' in window.text and 'LOD-HD-Player-Chinese/releases/latest' in window.text, window.text
        window.close()
        print('PASS Chinese: a failed download is explained, and the game starts', flush=True)
        window = play('ok 3')
        steps(window, ('just press Enter to play', 'Y\r'), ('Press Enter to start the game', '\r'))
        window.wait(started)
        window.close()
        assert installed().endswith(new), window.text
        for part in ('Continuing the earlier download', f'is now version {new[1:]}.'):
            assert part in window.text, window.text
        print('PASS Chinese: the update continues, installs, and starts the new version', flush=True)
        window = Window(root / 'Update.cmd', env)
        steps(window, ('Already up to date', ''), ('press Enter to close it', '\r'))
        window.child.wait(20)
        print('PASS Chinese: Update waits for Enter, then its window closes', flush=True)
        print(f'UPDATE_CONSOLE=4 passed, 0 failed, 0 skipped')
    finally:
        window.close()


def main(scratch, jdk=None):
    scratch.mkdir(parents=True)
    served = scratch / 'served'
    served.mkdir()
    server = subprocess.Popen([sys.executable, '-B', HERE / 'update_server.py', served], stdout=subprocess.PIPE, text=True)
    window = None
    passed = 0

    def done(name):
        nonlocal passed
        passed += 1
        print(f'PASS {name}', flush=True)
    try:
        if jdk:
            return chinese(scratch, server, jdk)
        subprocess.run([sys.executable, '-B', HERE / 'render_updater.py', scratch, server.stdout.readline().strip()], check=True)
        java, retail, support = scratch / 'Java 25', scratch / 'retail/files', scratch / 'support'
        for path, text in ((java / 'release', 'JAVA_VERSION="25"\nOS_ARCH="amd64"\n'), (java / 'bin/java.exe', 'x'), (retail / 'version', '5'),
                           (support / 'gfx/intro.mp4', 'locally supplied intro')):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, newline='\n')
        env = {key: value for key, value in os.environ.items() if key != 'LOD_HD_UNATTENDED'}
        env['LOCALAPPDATA'] = str(scratch / 'AppData')
        env['LOD_HD_TEXT_UPDATER'] = '1'
        command = ' '.join(f'"{part}"' for part in (scratch / 'site-14' / 'Setup.cmd', '-JavaHome', java, '-RetailFiles', retail, '-LocalSupport', support))
        setup = subprocess.run(f'cmd /d /s /c "{command}"', env=env, input=b'N\r\n', capture_output=True)
        assert not setup.returncode, setup
        root = scratch / 'AppData/LOD HD Player'
        control = root / '.hd-control'
        started = 'Fixture launcher is verification-only.'  # what the stand-in for the game says

        def installed():
            return json.loads((control / 'active.json').read_text(encoding='utf-8-sig'))['release']

        def play(serve):
            nonlocal window
            (served / 'mode.txt').write_text(serve)
            (control / 'update-check.json').unlink(missing_ok=True)
            window = Window(root / 'Play HD.cmd', env)

        (served / 'latest.txt').write_text('v0.1.15-beta')
        play('ok 1')
        window.wait('just press Enter to play')
        for part in ('Your version:  0.1.14-beta', 'New version:   0.1.15-beta', '- News of 15', 'turn this message off'):
            assert part in window.text, window.text
        window.call('\r')
        window.wait(started)
        window.close()
        record = json.loads((control / 'update-check.json').read_text(encoding='utf-8-sig'))
        assert record['declinedVersion'] == '0.1.15-beta' and installed().endswith('14-beta')
        done('Play HD shows the new version, and Enter plays')

        window = Window(root / 'Play HD.cmd', env)
        window.wait(started)
        assert 'new version' not in window.text, window.text
        window.close()
        done('the next start asks nothing')

        play('slow 2')
        window.wait('just press Enter to play')
        window.call('Y\r')
        window.wait('MB/s')
        window.call('\x1b')
        window.wait('type D')
        window.call('\r')
        window.wait(started)
        assert 'The download was stopped.' in window.text and 'unchanged and starts now' in window.text, window.text
        window.close()
        assert list((control / 'downloads').glob('*.partial')) and installed().endswith('14-beta')
        done('Y downloads with progress, Esc stops it, the part is kept, and the game starts')

        play('ok 3')
        window.wait('just press Enter to play')
        window.call('Y\r')
        window.wait('Press Enter to start the game')
        for part in ('Continuing the earlier download', 'LOD HD Player is now version 0.1.15-beta.'):
            assert part in window.text, window.text
        assert started not in window.text and installed().endswith('15-beta')
        window.call('\r')
        window.wait(started)
        window.close()
        assert not (control / 'downloads').exists()
        done('the next Y continues the download, updates, and Enter starts the new version')

        (served / 'latest.txt').write_text('v0.1.16-beta')
        (served / 'mode.txt').write_text('slow 4')
        window = Window(root / 'Update.cmd', env)
        window.wait('Update now? Press Enter to update.')
        window.call('\r')
        window.wait('MB/s')
        window.call('\x1b')
        window.wait('type D')
        window.call('D\r')
        window.wait('The unfinished download was deleted.')
        window.wait('The download was stopped.')
        window.close()
        assert not list(control.glob('downloads/*.partial')) and installed().endswith('15-beta')
        done('Update.cmd: Enter updates, and a stopped download can be deleted')

        for keys in ('\x1b', 'N\r', 'n\r', 'Yx\x08\x08n\r'):
            window = Window(root / 'Update.cmd', env)
            window.wait('Update now? Press Enter to update.')
            window.call(keys)
            window.wait('Update cancelled.')
            window.close()
        assert installed().endswith('15-beta')
        done('Update.cmd: Esc, and N with Enter, cancel')
    finally:
        if window:
            window.close()
        server.kill()
    print(f'UPDATE_CONSOLE={passed} passed, 0 failed, 0 skipped')


if __name__ == '__main__':
    if sys.argv[1] == '--attached':
        attached(int(sys.argv[2]), sys.argv[3])
    else:
        main(Path(sys.argv[1]).resolve(), *map(Path, sys.argv[2:]))
