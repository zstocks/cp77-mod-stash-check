# StashCheck roadmap

A personal Cyberpunk 2077 mod that marks backpack items I already have a copy of in my stash, so I can decide what to sell, disassemble, or stash without checking by hand.

## Goal

- **Weapons:** flag a backpack weapon when the stash already holds the same variation at Tier 5++ (legendary++). Only the stash copy's tier matters: a plain Legendary Kanabo in the backpack is flagged when a Legendary++ Kanabo is stashed. Confirmed as the wanted behavior 2026-12-23.
- **Clothing:** flag a backpack clothing item when the stash already holds the same item.
- **Final form:** a small icon on the item tile in the backpack, vendor, and stash screens.

## Environment

- Game: Steam, Update 2.5, at `E:\SteamLibrary\steamapps\common\Cyberpunk 2077`
- Frameworks (managed by Vortex): RED4ext, Cyber Engine Tweaks (CET), ArchiveXL, TweakXL, redscript
- This mod is work in progress and stays out of Vortex. It is linked into the game folder by a directory junction (see Layout).

## Layout

The repo mirrors the game's folder tree, so it can be zipped into an installable mod later.

```
StashCheck\
  ROADMAP.md
  .gitignore                          (ignore *.log, reference\)
  bin\x64\plugins\cyber_engine_tweaks\mods\StashCheck\
    init.lua                          (CET mod, steps 1-4)
  r6\scripts\StashCheck\              (redscript, steps 5-6; junctioned into the game like the CET folder)
  tools\check-reds.ps1                (compiles StashCheck.reds alone against the vanilla bundle, no game launch)
  reference\                          (vanilla scripts, not committed; copied from <game>/tools/redmod/scripts/{core,cyberpunk}, CDPR .script syntax, no decompile needed)
```

## Steps

Each step is a finishable deliverable. Do them in order; commit after each.

