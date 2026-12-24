"""The updater's own window, live: every page, button and key, and what happens when it can't open or is lost.

    python test_update_window.py <new folder> [<pictures folder>]
    python test_update_window.py --chinese <JDK 25> <new folder> [<pictures folder>]

Installs the fixtures of render_updater.py, starts the real Play HD.cmd and Update.cmd in a hidden console window, and presses the
buttons of the window with Press-UpdateWindow.ps1. The window is visible for a moment. Only this PC's own server is used.
"""
import base64
import ctypes
import json
import os
import queue
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

import test_update_console as console

HERE = Path(__file__).resolve().parent
TOOL = HERE.parent
POWERSHELL = ['powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass']
NO_CONSOLE = 0x08000000
passed = 0


def done(name):
    global passed
    passed += 1
    print(f'PASS {name}', flush=True)


def block(control, seconds):
    """Blocks the record of the installed version as soon as the update has switched, like an antivirus. The caller waits for the thread."""
    journal, record = control / 'upgrade-v1.json', str(control / 'active.json')
    opened = ctypes.WinDLL('kernel32').CreateFileW
    opened.restype = ctypes.c_void_p

    def run():
        end = time.time() + 60
        while time.time() < end and not journal.exists():
            pass
        while time.time() < end and journal.exists():
            pass
        handle = opened(record, 0x80000000, 0, None, 3, 0, None)
        thread.held = handle not in (None, ctypes.c_void_p(-1).value)
        time.sleep(seconds)
        ctypes.WinDLL('kernel32').CloseHandle(ctypes.c_void_p(handle))
    thread = threading.Thread(target=run)
    thread.start()
    return thread


def restore(keep, root):
    # The programs of the last case may need a moment to end.
    for _ in range(50):
        shutil.rmtree(root, ignore_errors=True)
        if not root.exists():
            break
        time.sleep(0.2)
    shutil.copytree(keep, root)


def press(pid, has, button='', key='', picture=None, kill=False):
    command = [*POWERSHELL, '-File', HERE / 'Press-UpdateWindow.ps1', '-Under', str(pid), '-Has', has]
    command += ['-Press', button] if button else ['-Key', key] if key else ['-Kill'] if kill else []
    command += ['-Picture', str(picture)] if picture else []
    result = subprocess.run(command, capture_output=True, creationflags=NO_CONSOLE)
    assert not result.returncode, (has, result.stdout.decode('utf-8', 'replace'), result.stderr.decode('utf-8', 'replace'))
    return json.loads(result.stdout)


class Bare:
    """The window alone, spoken to as the manager does."""
    def __init__(self, *extra):
        self.child = subprocess.Popen([*POWERSHELL, '-Sta', '-File', TOOL / 'Player-Window.ps1', *extra], stdin=subprocess.PIPE,
                                      stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, creationflags=NO_CONSOLE)
        self.lines = queue.Queue()
        threading.Thread(target=lambda: [self.lines.put(line.strip().decode()) for line in self.child.stdout], daemon=True).start()

    def answer(self, seconds=2):
        try:
            return self.lines.get(timeout=seconds)
        except queue.Empty:
            return None

    def page(self, number, buttons=('update', 'play'), close='play', **more):
        buttons = [dict(id=name, text=name, main=name == 'play', key='Y' if name == 'update' else '') for name in buttons]
        page = dict(id=number, caption='Test', title=f'Page {number}', note='', head='', lines=[], progress=None, foot='', link=None, buttons=buttons, close=close)
        self.child.stdin.write(base64.b64encode(json.dumps(page | more).encode()) + b'\n')
        self.child.stdin.flush()


COLOURS = r'''
. '{0}\Player-Window.ps1' -Library
$ui = New-PlayerWindow '{0}\Style.xaml'
Show-PlayerPage $ui ('{{"id":1,"title":"a","note":"b","head":"c","lines":[{{"text":"d","sub":"e","mark":"f"}}],"foot":"g","buttons":[]}}' | ConvertFrom-Json)
function Find-Text($Item) {{ if ($Item -is [Windows.Controls.TextBlock]) {{ "$($Item.Foreground)" }} else {{ foreach ($child in [Windows.LogicalTreeHelper]::GetChildren($Item)) {{ Find-Text $child }} }} }}
(Find-Text $ui.Window) -join ' '
foreach ($url in 'https://github.com/x/releases/latest','https://example.com/x','file:///C:/x') {{
  $ui.Page = $null
  Show-PlayerPage $ui ([pscustomobject]@{{ id=2; link=[pscustomobject]@{{ text='page'; url=$url }} }})
  $ui.LinkLine.Visibility
}}
'''


