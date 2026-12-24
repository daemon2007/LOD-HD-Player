# Optional 4K backgrounds and interface mods (`HD Backgrounds.cmd`)

Optional 4K field background artwork, eight interface mods and the battle arenas are provided separately by **`qmqz`**. All three links below carry the same file:

- **Official download:** https://drive.google.com/drive/folders/1CxU0UhbBCANn4AnsIKWYmYQwGX2cTgZl
- **Alternate download (approved by qmqz):** https://drive.google.com/file/d/116NG_674djfnOzG64J9LFJxvcxrS74uX/view
- **Second alternate download (OneDrive, approved by qmqz):** https://1drv.ms/u/c/b3012d88a0f49a69/IQCChYJ-1MfYTKGD2Kwjxk19AUSH_IOK_4qnl7ZhiYafLEo?e=VddH4W

## Recommended setup (`HD Backgrounds.cmd`)

1. Extract the pack to its own folder **outside** your Player installation (ordinary directories and files, no junctions or symbolic links). Keep the pack outside `state/mods` to avoid conflicts.
2. Open **`HD Backgrounds.cmd`** beside `Play HD.cmd` in your installed Player folder.
3. Paste the extracted folder path (or click **Browse**) and press Enter to scan the folder containing `mods`.
4. Switch on what you want (**4K backgrounds** is one switch for all ten places; **Turn on all verified** switches on every verified part, and **Turn everything off** clears them) and click **Save**. A choice saved earlier that covers only part of a switch keeps working and shows as partly on; the first click turns every available part on, the next turns them all off. The **Interface extras** group has its own **All verified extras** button. **Off** clears every box, and saving with no boxes checked turns everything off.
5. Launch **`Play HD.cmd`** to use your selection offline, or **`Play Native.cmd`** anytime for original PS1 models and backgrounds (no scenery properties or JARs are staged).

### Interface extras

Eight interface mods from the same pack can be switched on beside the backgrounds. They are **off by default**, and you can choose them with or without any background:

| Choice in the window | Mod ID | What it changes |
| --- | --- | --- |
| Title screen | `title_background_4k` | Replaces the title background with 4K art |
| Player and location markers | `hd_markers` | Redraws the player arrow and exit markers in the field |
| Save point glow | `save_point_fx` | Adds a glow and sparkles to field save points |
| Battle HUD | `battle_hud_hd` | Replaces the battle panel portraits and icons with HD art |
| HD menus | `hd_menus` | Redraws the menu screens: frames, item icons, menu lettering and the portraits of the original nine characters. Menus always show the pack's portraits, even when an imported character replaces a model. Battle text and conversation text are separate boxes below. Needs the Windows fonts Franklin Gothic Medium and Times New Roman |
| Battle text | `battle_text` | Redraws the words and numbers in battle: damage and healing digits, the level-up report and the button prompts. It draws only in battles, and the menus, field and conversation text are unchanged. It draws its lettering with the Windows fonts Franklin Gothic and Impact |
| HD text and dialogue boxes | `hd_dialogue` | Redraws the letters of **all** text the game writes with its normal font, not only conversations: the speech boxes (with their frame and the "more text" arrow), the title and options screens, notifications and battle text, and, with HD menus off, the menu text too. With HD menus on, an open menu keeps HD menus' own lettering. Lines break and scroll exactly as in the original game. Needs the Windows font Franklin Gothic Medium; without it Windows picks another face and the look changes without any message |
| Chapter titles, Game Over, credits | `legacy_ui` | Replaces the chapter title cards, the Game Over picture and the end-credits text with HD art. It is a picture swap and changes no text layout |

None of the eight needs a texture folder. They work only in `Play HD`, like the backgrounds, and `Play Native` loads none of them even if they are saved. They are session-only: their IDs never enter a campaign's mod list or a save. If a mod cannot apply (for example after a game update), it logs a line and leaves the original art, so check the game log for its activation message rather than assuming it loaded.

### 60 FPS (Experimental)

The same window has one tick box, **off by default**, for smoother HD battles. It draws every step of a battle three times (the battle itself should run at the same speed; on a slow PC, or after a long stutter, it may run slower than with the box unticked. This has not been measured on slow PCs) and moves the party's HD models on the graphics card. It is **not** a pack mod: it needs no 4K pack, and turning the 4K boxes off does not change it. It works only in `Play HD`; `Play Native` never uses it, and updating or repairing Player keeps your choice. It has been tested on one NVIDIA card so far. If you see problems, untick it and save. A graphics card that cannot do it falls back to the normal drawing on its own. An older Player ignores the setting, and an older window drops it the next time it saves.

Two HD bodies still move 20 steps a second with the box ticked: **Haschel**, because his arm correction cannot be done by the graphics card or blended between steps, and the **Urobolus** enemy. They are drawn three times like everything else, but the picture only changes 20 times a second, so next to the others they can look slightly choppier. The camera and most other models still move at 60; menus and text do not need it.

