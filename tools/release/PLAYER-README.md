# Install and play LOD HD Player

1. Extract the LOD HD Player ZIP to its own folder on Windows x64.
2. Extract the official [Severed Chains 3.0.0 Windows x64 ZIP](https://github.com/Legend-of-Dragoon-Modding/Severed-Chains/releases/tag/release-3.0.0) to a separate folder. Have your four original NTSC-U BIN images or an existing version-5 `files` folder ready.
3. Double-click `Setup.cmd`. Select your Severed Chains folder and choose the media you have. If the stock launcher has already downloaded a compatible Java 25 installation, setup can reuse it. Otherwise, select a [Windows x64 Java 25 installation](https://docs.aws.amazon.com/corretto/latest/corretto-25-ug/downloads-list.html).
4. For optional field backgrounds, open `HD Backgrounds.cmd` in your installed Player folder before playing. Follow the instructions below.
5. Double-click `Play HD.cmd` or `Play Native.cmd`. The launcher checks your retail data before the game opens.

Player v0.1.4 and later install to `%LOCALAPPDATA%\LOD HD Player` by default. On a fresh install, Setup offers to copy saves from an earlier v0.1.3 or v0.1.2 Player folder if it finds any. The old folder stays available.

If an earlier Setup stopped before finishing, it leaves an unfinished folder behind. When you run a newer Setup on that folder, Setup moves the whole folder aside, unchanged and with nothing deleted, to a new name next to it (for example `LOD HD Player (unfinished setup 2026-12-22)`), tells you where it went, and starts a fresh install. If that folder holds saves, Setup offers to copy them. Setup does this only when it can tell the folder is an unfinished install from an older Player with no other Player operation or game running; otherwise it stops and changes nothing. If Setup cannot move the folder, close any program using it and run Setup again. Running Setup from an older download over an unfinished install from a newer Player stops with a message and changes nothing.

If a folder named `LOD HD Player Retail Data` is already there from an earlier attempt, Setup does not reuse or delete it: it extracts the game files to the next free name (`LOD HD Player Retail Data 2`) and says so. When you choose the extraction folder yourself, it must not exist yet.

## Shortcuts and opening the folder

At the end of Setup, Player asks once whether to add shortcuts for Play HD, Play Native and HD Backgrounds: on the Desktop, in the Start menu (a folder named `LOD HD Player`), both, or not at all. Just pressing Enter means no. It then asks whether to open the Player folder. If you installed an earlier version and were never asked, `Update.cmd` asks once at its end.

To add shortcuts later, open a Command Prompt in the Player folder and type `"Repair or Verify.cmd" -Shortcuts Desktop`, with the quotes (or `StartMenu` or `Both` in place of `Desktop`). The same option works with `Setup.cmd` and `Update.cmd`, and it is the only way an unattended run creates shortcuts.

Player only changes or removes shortcuts that start its own files in this folder, whatever you named them. It never writes over another file with the same name. Repair and updates keep your shortcuts working and do not bring back one you deleted. Uninstall removes them.

## Update the installed Player

Close the game, then run `Update.cmd` from the installed Player folder. It shows the available release, its download size and what is new, then asks whether to download the full ZIP: press Enter to update, or Esc to cancel. If the connection drops, it tries again and continues where it stopped, also the next time you run it; press Esc to stop. If the exact ZIP is already in your Downloads folder or beside the Player folder, it uses that one and leaves it there. The updater checks the ZIP and its distribution index before applying the release. You can also extract a newer release to a separate folder and run its `Setup.cmd` against your managed install.

**New-version message.** When you start `Play HD.cmd`, Player looks at GitHub (the pinned `daemon2007/LOD-HD-Player` releases, nothing else is sent beyond an ordinary web request with the name `LOD-HD-Player`) to see whether a newer release exists. It looks at most once a day and gives the check about three seconds. If one exists, a small update window opens beside the game's own window. It shows the new version, yours, the download size and what is new, and says your saves are backed up first. Press **Update (Y)** to run the same update as `Update.cmd`, with all of its checks, and the window shows the download and the install; when it says the update is done, its **Play** button starts the game. Press **Play (Enter)** or Esc to play instead; the same version is not offered again for seven days. If the window cannot open on your PC, the same message appears as plain text in the console: type `Y` and press Enter to update, or just press Enter to play; after a text-mode update, press Enter to start the game, or type `N` and press Enter to close. If you are offline, GitHub does not answer in time or anything else goes wrong, the game simply starts with no message. Nothing is downloaded or changed unless you say yes. The message never appears for Play Native, for repairs or when no one is at the window. To turn it off, open `HD Backgrounds.cmd`, untick **Tell me about new versions** on the bottom row and save. The only record kept is a small file, `.hd-control\update-check.json`, with the time of the last check and the version you declined.

Upgrades leave your saves, settings, mods, corrections and imported packages in `state` as they are. Before every upgrade your saves are copied to a backup inside `.hd-control`: the one from your first upgrade stays in `saves-before-first-upgrade`, and the newest three later ones are in `save-backups`. If the backup fails, nothing is upgraded. Uninstall keeps these backups and shows where they are. If you edited a file that came with the previous release (a runtime file, or a packaged `state` file such as `gamecontrollerdb.txt`), the upgrade installs the new release's copy, preserves yours in `.hd-control\preserved` and prints its exact path. If an update is interrupted, run a Player command again to recover the installation.

<details>
<summary>Advanced / CLI</summary>

- The batch files use Windows PowerShell 5.1. Ordinary setup uses a folder you can write to without elevation.
- Your original NTSC-U game media, or an existing qualified extracted version-5 `files` folder. Fresh setup takes four raw 2352-byte-sector BIN images, one per disc. If a disc folder is refused, Setup says why: it holds `.iso` files, a `.bin` is not in the raw format, a file is another region's disc or another game, or a disc is missing (named as Disc 1 to Disc 4). It reads the images in place and creates a separate local extraction. Keep the original installation and discs outside the new install folder.
- The official [Severed Chains 3.0.0 Windows x64 ZIP](https://github.com/Legend-of-Dragoon-Modding/Severed-Chains/releases/tag/release-3.0.0) supplies the required `gfx/intro.mp4` and `patches/replacements/chester.tim`. Unpack that ZIP in its own folder and give setup that folder as `-LocalSupport`, or select it when prompted. Setup verifies and copies both files by their expected relative paths. Keep the HD installation and any new native extraction outside the support folder.

## Setup options

Extract the release into a download folder separate from the install folder. Pass `-InstallRoot` to use a custom folder. Commands inside the installed folder select that folder automatically. Retain the download or the archive for repairs. Each play verifies the full native profile before enabling the game. `Play Native.cmd` uses zero HD properties.

To stream the objects from the ZIP, extract only the command files and `Release-Manager.ps1` to the download folder, then pass the full archive path to `Setup.cmd -Archive <path>` or to the PowerShell manager. Keep source and output roots disjoint.

To supply the disc folder on the command line, open Windows PowerShell in the download folder and use the example below. Set `-NativeDestination` to a new folder separate from your HD install, local support installation and disc images.

```powershell
.\Setup.cmd -JavaHome 'D:\Java\jdk25' `
  -LocalSupport 'D:\Local Severed Chains' -NativeDestination 'D:\Dart Retail Data' `
  -DiscFolder 'D:\Discs'
```

Fresh extraction requires at least 5 GiB free at the destination volume after allowing for the package and hydrated files. Budget about 7.3 GiB if the HD ZIP, installation and fresh extraction share a volume and you stream the objects from the ZIP. Existing-data intake needs the ZIP and approximately 2 GiB for hydration. Keep extra space for external prerequisites, player data and logs. Use shorter absolute paths if Windows rejects the selected locations.

## Use a battle animation correction

1. Download a compatible `.animcorr.json` or export one from LOD Character Studio.
2. Create `state/corrections` inside your install folder and place the file there. You can also use a single character subfolder, such as `state/corrections/albert`. The folder supports up to 512 correction files of up to 1 MiB each.
3. Run `Play HD.cmd`. The launcher reports how many files it discovered. The game logs whether a correction passed validation when its HD battle body loads and whether the matching animation applied it.

Restart Play HD after adding, replacing or moving corrections. The game matches corrections by character, calibrated HD body and decoded native animation. Additions that share the same native animation share its correction. When two compatible files target the same animation, the game uses the production animation for that scope. Move the extra file outside `state/corrections` and restart. Other compatible corrections can still apply.

To disable all user corrections, close the game and rename `state/corrections` to `state/corrections.disabled` (or create an empty file named `state/corrections.disabled` beside `state/corrections`), then restart Play HD. Rename the folder back (or remove the empty marker file) and restart to re-enable them. Play Native ignores user corrections.

## Verify, repair and remove

`Repair or Verify.cmd` verifies the active installation and the native-data profile without starting gameplay. For repair, run the manager with `-Action Repair` and the original archive or the extracted download. Repair restores missing managed files. If it reports a changed file, move that file aside yourself before retrying. The installer preserves modified or unknown files. If setup is interrupted, rerun Setup against the same install folder and media. Failed fresh extractions stay in the displayed scratch directory for diagnosis. Choose a new native destination for a subsequent fresh setup.

`Uninstall.cmd` removes only unchanged files recorded as owned by the installer. Saves, configuration, mods, user corrections, modified files, logs, external extracted data, Java and original media remain available. The local control folder may remain for recovery. For a new release installed alongside an older one, copy compatible corrections into the new installation's `state/corrections` directory.

Copy saves explicitly using `-Action ImportSave` or `-Action ExportSave`. For import, give `-SaveSource` a full path to an external `.dsav` and `-SaveDestination` a relative campaign path such as `My Campaign/start.dsav`. For export, pass that relative path as `-SaveSource` and a new full `.dsav` path as `-SaveDestination`. Existing destinations are preserved.

```powershell
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
  -File '.\Release-Manager.ps1' -Action ImportSave `
  -SaveSource 'D:\Old Player\state\saves\My Campaign\start.dsav' `
  -SaveDestination 'My Campaign/start.dsav'
```

Use `Get-FileHash -Algorithm SHA256 -LiteralPath 'D:\Downloads\LOD-HD-Player-v0.3.4-beta-win64.zip'` and compare the result with the checksum in `LOD-HD-Player-v0.3.4-beta-SHA256SUMS.txt`.

</details>

Diagnostics stay local. Report the release ID, scenario and steps to the HD project maintainer after reviewing your logs for private information. Read `runtime/notices` in the installed files for upstream license and attribution texts and the embedded third-party notices collected from the runtime dependencies.
## Optional 4K backgrounds and interface mods

Open `HD Backgrounds.cmd` beside `Play HD.cmd` in your installed Player folder. The earlier `runtime\HD Backgrounds.cmd` shortcut still works. Choose **Download & Install 4K Pack** for the Cloudflare download. Choose a new folder outside Player and save the verified selections. To resume, choose the same folder. Your original ZIP stays in place. Player updates still use GitHub.

For manual installation, download the [4k mod from qmqz](https://drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl?usp=drive_link) (the same file is also at [an alternate Google Drive link](https://drive.google.com/file/d/116NG_674djfnOzG64J9LFJxvcxrS74uX/view) and [a OneDrive link](https://1drv.ms/u/c/b3012d88a0f49a69/IQCChYJ-1MfYTKGD2Kwjxk19AUSH_IOK_4qnl7ZhiYafLEo?e=VddH4W), both approved by qmqz), extract it outside Player, then select its folder containing `mods`. Leave the pack in that folder. Copying these JARs to Player's ordinary mods folder can cause conflicts.

Paste the extracted folder path or use Browse. Press Enter to check a pasted path. The window has eight main switches, preselected after a successful automatic installation and otherwise off by default, and each one turns several of the pack's mods on or off together: **4K backgrounds** (ten places), **HD interface and menus** (title screen, player and location markers, save point glow, battle HUD, HD menus, battle text, HD text and dialogue boxes, and chapter titles with Game Over and credits), **Battle arenas** (HD ground and sky), **4K world map**, **Field effects and props**, **Battle spell and light effects**, **Boss effects and some summons** and **Battle screen effects and movies**. Hover over a switch, or Tab to it, to read what it does and what it costs in the panel at the bottom. A choice you saved earlier that covers only part of a switch keeps working and shows as partly on (for example 3 of 10); nothing changes until you click it, the first click turns every available part on and the next turns them all off, and pressing Save without clicking keeps your choices exactly as they were. A part whose file is missing is counted out and does not stop the rest. HD menus redraws the menu screens (menus always show the pack's portraits of the original cast); HD text and dialogue boxes redraws all text drawn with the game's normal font, not only conversations, and needs the Windows font Franklin Gothic Medium. The 4K world map includes EndinessScenery, a large file of about 390 MB; in one test on one PC, with WorldFX, WarpFX and EndinessScenery switched on together, the game's graphics memory peaked about 1 GB higher on the world map. Each mod keeps its own pinned fingerprint and its own approval, and if you changed a file of a switch the window asks once and lists each file. If a file is missing, changed or not approved when you start Play HD, that mod is left out (it is never loaded), the message names it, and the rest still run; FieldFlow, AtmosphereFX and WeatherFX are switched off together, and MagicFX, TrailFX and BitmapFX are switched on or off together. Press Rescan to see why. Play Native ignores all of them. The battle, screen and movie switches are only lightly tested: SummonFX has its own pictures for only some spells and summons (only Dart's Red-Eyed Dragon is fully repainted), and no visible change was seen for the bosses in testing. Battle arenas uses more graphics memory, and the first battle with it can freeze for about 1.5 seconds more; it needs the pack's ArenaHD folder beside its other folders, and Rescan and Save check all 162 of its pictures (a launch re-checks names and sizes only, so press Rescan and then Save after changing the folder). **Turn on all verified** switches on every part whose file matches the checked versions (not 60 FPS, 120 FPS or HD Effects, and never a missing or experimental file); **Turn everything off** clears all the pack switches as well as 60 FPS, 120 FPS and HD Effects. Saving with nothing on turns the pack off. Play HD uses the selection offline. The window, called HD Backgrounds and Extras, also has **HD Effects** (on by default, for sharper spell and battle effects in Play HD), plus **60 FPS (Experimental)** and **120 FPS (Experimental)** (both off by default, for smoother HD battles in Play HD only; 120 FPS needs a 120 Hz screen and a fast PC). All three need no 4K pack, Play Native never uses them, updating keeps your choices, and 60/120 FPS have been tested on one NVIDIA card so far, so turn them off if you see problems. If the new window cannot start, the earlier window opens instead (you can also force it by setting `LOD_HD_CLASSIC_WINDOW=1`). A thank-you card for qmqz appears after you save with a pack mod on, and the Thank you, qmqz link opens it. The external pack has known seams in some areas. A changed JAR can run arbitrary Java code with your account's permissions. Only approve experimental versions from a source you trust.
