# NPC Rule Preview (Developer Documentation)

> **Status in `v0.1.8-beta`:** Prepared infrastructure only — **not active** in packaged `v0.1.8-beta` Player releases. No NPC packages, models, or rules are shipped (`user_npc_props=0`, `overrides=[]`).

This preview resolves field NPC rules in **Play HD** without replacing any models. Native mode ignores the NPC registry. Party actors and specialized built-ins remain protected.

Create a test package at `state/user-npc-packages/<id>/manifest.json` with `{"schema":"npc-dry-run-package-v1","id":"<id>"}`. Use a lowercase package ID such as `test-villager`. No model or texture files are used; Studio pins the manifest bytes when saving a rule.

Author a rule from the live actor inspector, Native Actor Library, or Scene Explorer. Live selections with a proven placement default to **Placed actor**; offline selections default to **Scene**. Inspect all matching catalog rows before choosing **Global appearance**. Global appearance requires both the model and the verified retail texture to match.

Use **Replacements → NPCs** to inspect the winning rule and matching rules for the last recorded actor, choose **Use default**, roll back to the previous revision, or disable all NPC rules. Relaunch Play HD after editing the registry. A receipt records a dry-run decision, not an HD draw; it clears when the matching actor leaves or its appearance no longer matches. If the registry or a selected manifest fails validation, NPC dry runs are disabled without changing party replacements.