### Battle arenas (HD ground and sky)

The pack's battle arenas mod (`ArenaHD-v11.jar` plus its `ArenaHD` folder of 162 pictures) gives battles an HD ground and sky. It appears as one box, **Battle arenas (HD ground and sky)**, in the window's third column. It is **off by default**, works only in `Play HD` (`Play Native` loads nothing from it even if it is saved), and its ID never enters a campaign's mod list or a save. Put the `ArenaHD` folder in the same place as the pack's other folders (`disc1`, `later`), next to the `mods` folder.

- **What it costs.** It uses more graphics memory and can add a short pause when a battle loads. Measured on one NVIDIA card with the other extras on, forced test battles only: the game's own graphics memory peaked about 30 to 80 MB higher in a battle (roughly 410 MB without the arenas, 440 to 490 MB with them), and every battle already has one pause of about 1.3 to 1.4 seconds when it loads. **The first battle with the arenas on can freeze for about 1.5 seconds more** (in 2 of the 4 arenas-on test runs the load took about 11.3 seconds instead of 9.5); later battles showed only a few extra stalls of 0.1 to 0.3 seconds. The likely cause is the graphics driver building the mod's shader once and reusing it afterwards; that is not proven. Battles then ran at the same smooth speed as before at both 20 and 60 FPS. Natural play has not been measured. A weaker graphics card may do worse; if battles stutter or the game runs out of graphics memory, untick the box and save.
- **Checks.** **Rescan** (and again when you press **Save**) reads every one of the 162 pictures and compares its size and SHA-256 with the fingerprints in `runtime/scenery-seed.json`; the window shows "Checking battle arena pictures: N of 162 files..." while it works and ignores input until it is done. If a picture changed after the window was opened, Save stops and nothing is saved until you press **Rescan** and review the result. At each launch the Player re-checks the exact file names and sizes, refuses links and junctions, and holds all the files open so they cannot be changed or deleted while the game runs. The JAR is fully checked by SHA-256 at every launch. Any mismatch makes the module **Experimental**, and it loads only after you accept the consent prompt, which is tied to the exact contents you accepted.
- **What the launch check does not catch.** The launch check does not read the pictures' contents. If you swap a picture for another of exactly the same size after you last pressed **Save** (or **Rescan**), the launch will not notice; it does catch added, removed, renamed or resized files and links. It also cannot stop a program that already had a file open for writing before the Player locked it. Press **Rescan** and then **Save** after you change anything in the folder.
- **Falls back quietly.** The mod patches the battle shaders at run time. If a game update changes the shader text, it logs a "retained ..." line and leaves the original look. Check the game log for "Arena HD surface" and "Arena HD sky" lines to confirm it loaded. Some indoor battles have no sky line, which is expected.

### World map, field, battle, screen and movie boxes

Five boxes group the pack's world map, field and battle mods (the window shows them as main switches beside the backgrounds, the interface and the arenas). All are **off by default**, work only in `Play HD` (`Play Native` passes no mod at all), and never put an ID into a campaign's mod list or a save. A box switches its mods on or off together; each mod keeps its own fingerprint, approval and file lock. A mod that is missing, changed or not approved is left out **by name** and the rest still run; mods that name a `together` set (FieldFlow, AtmosphereFX and WeatherFX; MagicFX, TrailFX and BitmapFX) are left out as a set.

- **What was tested.** The world map and field mods were run in forced test scenes on one PC with staged saves (not natural play). With WorldFX, WarpFX and EndinessScenery switched on **together**, the game's graphics memory peaked at about 2.2 GB on the world map instead of about 1.2 GB; the share of each mod was not measured. Water and lava changes are subtle. WeatherFX never logged that it was active and no snow or footprints were seen, so it is not shown to work.
- **Battle, screen and movie mods (three boxes).** Battle spell and light effects (MagicFX, TrailFX, BitmapFX, ParticleAlpha, ParticleFX, RayFX, ArcLight, SpellLight, TransformFX), Boss effects and some summons (BossFX, SummonFX) and Battle screen effects and movies (ScreenFX, Transitions, AdditionFX, Cinema). They have **not yet been tested in a battle** by this project. SummonFX has its own pictures for only some spells and summons (16 of the 51 routes it knows); the others keep the original look. BossFX and the battle arenas each build their own copy of a shader and neither rewrites a shared file. AdditionFX and ScreenFX sit close to combat timing and are the ones to switch off first if a fight feels different.
- **Left out on purpose.** MorphFX (it needs the battle actors mod, which is not supported here) and the battle actors mod itself.

### Thank you, qmqz

Everything in the 4K pack (the backgrounds, title screen, markers, save point glow, battle HUD, HD menus, battle text, HD text and dialogue boxes, and chapter titles, Game Over and credits) is the work of `qmqz`, who made it and shared it with the community. After you save with at least one pack module on, the window shows a small thank-you card; the **Thank you, qmqz** link opens it any time. Its button opens https://github.com/qmqz only when you click it.