def drawing():
    result = subprocess.run(['powershell.exe', '-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-Command', COLOURS.format(TOOL)], capture_output=True, text=True)
    *found, github, other, file = result.stdout.split()
    assert len(found) >= 7 and all(int(colour[3:5], 16) > 0x80 for colour in found), (found, result.stderr)
    assert (github, other, file) == ('Visible', 'Collapsed', 'Collapsed'), result.stdout
    done('every text is light on the dark window, and only links to GitHub are shown')


def keys():
    started = time.time()
    window = Bare()
    try:
        assert window.answer(15) == 'READY'
        print(f'     the window was ready after {time.time() - started:.1f} s', flush=True)
        for number, (key, answer) in enumerate((('Enter', 'play'), ('Y', 'update'), ('Esc', 'play'), ('Close', 'play'), ('Space', 'play'), ('N', 'play')), 1):
            window.page(number)
            shown = press(window.child.pid, f'Page {number}', key=key)
            assert shown['focus'] == ['play'], shown
            # This test runs behind other programs, like an update whose player has switched to one of them.
            assert not shown['over'], 'The window lies over another program'
            assert window.answer() == f'{number} {answer}', key
        window.page(16)
        press(window.child.pid, 'Page 16', key='Tab')
        assert press(window.child.pid, 'Page 16', key='Space')['focus'] == ['update'] and window.answer() == '16 update'
        done('Enter, Y, N, Esc, Tab, Space and the close button each give the right answer')

        window.page(17, buttons=(), close='', progress=dict(percent=-1, left='busy', right='', detail=''))
        for key in ('Esc', 'Close', 'Enter', 'Y', 'N'):
            press(window.child.pid, 'Page 17', key=key)
        assert window.answer() is None and window.child.poll() is None
        done('nothing stops or closes the page of the installation')

        window.page(18)
        press(window.child.pid, 'Page 18', button='update')
        assert window.answer() == '18 update' and window.answer(1) is None
        window.child.stdin.close()
        assert window.child.wait(5) == 0
        done('the window closes when the manager is gone')
    finally:
        window.child.kill()


def chinese(jdk, scratch, pictures=None):
    """Play HD and Update of the Chinese-disc build, whose window has two languages and whose text window waits for Enter."""
    served = scratch / 'served'
    served.mkdir(parents=True)
    server = subprocess.Popen([sys.executable, '-B', HERE / 'update_server.py', served], stdout=subprocess.PIPE, text=True)
    window = None
    try:
        root, env, old, new, installed, play = console.chinese_player(scratch, server, jdk)
        del env['LOD_HD_TEXT_UPDATER']
        keep = scratch / 'keep'
        shutil.copytree(root, keep)
        game = 'The game will open shortly'

        def step(has, button='', **more):
            picture = pictures / f'{len(list(pictures.iterdir())) + 1}.png' if pictures else None
            return press(window.child.pid, has, button, picture=picture, **more)

        window = play('dead 1')
        shown = step('Your saves are backed up first.', 'update')
        assert 'News three' in shown['text'] and '\u66f4\u65b0\u5185\u5bb9 / What' in shown['text'], shown
        step('did not go through', 'play')
        window.wait(game, 60)
        window.close()
        assert installed().endswith(old)
        done('Chinese Play HD: a failed download is explained in two languages, and the game starts')

        window = play('ok 1')
        step('Your saves are backed up first.')
        (served / 'mode.txt').write_text('offline')
        step('Your saves are backed up first.', 'update')
        shown = step('Could not reach GitHub', key='Enter')
        assert '\u8fde\u4e0d\u4e0a GitHub' in shown['text'] and '\u6ca1\u6709\u6539\u52a8' in shown['text'] and 'unchanged' in shown['text'], shown
        window.wait(game, 60)
        window.close()
        assert installed().endswith(old)
        done('Chinese Play HD: the connection is lost before Update: the window says so in two languages, and Enter plays')

        window = play('ok 1')
        step('Your saves are backed up first.')
        blocked = block(root / '.hd-control', 12)
        step('Your saves are backed up first.', 'update')
        shown = step('Please open Play HD again', key='Enter')
        # The window has said it, so the text window closes by itself. The log has its text.
        window.child.wait(20)
        blocked.join()
        assert blocked.held and shown['buttons'] == ['close'] and '\u8bf7\u91cd\u65b0\u6253\u5f00 Play HD' in shown['text'], shown
        log = max((scratch / 'AppData/LOD HD Player Chinese Setup/logs').glob('PlayHD*.log'), key=lambda file: file.stat().st_mtime).read_text(encoding='utf-8-sig')
        assert 'could not be checked' in log, log
        for text in (shown['text'], log):
            assert 'unchanged' not in text and '\u6ca1\u6709\u6539\u52a8' not in text and game not in text, text
        window.close()
        assert installed().endswith(new)
        restore(keep, root)
        done('Chinese Play HD: nothing is claimed about a version that cannot be read, and the game does not start')

        window = play('ok 2')
        step('Your saves are backed up first.', 'update')
        step('Updated to version', 'play')
        window.wait(game, 60)
        window.close()
        assert installed().endswith(new)
        done('Chinese Play HD: Update installs and starts the new version')
    finally:
        if window:
            window.close()
        server.kill()
    print(f'UPDATE_WINDOW={passed} passed, 0 failed, 0 skipped')


