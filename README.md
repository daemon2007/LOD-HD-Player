<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.jpg" />
  <source media="(prefers-color-scheme: light)" srcset="assets/hero-light.jpg" />
  <img alt="LOD HD Player — The Legend of Dragoon Community Remaster" src="assets/hero-dark.jpg" width="100%" />
</picture>

<br /><br />

<a href="https://github.com/daemon2007/LOD-HD-Player/releases/latest"><img src="assets/btn-download-player.svg" alt="Download HD Player" height="40" /></a>
&nbsp;
<a href="https://daemon2007.github.io/LOD-HD-Player/"><img src="assets/btn-live-showcase.svg" alt="Interactive Showcase" height="40" /></a>
&nbsp;
<a href="https://www.youtube.com/watch?v=Z8pGTjOpOmM"><img src="assets/btn-watch-demo.svg" alt="Watch Demo" height="40" /></a>
&nbsp;
<a href="https://github.com/daemon2007/LOD-Studio"><img src="assets/btn-lod-studio.svg" alt="LOD Character Studio" height="40" /></a>

<br /><br />

<sub><b>Windows 10/11 x64</b> &nbsp;·&nbsp; Built on <a href="https://github.com/Legend-of-Dragoon-Modding/Severed-Chains">Severed Chains 3.0.0</a> &nbsp;·&nbsp; <b>v0.3.4-beta</b> &nbsp;·&nbsp; <a href="LICENSE">AGPL-3.0</a></sub><br />
<sub>Unofficial, noncommercial community beta. No original PS1 game files are included — supply your own NTSC-U <i>The Legend of Dragoon</i> discs.</sub>

</div>

<br />

## Visual Comparison

