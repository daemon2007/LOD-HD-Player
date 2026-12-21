# External scenery on Windows

Scenery is optional. Only select modules from a trusted source. They run Java code with your account's permissions. Keep the external directory separate from the Player installation, state, retail data and Java installation. Use ordinary directories and files without junctions or symbolic links.

Create a UTF-8 `scenery.json` file in the Player's `state` directory. The `disc1`, `later`, and `arena` directory keys are individually optional; include only the keys you need (for example, omit `arena` for field-only scenery, or omit all three for a modules-only profile). When present, each directory key must be a direct child of your external scenery root. A profile must specify at least one texture root or module. Replace the example module entry with the exact ID and relative path supplied by your provider. Each file must contain one module and sit one directory below the root.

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

Adding a `"sha256"` fingerprint (64 lowercase hexadecimal characters) to each module entry is recommended. When present, the launcher hashes the module file before startup and refuses to launch on a mismatch or malformed value. When omitted, the module loads without fingerprint verification.

Choose individual field modules only. A directory mapping supplies a texture search path and does not enable any module. Omit `modules` for a texture-path-only launch. Leave managed modules out of the regular `state/mods` directory. That directory remains active for ordinary user mods in every mode.

From the Player folder, run the following command with your own external directory.

```powershell
& ".\Play HD.cmd" -SceneryPack "<external scenery root>"
```

The contributor and release PowerShell launchers also accept `-SceneryPack`. Plain HD uses the normal launcher without the option. Native rejects the option. All three modes use the same saves.

A managed launch stages the selected modules and ordinary mod JARs together in a temporary directory and marks it as in use. On startup, a managed launch removes any stale `scenery-*` staging directories left behind by killed or crashed launches under the same temporary root, leaving unrelated directories untouched. Use unique filenames and module IDs. Check free space for this temporary copy. A missing file, a duplicate filename or a provider mismatch can prevent startup. Keep external textures where they are.

Managed IDs stay out of campaign preferences and mod selection. Ordinary mod changes still use the usual campaign prompts. If you previously installed a provider as a regular mod, remove that copy and open the campaign once with the managed profile to refresh its saved selection before switching modes. Back up existing saves before changing mods.

Check your provider's scene activation messages in the game log. A discovery message alone cannot confirm that external textures were displayed.
