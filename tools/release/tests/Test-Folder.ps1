# Load with a dot. Assert-TestFolder stops a test before it writes into a folder that must not change. The Python tests use it too (test_folder.py).
# It refuses a folder inside a Java, Severed Chains or Player installation, one that is the same as or inside a folder the test only reads, and one inside
# a folder named in the environment variable LOD_PROTECTED_DIRS (more than one: put a semicolon between them). Makes no files or folders there.

# The real place of a folder that may not exist yet: links, "..", short names and drive letters of other folders are followed.
function Get-RealFolder([string]$Path) {
  if (!('LodTest.Folders' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.ComponentModel; using System.IO; using System.Runtime.InteropServices; using System.Text; using Microsoft.Win32.SafeHandles;
namespace LodTest {
  public static class Folders {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr security, uint how, uint flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFinalPathNameByHandleW(SafeFileHandle file, StringBuilder path, uint size, uint flags);

    static string Plain(string path) {
      if (path.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase)) return @"\\" + path.Substring(8);
      return path.StartsWith(@"\\?\") ? path.Substring(4) : path;
    }

    static bool Exists(string path) {
      try { File.GetAttributes(path); return true; }
      catch (FileNotFoundException) { return false; }
      catch (DirectoryNotFoundException) { return false; }
    }

    public static string Real(string path) {
      string full = Path.GetFullPath(Plain(path)), rest = "";
      while (true) {
        using (SafeFileHandle file = CreateFileW(full, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
          int error = Marshal.GetLastWin32Error();
          if (!file.IsInvalid) {
            StringBuilder real = new StringBuilder(32768);
            if (GetFinalPathNameByHandleW(file, real, 32768, 0) == 0) throw new Win32Exception();
            return Path.Combine(Plain(real.ToString()), rest);
          }
          if (error != 2 && error != 3) throw new Win32Exception(error);
        }
        if (Exists(full)) throw new IOException("a link in it leads nowhere");
        string parent = Path.GetDirectoryName(full);
        if (parent == null) throw new IOException("the drive was not found");
        rest = Path.Combine(Path.GetFileName(full), rest);
        full = parent;
      }
    }
  }
}
'@
  }
  return [LodTest.Folders]::Real($Path)
}

function Test-SameOrInside([string]$Folder, [string]$Other) {
  return ($Folder.TrimEnd('\') + '\').StartsWith($Other.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

function Assert-TestFolder([string]$Folder, [string[]]$Inputs = @()) {
  $advice = 'Nothing was written. The options may be in the wrong order. Choose a new folder of its own for the test.'
  if (!$Folder) { throw "No folder was given for the test's files. $advice" }
  $places = @($Folder)
  # Programs and PowerShell can have different current folders. Neither may lead to a wrong place.
  if (![IO.Path]::IsPathRooted($Folder)) { $places += Join-Path $PWD.ProviderPath $Folder }
  $blocked = @()
  foreach ($group in @(@($Inputs), 'a folder the test only reads'), @(@("$env:LOD_PROTECTED_DIRS" -split ';'), 'a folder protected by LOD_PROTECTED_DIRS')) {
    foreach ($item in $group[0]) {
      if (!"$item".Trim()) { continue }
      $item = $item.Trim().Trim('"')
      # Nothing can be written into a folder that can't be found, so its name is enough then.
      $real = try { Get-RealFolder $item } catch { $item }
      $blocked += [pscustomobject]@{ Path = $real; What = $group[1] }
    }
  }
  foreach ($place in $places) {
    try { $real = Get-RealFolder $place }
    catch { throw "The test won't use this folder, because it could not be checked: $Folder ($($_.Exception.GetBaseException().Message)). $advice" }
    $why = $null
    foreach ($item in $blocked) { if (Test-SameOrInside $real $item.Path) { $why = "it is in $($item.What): $($item.Path)"; break } }
    for ($dir = $real; $dir -and !$why; $dir = [IO.Path]::GetDirectoryName($dir)) {
      if ([IO.File]::Exists("$dir\bin\java.exe") -or ([IO.File]::Exists("$dir\release") -and [IO.Directory]::Exists("$dir\bin"))) {
        $why = "it is in a Java installation: $dir"
      } elseif ([IO.Directory]::Exists("$dir\.hd-control")) {
        # Only the test's own folder and those above it are looked at, so a test can still make its own installations inside.
        $why = "it is in an installed Player: $dir"
      } elseif ([IO.Directory]::Exists($dir) -and @(try { [IO.Directory]::GetFiles($dir, 'lod-game*.jar') } catch { }).Count) {
        # The game's own file alone can also be a build output. One of these beside it makes it an installed game.
        foreach ($name in 'launch.bat','launch.conf','config.conf','files','isos','saves') {
          if ([IO.File]::Exists("$dir\$name") -or [IO.Directory]::Exists("$dir\$name")) { $why = "it is in a Severed Chains installation: $dir"; break }
        }
      }
    }
    if ($why) { throw "The test won't use this folder: $Folder - $why. $advice" }
  }
}
