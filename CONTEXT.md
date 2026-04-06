# TrinketCD — Project Context

World of Warcraft (Retail) addon written in Lua. Tracks on-use trinket cooldowns as draggable icons on screen.

## Tech Stack

- **Language:** Lua 5.1 (WoW embedded)
- **API:** WoW Retail API (Interface 120001 / Midnight)
- **UI framework:** Custom `MiniFramework` (`Core/MiniFramework.lua`) — provides sliders, checkboxes, dropdowns, standalone windows.
- **Icon rendering:** `IconSlotContainer` (`Core/IconSlotContainer.lua`) — layout engine for spell icons with cooldown swipes, glows, and Masque support.
- **Saved variables:** `IconHUDDB` (declared in TOC). Accessed via `mini:GetSavedVars()`. Migrated by `Config/Migrator.lua`.

## File Load Order (from TOC)

```
Libs → Namespace → Locales → Utils → Core → Modules → Config → IconHUD.lua
```

## Architecture

### Active Module: Screen CDs (`Modules/ScreenCDsModule.lua`)

The only active module. Places individual cooldown icons anywhere on screen.

- **Entry types:** `item` (trinket/item cooldowns via `GetItemCooldown`), `spell` (spell cooldowns via `C_Spell.GetSpellCooldown`), `buff` (active auras via `C_UnitAuras`).
- **Auto-detect:** `M:DetectTrinkets()` scans equipped trinket slots (13, 14) using `GetInventoryItemID` + `GetItemSpell` to find on-use trinkets.
- **Visibility modes:** `ShowOnlyWhenAvailable` (show only when off cooldown) or always visible.
- **Per-icon options:** Size, reverse swipe, glow (with glow type), sound alerts, visibility mode.
- **Draggable:** Icons are movable when Test Mode is active or Unlocked is checked. Positions saved to `entry.Offset`.
- **Combat-safe:** Marked `CombatSafe = true` so refreshes work during `InCombatLockdown()`.
- **Update strategy:** `OnUpdate` ticker (0.1s) polls all entries. `UNIT_AURA` event forces buff re-checks. State cached (`LastStartTime`, `LastDuration`, `LastAuraInstanceID`) to avoid redundant `SetSlot` calls.

### Config (`Config/ScreenCDs.lua`)

Single-panel UI (no tab strip). Collapsible entries with per-icon settings. "Detect Trinkets" button auto-adds equipped on-use trinkets.

### Config → Module data flow
1. Config UI widget calls its `SetValue` callback, writing directly to `db.Modules.ScreenCDsModule.<Option>`.
2. Callback calls `config:Apply()` → `addon:Refresh()` → module's `:Refresh()`.
3. Module reads from `db` in `:Refresh()` and updates frames/icons accordingly.

### Test Mode
- Toggled via the **Test** button in the config title bar or `/trinketcd test`.
- `TestModeManager` calls module's `:StartTesting()` / `:StopTesting()`.
- Test mode auto-stops on entering combat (`PLAYER_REGEN_DISABLED`).

### Key APIs Used
- `GetInventoryItemID("player", slot)` — equipped item ID
- `GetItemSpell(itemId)` — on-use spell name/ID
- `GetItemCooldown(itemId)` — item cooldown state
- `C_Spell.GetSpellCooldown(spellId)` — spell cooldown state
- `C_UnitAuras.GetUnitAuras("player", filter)` — player auras
- `C_UnitAuras.GetAuraDuration("player", instanceID)` — native DurationObject for buff display

## Localization

- All user-facing strings go through `L["Key"]`.
- English defaults in `Locales/enUS.lua` via `L:SetDefaultStrings({})`.
