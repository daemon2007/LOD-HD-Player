"""Stops a test before it writes into a folder that must not change. The rules are in Test-Folder.ps1, so there is only one copy of them."""
import os
import subprocess
import sys
from pathlib import Path

CHECK = '''$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
try { . $env:LOD_TEST_CHECK; Assert-TestFolder $env:LOD_TEST_FOLDER @("$env:LOD_TEST_INPUTS" -split '\\|') }
catch { [Console]::Out.Write($_.Exception.Message); exit 1 }'''


def check(folder, *inputs):
    """Ends this program with a message if the test must not write into the folder. The inputs are folders that it only reads."""
    # With the module folders of a newer PowerShell, Windows PowerShell can't load its own.
    env = {key: value for key, value in os.environ.items() if key.upper() != 'PSMODULEPATH'}
    env.update(LOD_TEST_CHECK=str(Path(__file__).with_name('Test-Folder.ps1')), LOD_TEST_FOLDER=str(folder),
               LOD_TEST_INPUTS='|'.join(str(item) for item in inputs))
    result = subprocess.run(['powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', CHECK], env=env,
                            stdin=subprocess.DEVNULL, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
    if result.returncode:
        message = (result.stdout or result.stderr).decode('utf-8', 'replace').strip()
        sys.exit(message or f"The test won't use this folder, because it could not be checked: {folder}")