- [x] **1. Backpack dump (CET).** `GetMod("StashCheck").DumpBackpack()` prints weapons and clothing with record ID, type, quality, plus level, and iconic flag. Ran in game 2026-12-23: 937 items, 42 weapons, 39 clothing.
- [x] **2. Stash dump (CET).** Same output for the stash. Ran 2026-12-23 at the apartment and away from it: stash entity found both times, 1850 items, 1234 weapons.
- [x] **3. Match key and console report.** Define the key, build a set from the stash, print "backpack items already stashed." Ran 2026-12-23: 6 weapons and 11 clothing flagged, checked against the stash screen. `BuildReport()` returns the data, `Report()` prints it. Key: weapon = record, counted only for stash copies at Legendary plus >= 2; clothing = record. Fists and `*_Cutscene` records ignored.
- [x] **4. CET overlay window.** Show the step 3 report in an ImGui window. This is version 0, usable in play. Works 2026-12-24, with the overlay and via the toggle hotkey during play. Localized names, record path on hover, Refresh button.
- [x] **5. Redscript hello world.** Wrap the item tile controller and draw a badge on every tile. Proves the hook and the ink widget. Seen in game 2026-12-24 in backpack, stash, and vendor. Note: the 2.x grids refresh through `NewRefreshUI(UIInventoryItem)`, not `RefreshUI`; both must be wrapped.
- [x] **6. Real badge.** Show the badge only on duplicates, in the backpack, vendor, and stash screens. This is version 1. **Done 2026-12-24.** Code written: `StashCheckSystem` (ScriptableSystem) rebuilds the stash record sets at most once per second of engine time; tiles ask it `IsCovered(itemID)`. Player side is detected by `UIInventoryItem.GetOwner().IsPlayer()` on the 2.x path and by `ItemDisplayContext` Backpack/VendorPlayer on the legacy path (the stash screen is the vendor screen in storage mode: stash side = Vendor, player side = VendorPlayer). First test 2026-12-24: badges matched the CET window exactly, but only inside the apartment (fixed via the CET bridge, see question 4), and the label was hard to read on small clothing tiles. Second test: bridge works outside the apartment, nothing regressed. Final badge: a brand-yellow (0.95/0.90/0.0) check mark in a ring, 30 px, drawn from `inkCircle` and two rotated `inkRectangle`s; top right on weapons (margin right 8), top left on clothing (margin left 12, past the mod-slot flag's corner). It is parented next to `m_iconicTint`, the tile's top layer, not the tile root: anything appended to the root sits under a translucent slot overlay that desaturates it (looked olive, picked up blue). Colour values above 1.0 bloom into a solid disc once above the overlay. No vanilla atlas exposes a check icon to scripts (searched every atlas path and texture part named in `reference\`, installed mods, and `tweakdb.bin`), and shipping our own atlas would need an archive.

## Open questions

Answer these from in-game output or the decompiled scripts, then record the answer here.

1. Does the same gun at different tiers share one TweakDB record, or are there several records per gun?
   **One record per preset, shared across tiers.** The step 1 dump showed `Items.Preset_Kanabo_Default` twice (Legendary plus 0 and Legendary plus 2) and `Items.Preset_Yukimura_Neon` twice (plus 0 and plus 2). Different presets of one gun are different records (`Preset_Ajax_Default` vs `Preset_Ajax_Krausser`), which is the "variation" we want. So the weapon key is record + quality + plus. Exclude `Wea_Fists` and `*_Cutscene` records.
2. Is plus level readable as `item:GetStatValueByType(gamedataStatType.IsItemPlus)` with values 0, 1, 2? If not, what is the right lookup?
   **Yes.** `gameItemData.GetStatValueByType` returns Float; `RPGManager.GetItemPlus(itemData)` wraps exactly that call (reference/cyberpunk/managers/rpgManager.script:665). The UI casts to Int32 and shows `+` for 1 and `++` for 2 or more (reference/cyberpunk/UI/inventory/InventoryItem.script:712-722). `RPGManager.GetItemDataQuality` only ever yields Common..Legendary (the Quality stat is 0-4); `LegendaryPlus`/`LegendaryPlusPlus` enum members are UI-side combinations. So "Tier 5++" = quality Legendary AND plus >= 2.
3. Do `RPGManager.IsItemWeapon` and `RPGManager.IsItemClothing` catch everything, with nothing misfiled?
   Both compare `RPGManager.GetItemCategory(itemID)`, which reads the TweakDB `ItemCategory` record of the item (rpgManager.script:674-682 and 1359). Nothing is hard-coded, so misfiling can only come from TweakDB data. The step 1 dump now prints `gameItemData.GetItemType()` per item so this can be eyeballed in game.
4. How is the stash entity fetched from script? One candidate is a fixed entity ID used by existing stash mods; confirm against a current mod's source.
   **Fixed entity hash `16570246047455160070`.** DisclosedHiddenGems (installed, `r6\scripts\DisclosedHiddenGems\Annotations\PlayerPuppet.reds:46`) does `GameInstance.FindEntityByID(game, id) as Stash` with that hash. EquipmentEx instead captures the entity in `@addMethod(Stash) OnGameAttached`. CET form: `Game.FindEntityByID(entEntityID.new({ hash = 16570246047455160070ULL }))`, confirmed in step 2. **Redscript caveat:** vanilla `EntityID` exposes no `hash` field or `FromHash`; DisclosedHiddenGems only compiles because Codeware adds `EntityID.FromHash`. To stay Codeware-free, the CET half finds the persistent entity by hash and hands it to `StashCheckSystem.RegisterStash` every 2 s until `HasStash()` is true. A `Stash.OnTakeControl` wrap also registers an apartment stash device when it streams in, but that alone was not enough: the first in-game test of step 6 (2026-12-24) showed badges only inside the apartment, because the device detaches when you leave and the weak ref goes null.
5. Can the stash be queried when the player is nowhere near it? If not, save a snapshot whenever the stash closes and match against that.
   **Yes.** Step 2 found the stash entity and listed all 1850 items both at the apartment and away from it. No snapshot needed.
6. Which class draws item tiles in 2.5? `InventoryItemDisplayController` is the expected target; confirm in the decompiled scripts.
   **Confirmed.** `class InventoryItemDisplayController extends BaseButtonView` (reference/cyberpunk/UI/inventory/inventoryItemDisplayController.script:8). Subclasses: `InventoryWeaponDisplayController`, `InventoryCyberwareDisplayController`, `InventoryRipperdocDisplayController`, `VisualDisplayController`. Wrapping the base class covers weapons too.

## Working rules

- The API names in this file and in `init.lua` came from memory, not from the game's source. Verify each against `reference\` before building on it. (Done for step 1 on 2026-12-23: every call in `init.lua` matches `reference\`.)
- Step 1 observation: 11 backpack clothing items report `GetItemType()` = Invalid and quality Common (vanilla `Coat_08_basic_01`, `Q001_Pants`, `Tech_02_rich_02`, plus `xl_*`/`yv_*` mod items). They still pass `IsItemClothing`, which reads the TweakDB record. If type is ever needed for such items, read it from the record (`RPGManager.GetItemType(itemID)`) instead of the item data. Clothing matches on record alone, so this does not affect the key.
- `reference\` is CDPR's original `.script` syntax (`function`, `import`), not redscript `.reds`; grep for `function Name`, not `func Name`.
- I am the tester: the game has to be launched and the result reported or read from the logs.
- Logs to read after a test:
  - `bin\x64\plugins\cyber_engine_tweaks\mods\StashCheck\StashCheck.log` (this mod's output)
  - `bin\x64\plugins\cyber_engine_tweaks\cyber_engine_tweaks.log` (Lua errors)
  - `r6\logs\redscript_rCURRENT.log` (redscript compile errors, steps 5-6)
- Use `@wrapMethod`, never `@replaceMethod`, to stay compatible with other mods.
- Check redscript before launching: run `tools\check-reds.ps1`. It compiles only StashCheck.reds against a scratch copy of `r6\cacheinal.redscripts`. Compiling the whole `r6\scripts` folder standalone is useless: scripts that RED4ext plugins (Codeware, mod_settings) inject at launch are missing, so unrelated mods flood the log with errors.
- Prefer restarting the game over CET's "Reload all mods". A reload on 2026-12-24 crashed the game (access violation, no stack, nothing in any log, and StashCheck had not even reached `onInit`). This install has about one crash report a week in `%LOCALAPPDATA%\REDEngine\ReportQueue`, so reload crashes are not a StashCheck signal on their own. StashCheck now does no game calls outside `onInit`/`onUpdate`/`onDraw`, and defers heavy work to `onUpdate`.
- Ink widgets added to an item tile must be parented next to `m_iconicTint` (see step 6 notes), never appended to `GetRootCompoundWidget()`, or they render under the slot overlay.
- Do not use `ImGui.Columns`/`SetColumnWidth`/`NextColumn` under CET. The first time that code ran (2026-12-24) the game crashed on overlay open; `ImGui.Text` + `ImGui.SameLine(offset)` works and is what every installed CET mod uses. Name lookup via `Game.GetLocalizedTextByKey(itemRecord:DisplayName())` is fine (same idiom as AppearanceMenuMod).
- Reference for existing technique: the Iconic Weapons tracker CET mod (Nexus mod 17452) reads inventory and stash in real time.