Explore the full **[Interactive Before / After Drag Showcase →](https://daemon2007.github.io/LOD-HD-Player/#compare)**

<table>
  <tr>
    <td width="50%">
      <a href="https://daemon2007.github.io/LOD-HD-Player/#compare">
        <img src="assets/compare-queenfury.jpg" alt="Queen Fury Party 4K Native PS1 vs HD Remaster" width="100%" />
      </a>
    </td>
    <td width="50%">
      <a href="https://daemon2007.github.io/LOD-HD-Player/#compare">
        <img src="assets/compare-albert.jpg" alt="Albert and Dart 4K Native PS1 vs HD Remaster" width="100%" />
      </a>
    </td>
  </tr>
</table>

<p align="center">
  <a href="https://www.youtube.com/watch?v=Z8pGTjOpOmM">
    <img src="assets/video-thumb.jpg" alt="Watch the Legend of Dragoon HD Remaster Showcase on YouTube" width="100%" />
  </a>
</p>

---

## What's New in `v0.3.4-beta`

- Open **HD Backgrounds.cmd** to download, verify and install qmqz’s optional 4K pack. Choose a folder outside Player. Select it again to resume a download or reuse your ZIP. Save after verification.
- **US edition** fixes Rose’s HD appearance on the Phantom Ship and keeps Rose, Shana and Kongol in HD in the Fueno bar.
- **[Chinese edition](https://github.com/daemon2007/LOD-HD-Player-Chinese)** now checks the R2 mirror first and falls back to GitHub. US updates stay on GitHub.

**Already installed?** Run `Update.cmd` (from `v0.1.5-beta` or later). [Full release notes](https://github.com/daemon2007/LOD-HD-Player/releases/tag/v0.3.4-beta) · [Showcase website (English)](https://daemon2007.github.io/LOD-HD-Player/en) · [中文](https://daemon2007.github.io/LOD-HD-Player/ch) · [Français](https://daemon2007.github.io/LOD-HD-Player/fr)

### Community-maintained editions

**[Community-maintained French edition](https://github.com/Nicleox/LOD-HD-Player-FR) by [Nicleox](https://github.com/Nicleox) (beta)**

For owners of the four original French discs. See the [installation guide](https://github.com/Nicleox/LOD-HD-Player-FR#installer). Please report French-disc issues on [Nicleox/LOD-HD-Player-FR](https://github.com/Nicleox/LOD-HD-Player-FR/issues).

---

## Highlights

<table>
  <tr>
    <td width="33.3%" valign="top">
      <h3>9-Hero Roster + HD Lighting</h3>
      <p>Recalibrated battle and unarmed outside-battle models for <b>Dart (V3)</b> and all 8 companions, select story bosses including <b>Fruegel (field)</b>, and <b>HD character &amp; rigid-prop lighting on by default</b> in <code>Play HD</code> (plus the locale-neutral XA Opus fix).</p>
    </td>
    <td width="33.3%" valign="top">
      <h3>Optional 4K Backgrounds and Interface</h3>
      <p>Configure <b>qmqz</b>'s external 4K background pack, plus eight interface mods (title screen, markers, save point glow, battle HUD, HD menus, battle text, HD text and dialogue boxes, chapter titles with Game Over and credits), offline via <code>HD Backgrounds.cmd</code> beside <code>Play HD.cmd</code>, with pinned SHA-256 verification. <code>Play Native.cmd</code> ignores all of them and HD models completely.</p>
    </td>
    <td width="33.3%" valign="top">
      <h3>Custom Weapons &amp; In-Place Updates</h3>
      <p>Use custom battle models, weapons, animated bows, and <code>.animcorr.json</code> fixes built in <a href="https://github.com/daemon2007/LOD-Studio">LOD Character Studio v0.4.0-beta</a>. Update in place from <code>v0.1.5-beta</code> or later with <code>Update.cmd</code>.</p>
    </td>
  </tr>
</table>

---

## Quick Start

1. **Download** [`LOD-HD-Player-v0.3.4-beta-win64.zip`](https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.3.4-beta/LOD-HD-Player-v0.3.4-beta-win64.zip) (1,092.9 MiB) from [Releases](https://github.com/daemon2007/LOD-HD-Player/releases/latest) and extract into a writable folder.
2. **Run `Setup.cmd`** — point it to your official [Severed Chains 3.0.0](https://github.com/Legend-of-Dragoon-Modding/Severed-Chains/releases/tag/release-3.0.0) folder and your 4 NTSC-U `.bin` discs (or existing extracted `files` folder).
3. *(Optional)* **Run `HD Backgrounds.cmd`** in your installed Player folder to configure qmqz's 4K field background pack (see below).
4. **Launch `Play HD.cmd`** to play in HD, or **`Play Native.cmd`** anytime for original PS1 models and backgrounds.

## Optional 4K Backgrounds and Interface Mods (Credit: `qmqz`)

Optional 4K field background artwork, eight interface mods and the battle arenas are provided separately by **`qmqz`**. In v0.3.4-beta, open **HD Backgrounds.cmd**, choose **Download & Install 4K Pack**, and select a folder outside Player. Save after verification. Reuse the same folder to resume. Cloudflare serves the optional pack. Player updates continue to use GitHub.

For manual installation, all three links below carry the same file:

- **Official download:** https://drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl
- **Alternate download (approved by qmqz):** https://drive.google.com/file/d/116NG_674djfnOzG64J9LFJxvcxrS74uX/view
- **Second alternate download (OneDrive, approved by qmqz):** https://1drv.ms/u/c/b3012d88a0f49a69/IQCChYJ-1MfYTKGD2Kwjxk19AUSH_IOK_4qnl7ZhiYafLEo?e=VddH4W

Extract the pack **outside** your Player folder (do **not** copy its JARs into `state/mods`), open **`HD Backgrounds.cmd`** beside `Play HD.cmd`, select the extracted folder containing `mods`, switch on what you want (all off by default): **4K backgrounds**, **HD interface and menus** (title screen, markers, save point glow, battle HUD, HD menus, battle text, HD text and dialogue boxes, chapter titles with Game Over and credits) and **Battle arenas** (HD ground and sky; uses more graphics memory), and click **Save**. Player ships 45 pinned SHA-256 fingerprints in `runtime/scenery-seed.json` (and no pack data or JARs); modified modules are flagged **Experimental** and require explicit consent because JARs can run arbitrary Java code with your Windows account permissions. Known limits: visible seams in some areas and higher VRAM usage. Full guide: [External Scenery Guide](docs/external-scenery.md).

The window has eight main switches in all, each turning several of the pack's mods on or off together: the three above plus **4K world map**, **Field effects and props**, **Battle spell and light effects**, **Boss effects and some summons** (SummonFX has its own pictures for only some spells and summons) and **Battle screen effects and movies**. All are off by default; the last three battle switches are only lightly tested. Each mod keeps its own fingerprint and approval, and one that is missing, changed or not approved is left out by name while the rest still run. A choice saved earlier that covers only part of a switch keeps working and shows as partly on; the first click turns every available part on, the next turns them all off. The window also carries the same Google Drive and OneDrive backup links, which only open your browser.

The same window (**HD Backgrounds and Extras**) also has **HD Effects** (on by default, for sharper spell and battle effects in Play HD), plus **60 FPS (Experimental)** and **120 FPS (Experimental)** (both off by default, for smoother HD battles in Play HD only; 120 FPS needs a 120 Hz screen and a fast PC). All three need no 4K pack, Play Native never uses them, and 60/120 FPS have been tested on one NVIDIA card so far — turn them off if you see problems. **Turn everything off** clears all 4K pack switches as well as 60 FPS, 120 FPS and HD Effects.

**Thank you, `qmqz`.** All of the 4K backgrounds, the title screen, markers, save point glow, battle HUD, HD menus, battle text, HD text and dialogue boxes, and chapter titles, Game Over and credits are your work, shared with the community: https://github.com/qmqz

<details>
<summary><b>Requirements, Lighting Options &amp; Known Limits</b></summary>
<br />

- **OS:** Windows 10 or Windows 11 (64-bit) — uses built-in Windows PowerShell 5.1 (works whether launched by double-click or from PowerShell 7).
- **Game Media:** Your own 4 NTSC-U PS1 discs (`.bin` images) or an existing Severed Chains extracted `files` folder.
- **Base Engine:** Official [Severed Chains 3.0.0 (Windows x64)](https://github.com/Legend-of-Dragoon-Modding/Severed-Chains/releases/tag/release-3.0.0), unzipped into its own folder.
- **Java 25:** [Windows x64 Java 25](https://docs.aws.amazon.com/corretto/latest/corretto-25-ug/downloads-list.html) — if you already ran official Severed Chains, `Setup.cmd` automatically reuses its Java 25.
- **SmartScreen &amp; Verification:** Beta binaries are unsigned (click **More info → Run anyway** if SmartScreen prompts). Setup and each launch verify your game files (`114,307` files) before opening — leave the console window open until the title screen appears.
- **HD character &amp; rigid-prop lighting (on by default in `Play HD`):** `hd.lighting` defaults to `lit` (colour scale `1.0`) and `hd.lighting.propPartRotation` defaults to `true`. Opt out with `-Dhd.lighting=unlit`, adjust scale with `-Dhd.lighting.scale=<float>` in `(0, 2]`, or restore character-root lighting for rigid props with `-Dhd.lighting.propPartRotation=false` (or `-HdPropRootLighting` in HD mode on `Launch-ContributorLive.ps1`). Bodies, two-part props, legacy rendering, and Native mode are unaffected by the prop-rotation setting.
- **Known limits (`v0.3.4-beta`):** 60 FPS and 120 FPS battles are experimental (120 FPS needs a 120 Hz screen and a fast PC; Haschel and Urobolus still move at 20 steps a second); some battle effects keep their original pixelated look; tested on one PC with an NVIDIA card, not on AMD or Intel graphics or Windows 10; external 4K backgrounds have visible seams in some areas and higher VRAM usage; the 4K world map uses about 1 GB more graphics memory; cut 57 was not separately seen (same module as cut 725); Kongol's stomach armor can break slightly in some battle poses and extreme poses can leave a small crease under his chin; unarmed field Miranda was not reached in live review; 0.3.2 has had controlled battle/field tests and visual verification, not a full playthrough; hosted background catalog updates &amp; revocation are deferred to a later release; LOD Character Studio `v0.4.0-beta` still has the older, stricter audio check; 4 carried dependency advisories (bundled libraries unchanged since `v0.1.7-beta`). See [Known Limitations](https://github.com/daemon2007/LOD-HD-Documentation/blob/main/KNOWN_LIMITATIONS.md).

</details>

<details>
<summary><b>Upgrading from an Earlier Beta</b></summary>
<br />

- **From `v0.1.5-beta` or later:** Run **`Update.cmd`** in your existing `%LOCALAPPDATA%\LOD HD Player` install. It downloads `v0.3.4-beta`, verifies its SHA-256, and upgrades in place while preserving your saves, `scenery.json`, `scenery-trust/`, settings, and user files.
- **From `v0.1.4-beta` or earlier:** Download [`LOD-HD-Player-v0.3.4-beta-win64.zip`](https://github.com/daemon2007/LOD-HD-Player/releases/download/v0.3.4-beta/LOD-HD-Player-v0.3.4-beta-win64.zip), extract it into a new folder, and run **`Setup.cmd`** (upgrades in place or installs side by side and offers to copy your saves).
- **If an earlier version stopped with `Canonical Ogg digest mismatch`:** Download `v0.3.4-beta`, extract it into a new folder, and run **`Setup.cmd`** with the `files` folder you already have. Most players won't need to extract their discs again.
- **Stuck on "Resume Setup with the original Player media"?** Download `v0.3.4-beta`, extract it into a new folder, and run the new **`Setup.cmd`**. It moves the unfinished install aside and starts a fresh one.
- **Saved pose corrections:** Pose corrections saved against pre-`v0.1.6` built-in models no longer load; re-create them on the updated models if needed. Game saves are unaffected.

</details>

<details>
<summary><b>Verification &amp; Release Checksums (v0.3.4-beta)</b></summary>
<br />

| File | Size | SHA-256 |
| --- | ---: | --- |
| `LOD-HD-Player-v0.3.4-beta-win64.zip` | 1,146,037,338 bytes | `485065e7e3e2c511272bb2d5195761f1343e54dc36f37119d0aea9d2a3e1abe8` |
| `latest.json` | 3,123 bytes | `2248f89caeb099b31bf38b8bf94ab349a97cee4d7b6715dbd4a93f134d2ed956` |
| `LOD-HD-Player-v0.3.4-beta-engine-source.zip` | 14,142,205 bytes | `d17cd2a93a6ed5e6872988e63d8ecf6ad7be6aab09fa565cc8a456d9f2672440` |
| `LOD-HD-Player-v0.3.4-beta-third-party-source.zip` | 78,245,081 bytes | `c86e4bd22bc6f4958fcd9408aa65161bf5201066112b5d80a3a4974187598f8e` |
| `LOD-HD-Player-v0.3.4-beta-SHA256SUMS.txt` | 409 bytes | `cceb906a5c4b84f7438fa76d3290de9b3e0f66a27550c00c785721bd23082129` |

Engine source corresponds to commit `19f8d0bebb8f277b9ddb2b3f040f146252315952`. The third-party source archive is byte-identical to the one for `v0.3.1-beta`.

</details>

<p><sub><b>Developer docs:</b> NPC replacement infrastructure (33 built-in HD villager appearances ship in <code>v0.3.4-beta</code>) is documented in <a href="docs/npc-rule-preview.md">NPC Rule Preview</a>.</sub></p>

---

## Project Ecosystem

| Repository | Purpose | Latest |
| --- | --- | --- |
| **[LOD-HD-Player](https://github.com/daemon2007/LOD-HD-Player)** | Modified Severed Chains engine, Windows Player installer &amp; updater | [`v0.3.4-beta`](https://github.com/daemon2007/LOD-HD-Player/releases/tag/v0.3.4-beta) |
| **[LOD-Studio](https://github.com/daemon2007/LOD-Studio)** | LOD Character Studio (formerly HD Pose Studio): 9-character &amp; weapon importer, animation diagnostics &amp; Interactive Academy v27 | [`v0.4.0-beta`](https://github.com/daemon2007/LOD-Studio/releases/tag/v0.4.0-beta) |
| **[LOD-HD-Assets](https://github.com/daemon2007/LOD-HD-Assets)** | Starter packs, 9-character authoring rigs, weapons &amp; clip policy | [Releases](https://github.com/daemon2007/LOD-HD-Assets/releases) |
| **[LOD-HD-Documentation](https://github.com/daemon2007/LOD-HD-Documentation)** | Install guides, Academy onboarding, known limitations &amp; contributing | [Handbook](https://github.com/daemon2007/LOD-HD-Documentation) |

<p align="center">
  <sub>
    <a href="https://github.com/daemon2007/LOD-HD-Documentation/blob/main/PLAYER_INSTALL.md">Install &amp; Play Guide</a> &nbsp;·&nbsp;
    <a href="https://github.com/daemon2007/LOD-HD-Documentation/blob/main/KNOWN_LIMITATIONS.md">Known Limitations</a> &nbsp;·&nbsp;
    <a href="docs/external-scenery.md">External Scenery</a> &nbsp;·&nbsp;
    <a href="docs/npc-rule-preview.md">NPC Rule Preview</a> &nbsp;·&nbsp;
    <a href="BUILD_AND_PACKAGE.md">Build &amp; Package</a> &nbsp;·&nbsp;
    <a href="CONTRIBUTING.md">Contributing</a> &nbsp;·&nbsp;
    <a href="LICENSE">License</a> &nbsp;·&nbsp;
    <a href="CREDITS">Credits</a> &nbsp;·&nbsp;
    <a href="THIRD_PARTY.md">Third-Party Notices</a>
  </sub>
</p>