### Forty-five-fingerprint verification and boxes (`runtime/scenery-seed.json`)

Packaged Player releases ship **forty-five pinned SHA-256 fingerprints** (and **no** pack data or JARs) in `runtime/scenery-seed.json` (catalog revision 2) so `HD Backgrounds.cmd` can mark matching modules as **Verified**. Each entry has a category: **background** for `disc1_scenery`, `later_scenery`, `seles_village`, `seles_overlook`, `seles_parents`, `fletz_entrance`, `fletz_canal_bridge`, `fletz_crystal_shop`, `fletz_city`, and `donau_city`; **interface** for `title_background_4k`, `hd_markers`, `save_point_fx`, `battle_hud_hd`, `hd_menus`, `battle_text`, `hd_dialogue`, and `legacy_ui`; **battle** for `seraphim_arenas`, `magic_fx`, `trail_fx`, `bitmap_fx`, `particle_alpha`, `particle_fx`, `ray_fx`, `arc_light`, `spell_light`, `transform_fx`, `boss_fx`, `summon_fx`, `screen_fx`, `transition_fx`, `addition_fx` and `iki_cinema`; **field** for `warp_fx`, `world_fx`, `endiness_scenery`, `field_shadows`, `water_fx`, `lava_fx`, `fire_fx`, `field_flow`, `atmosphere_fx`, `weather_fx` and `field_props`. Entries may carry `box`, `optional` and `together` and the catalog a `boxes` list: a **box** is one control in the window for several mods (4K world map, Field effects and props, Battle spell and light effects, Boss effects and some summons, Battle screen effects and movies); **optional** means a file that is missing, changed or not approved is skipped by name at launch instead of failing the whole profile (it is never loaded); **together** names mods that are skipped or kept as a set (FieldFlow, AtmosphereFX and WeatherFX; MagicFX, TrailFX and BitmapFX). Fingerprint, approval and file lock stay per file, `state/scenery.json` is unchanged, and Play Native passes no mod at all. MorphFX, DartCart, MenuDetails, the pack's villager mods and the five character and combat mods are refused by the catalog check. The window's third column ("Field and battle") is drawn only when the catalog has a field or battle entry, and today it holds the battle arenas box and the seven boxes. That entry also lists the name, size and SHA-256 of each of its 162 picture files (fingerprints only, no pictures). The list is closed: mods that change characters, models or combat (such as the pack's party, Dart, battle-actor and combat-contact mods) are not supported here and a catalog that names them is refused.

- Modules whose SHA-256 differs from the pinned fingerprint are flagged **Experimental** and require explicit user consent before loading.
- **Security notice:** Scenery modules run Java code with your Windows account permissions. Only approve Experimental versions from a source you trust.
- **Known limits:** The external 4K pack has visible seams in some areas and significantly increases graphics memory (VRAM) usage compared to native PS1 backgrounds. The title screen mod logs a texture-leak warning when the title closes. Hosted catalog updates and revocation are deferred to a later release.

## Advanced: Manual `scenery.json` and `-SceneryPack`

For automated or custom external scenery layouts, manual profiles and `-SceneryPack` still work. Keep the external directory separate from the Player installation, state, retail data, and Java installation, and use ordinary directories without junctions or symbolic links.

Create a UTF-8 `scenery.json` file in the Player's `state` directory. The `disc1`, `later`, and `arena` directory keys are individually optional; when present, each must be a direct child of your external scenery root. Each module file must contain one module and sit one directory below the root.

```json
{
  "disc1": "first",
  "later": "remaining",
  "arena": "surfaces",
  "modules": [
    {
      "id": "example_field",
      "file": "extensions/example.jar",
      "sha256": "<64 lowercase hex characters>"
    }
  ]
}
```

Including `"sha256"` (64 lowercase hex characters) is recommended: the launcher hashes each module before startup and refuses to launch on a mismatch or malformed value. When omitted, the module loads without fingerprint verification. Omit `modules` for a texture-path-only launch. Leave managed modules out of `state/mods`.

From the Player folder, launch with:

```powershell
& ".\Play HD.cmd" -SceneryPack "<external scenery root>"
```

The contributor and release PowerShell launchers also accept `-SceneryPack`. Plain `Play HD` uses the saved configurator profile (if any); `Play Native` ignores scenery completely and rejects `-SceneryPack`. All modes share the same saves.

A managed launch stages selected modules and ordinary mod JARs together in a temporary directory (removing stale `scenery-*` directories from prior crashed launches on startup). Use unique filenames and module IDs, and check free disk space. A missing file, a duplicate filename, or a provider mismatch can prevent startup. Back up existing saves before changing mods. Managed IDs stay out of campaign preferences and mod selection. If you previously installed a provider as a regular mod, remove that copy and open the campaign once with the managed profile to refresh its saved selection before switching modes. Check your provider's scene activation messages in the game log; a discovery message alone cannot confirm external textures were displayed.