def main(scratch, pictures=None):
    drawing()
    keys()
    scratch.mkdir(parents=True)
    served = scratch / 'served'
    served.mkdir()
    server = subprocess.Popen([sys.executable, '-B', HERE / 'update_server.py', served], stdout=subprocess.PIPE, text=True)
    window = None
    try:
        subprocess.run([sys.executable, '-B', HERE / 'render_updater.py', scratch, server.stdout.readline().strip()], check=True)
        java, retail, support = scratch / 'Java 25', scratch / 'retail/files', scratch / 'support'
        for path, text in ((java / 'release', 'JAVA_VERSION="25"\nOS_ARCH="amd64"\n'), (java / 'bin/java.exe', 'x'), (retail / 'version', '5'),
                           (support / 'gfx/intro.mp4', 'locally supplied intro')):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, newline='\n')
        env = {key: value for key, value in os.environ.items() if key not in ('LOD_HD_UNATTENDED', 'LOD_HD_TEXT_UPDATER')}
        env['LOCALAPPDATA'] = str(scratch / 'AppData')
        command = ' '.join(f'"{part}"' for part in (scratch / 'site-14' / 'Setup.cmd', '-JavaHome', java, '-RetailFiles', retail, '-LocalSupport', support))
        setup = subprocess.run(f'cmd /d /s /c "{command}"', env=env, input=b'N\r\n', capture_output=True)
        assert not setup.returncode, setup
        root = scratch / 'AppData/LOD HD Player'
        control = root / '.hd-control'
        keep = scratch / 'keep'
        shutil.copytree(root, keep)
        game = 'Fixture launcher is verification-only.'  # what the stand-in for the game says

        def installed():
            return json.loads((control / 'active.json').read_text(encoding='utf-8-sig'))['release']

        def start(command, serve):
            nonlocal window
            (served / 'mode.txt').write_text(serve)
            (control / 'update-check.json').unlink(missing_ok=True)
            window = console.Window(root / command, env)

        def step(has, button='', **more):
            picture = pictures / f'{len(list(pictures.iterdir())) + 1}.png' if pictures else None
            return press(window.child.pid, has, button, picture=picture, **more)

        (served / 'latest.txt').write_text('v0.1.15-beta')
        start('Play HD.cmd', 'ok 1')
        shown = step('New version 0.1.15-beta', 'play')
        assert shown['buttons'] == ['update', 'play'] and shown['focus'] == ['play'] and 'News of 15' in shown['text'], shown
        window.wait(game)
        window.close()
        assert json.loads((control / 'update-check.json').read_text(encoding='utf-8-sig'))['declinedVersion'] == '0.1.15-beta'
        done('Play HD: Play starts the game')

        start('Play HD.cmd', 'ok 2')
        step('New version', kill=True)
        window.wait('just press Enter to play')
        window.call('\r')
        window.wait(game)
        window.close()
        assert installed().endswith('14-beta')
        done('Play HD: the question goes on as text when the window is lost')

        start('Play HD.cmd', 'slow 3')
        step('New version', 'update')
        step('MB/s', 'cancel')
        assert step('Download stopped', 'keep')['focus'] == ['keep']
        window.wait(game)
        window.close()
        assert list((control / 'downloads').glob('*.partial')) and installed().endswith('14-beta')
        done('Play HD: Cancel stops the download, the part is kept, and the game starts')

        start('Play HD.cmd', 'dead 4')
        step('New version', 'update')
        step('did not go through', 'play')
        window.wait(game)
        window.close()
        assert installed().endswith('14-beta')
        done('Play HD: a failed download is explained, and the game starts')

        start('Play HD.cmd', 'ok 4')
        step('New version')
        (served / 'mode.txt').write_text('offline')
        step('New version', 'update')
        shown = step('Could not reach GitHub, so the new version was not downloaded.', key='Enter')
        assert 'Your current version is unchanged.' in shown['text'] and shown['focus'] == ['play'], shown
        window.wait(game)
        window.close()
        assert installed().endswith('14-beta')
        done('Play HD: the connection is lost before Update: the window says so, and Enter plays')

        style = root / 'runtime/Style.xaml'
        released = style.read_bytes()
        style.write_bytes(released + b' ')
        start('Play HD.cmd', 'ok 5')
        window.wait('just press Enter to play')
        window.call('\r')
        window.wait(game)
        window.close()
        style.write_bytes(released)
        done('Play HD: asks as text when a file of the window is not the released one')

        for number, seconds in enumerate((0.5, 12)):
            start('Play HD.cmd', f'ok 5{number}')
            step('New version')
            blocked = block(control, seconds)
            step('New version', 'update')
            shown = step('Updated to version 0.1.15-beta' if seconds < 1 else 'Please open Play HD again', key='Enter')
            if seconds < 1:
                window.wait(game)
            else:
                assert shown['buttons'] == ['close'] and 'The installed version could not be checked.' in shown['text'], shown
                time.sleep(3)
                window.wait('could not be checked')
                assert game not in window.text, window.text
            blocked.join()
            assert blocked.held and 'unchanged' not in shown['text'] + window.text, (shown, window.text)
            window.close()
            assert installed().endswith('15-beta')
            restore(keep, root)
        done('Play HD: a blocked record of the installed version is read again, and then nothing is claimed and the game does not start')

        start('Play HD.cmd', 'ok 6')
        step('New version', 'update')
        step('Updated to version 0.1.15-beta', 'play')
        window.wait(game)
        window.close()
        assert installed().endswith('15-beta')
        done('Play HD: Update downloads, installs, and starts the new version')

        (served / 'latest.txt').write_text('v0.1.16-beta')
        start('Update.cmd', 'ok 9')
        shown = step('New version 0.1.16-beta', key='N')
        assert 'Update  (Enter)' in shown['text'] and shown['focus'] == ['update'], shown
        window.wait('Update cancelled.')
        window.close()
        assert installed().endswith('15-beta')
        done('Update.cmd: Enter is Update, and N cancels')

        start('Update.cmd', 'slow 7')
        assert step('New version 0.1.16-beta', 'update')['buttons'] == ['cancel', 'update']
        step('MB/s', 'cancel')
        step('Download stopped', 'delete')
        window.wait('The unfinished download was deleted.')
        window.close()
        assert not list(control.glob('downloads/*.partial'))
        done('Update.cmd: a stopped download can be deleted')

        start('Update.cmd', 'slow 8')
        step('New version', 'update')
        step('MB/s', kill=True)
        window.wait('Press Enter to start the game', 90)
        window.call('N\r')
        window.close()
        assert installed().endswith('16-beta')
        done('Update.cmd: the update finishes when the window is lost')

    finally:
        if window:
            window.close()
        server.kill()
    print(f'UPDATE_WINDOW={passed} passed, 0 failed, 0 skipped')


if __name__ == '__main__':
    run, names = (chinese, sys.argv[2:]) if sys.argv[1] == '--chinese' else (main, sys.argv[1:])
    paths = [Path(name).resolve() for name in names]
    if len(paths) > (2 if run is chinese else 1):
        paths[-1].mkdir(parents=True)
    run(*paths)
