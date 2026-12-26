-- StashCheck: mark backpack items that already have a copy in the stash.
--
-- Install to:
--   <game>\bin\x64\plugins\cyber_engine_tweaks\mods\StashCheck\init.lua
-- Run (CET console, or bind the hotkeys in CET's Bindings tab):
--   GetMod("StashCheck").ToggleWindow()   -- step 4: report in an ImGui window (also shown while the CET overlay is open)
--   GetMod("StashCheck").Report()         -- step 3: backpack items already stashed
--   GetMod("StashCheck").DumpBackpack()   -- step 1: raw backpack dump
--   GetMod("StashCheck").DumpStash()      -- step 2: raw stash dump
--
-- Match rules (ROADMAP.md, Goal):
--   Weapons:  flag a backpack weapon when the stash holds the same record
--             (a record is one preset/skin) at Tier 5++ (Legendary, plus >= 2).
--   Clothing: flag a backpack clothing item when the stash holds the same record.

local StashCheck = {}

-- The player's stash is one persistent entity shared by every stash in the
-- game, reachable from anywhere (verified in step 2). Hash taken from
-- r6\scripts\DisclosedHiddenGems\Annotations\PlayerPuppet.reds.
local STASH_ENTITY_HASH = 16570246047455160070ULL

-- Quality stat values (reference/cyberpunk/managers/rpgManager.script:722,
-- RPGManager.GetItemQuality(Float)): 0 Common .. 4 Legendary.
local QUALITY_LEGENDARY = 4
local QUALITY_NAMES = { [0] = "Common", "Uncommon", "Rare", "Epic", "Legendary" }

local function log(line)
    print(line)          -- CET console
    spdlog.info(line)    -- StashCheck.log in this mod's folder
end

local function round(x)
    return math.floor(x + 0.5)
end

-- Localized display name for an item record, falling back to the record path.
-- Item_Record.DisplayName() is a LocKey (reference/core/data/tweakDB.script);
-- Game.GetLocalizedTextByKey is CET's wrapper for the localization system.
local nameCache = {}   -- record path -> display name; names never change in a session
local function displayName(tdbid, record)
    local cached = nameCache[record]
    if cached then return cached end
    local ok, name = pcall(function()
        local rec = TweakDBInterface.GetItemRecord(tdbid)
        return rec and Game.GetLocalizedTextByKey(rec:DisplayName()) or nil
    end)
    if not (ok and name and name ~= "") then name = record end
    nameCache[record] = name
    return name
end

-- Facts we need about one gameItemData, as plain Lua values.
local function inspect(item)
    local id = item:GetID()
    local tdbid = ItemID.GetTDBID(id)
    local record = TDBID.ToStringDEBUG(tdbid)                 -- e.g. Items.Preset_Chao_Neon
    local info = {
        record  = record,
        name    = displayName(tdbid, record),                  -- e.g. Kanabo
        quality = round(item:GetStatValueByType(gamedataStatType.Quality)),
        plus    = round(item:GetStatValueByType(gamedataStatType.IsItemPlus)),
        iconic  = RPGManager.IsItemIconic(item),
        type    = tostring(item:GetItemType()),
        kind    = nil,                                         -- "weapon" | "clothing" | nil
    }
    if RPGManager.IsItemWeapon(id) then
        info.kind = "weapon"
    elseif RPGManager.IsItemClothing(id) then
        info.kind = "clothing"
    end
    return info
end

-- Things the player can never sell or stash; keep them out of every list.
local function isIgnored(info)
    if info.type:find("Wea_Fists", 1, true) then return true end
    if info.record:find("_Cutscene", 1, true) then return true end
    return false
end

-- Human-readable tier: "Legendary++", "Rare+", "Common".
local function tierText(info)
    local name = QUALITY_NAMES[info.quality] or ("Q" .. tostring(info.quality))
    return name .. string.rep("+", info.plus)
end

-- Returns a list of `inspect` results for every weapon/clothing item `owner`
-- holds, plus the raw item count.
local function collect(owner, label)
    local ok, items = Game.GetTransactionSystem():GetItemList(owner)
    if not ok or not items then
        log(string.format("[StashCheck] GetItemList failed for %s.", label))
        return nil, 0
    end
    local out = {}
    for _, item in ipairs(items) do
        local info = inspect(item)
        if info.kind and not isIgnored(info) then
            table.insert(out, info)
        end
    end
    return out, #items
end

function StashCheck.GetStash()
    local stash = Game.FindEntityByID(entEntityID.new({ hash = STASH_ENTITY_HASH }))
    if not stash then
        log("[StashCheck] Stash entity not found (FindEntityByID returned nil).")
    end
    return stash
end

---------------------------------------------------------------------------
-- Step 3: match key and report
---------------------------------------------------------------------------

-- Weapon key: the record alone, because we only count stash copies that are
-- already Tier 5++. Clothing key: the record alone.
local function stashCounts(stashItems)
    local counts = { weapon = {}, clothing = {} }
    for _, info in ipairs(stashItems) do
        if info.kind == "clothing" then
            counts.clothing[info.record] = (counts.clothing[info.record] or 0) + 1
        elseif info.kind == "weapon"
            and info.quality >= QUALITY_LEGENDARY and info.plus >= 2 then
            counts.weapon[info.record] = (counts.weapon[info.record] or 0) + 1
        end
    end
    return counts
end

-- Builds the report as data so step 4 (overlay window) can draw it.
-- Returns nil on failure, else:
--   { weapons = { {info=..., stashed=n}, ... }, clothing = { ... },
--     backpackTotal = n, stashTotal = n }
function StashCheck.BuildReport()
    local player = Game.GetPlayer()
    if not player then
        log("[StashCheck] No player yet. Load a save first.")
        return nil
    end
    local stash = StashCheck.GetStash()
    if not stash then return nil end

    local backpack, backpackTotal = collect(player, "backpack")
    local stashItems, stashTotal = collect(stash, "stash")
    if not backpack or not stashItems then return nil end

    local counts = stashCounts(stashItems)
    local report = { weapons = {}, clothing = {},
                     backpackTotal = backpackTotal, stashTotal = stashTotal }

    for _, info in ipairs(backpack) do
        local n = counts[info.kind][info.record]
        if n then
            local bucket = (info.kind == "weapon") and report.weapons or report.clothing
            table.insert(bucket, { info = info, stashed = n })
        end
    end

    local byRecord = function(a, b) return a.info.record < b.info.record end
    table.sort(report.weapons, byRecord)
    table.sort(report.clothing, byRecord)
    return report
end

function StashCheck.Report()
    local report = StashCheck.BuildReport()
    if not report then return end

    log(string.format("[StashCheck] Backpack %d items, stash %d items.",
        report.backpackTotal, report.stashTotal))

    log(string.format("[StashCheck] --- Weapons already stashed at Legendary++ (%d) ---", #report.weapons))
    for _, row in ipairs(report.weapons) do
        log(string.format("  %-50s  backpack %-12s  iconic=%-5s  stash copies=%d",
            row.info.record, tierText(row.info), tostring(row.info.iconic), row.stashed))
    end

    log(string.format("[StashCheck] --- Clothing already stashed (%d) ---", #report.clothing))
    for _, row in ipairs(report.clothing) do
        log(string.format("  %-50s  backpack %-12s  stash copies=%d",
            row.info.record, tierText(row.info), row.stashed))
    end
end

---------------------------------------------------------------------------
-- Steps 1-2: raw dumps (kept for debugging)
---------------------------------------------------------------------------

local function dumpInventory(owner, label)
    local items, total = collect(owner, label)
    if not items then return end
    local weapons, clothing = {}, {}
    for _, info in ipairs(items) do
        local line = string.format("%-60s | type=%-28s | %-12s | iconic=%s",
            info.record, info.type, tierText(info), tostring(info.iconic))
        table.insert(info.kind == "weapon" and weapons or clothing, line)
    end
    table.sort(weapons)
    table.sort(clothing)
    log(string.format("[StashCheck] %s: %d items total", label, total))
    log(string.format("[StashCheck] --- Weapons (%d) ---", #weapons))
    for _, line in ipairs(weapons) do log(line) end
    log(string.format("[StashCheck] --- Clothing (%d) ---", #clothing))
    for _, line in ipairs(clothing) do log(line) end
end

function StashCheck.DumpBackpack()
    local player = Game.GetPlayer()
    if not player then
        log("[StashCheck] No player yet. Load a save first.")
        return
    end
    dumpInventory(player, "Backpack")
end

function StashCheck.DumpStash()
    if not Game.GetPlayer() then
        log("[StashCheck] No player yet. Load a save first.")
        return
    end
    local stash = StashCheck.GetStash()
    if not stash then return end
    dumpInventory(stash, "Stash")
end

---------------------------------------------------------------------------
-- Step 4: overlay window
---------------------------------------------------------------------------

local ui = {
    visible = false,      -- toggled by hotkey, independent of the CET overlay
    overlayOpen = false,  -- the window is also shown while the CET overlay is open
    initialized = false,  -- set in onInit; no game calls before then
    dirty = false,        -- a refresh is wanted; done on the next onUpdate tick
    report = nil,
    error = nil,
    refreshedAt = nil,
}

-- Only mark the report stale. The real work happens in onUpdate, on the game
-- thread and never during a mod reload (onOverlayOpen can fire mid-reload).
local function refresh()
    ui.dirty = true
end

local function doRefresh()
    ui.dirty = false
    if not Game.GetPlayer() then
        ui.report = nil
        ui.error = "No player loaded."
        return
    end
    local ok, result = pcall(StashCheck.BuildReport)
    if ok then
        ui.report = result
        if result == nil then
            ui.error = "Could not read inventories (see console)."
        else
            ui.error = nil
        end
    else
        ui.report = nil
        ui.error = tostring(result)
        log("[StashCheck] refresh failed: " .. ui.error)
    end
    local okDate, stamp = pcall(os.date, "%H:%M:%S")
    ui.refreshedAt = okDate and stamp or "?"
end

function StashCheck.ToggleWindow()
    ui.visible = not ui.visible
    if ui.visible then refresh() end
end

-- Column x offsets in pixels. Plain Text + SameLine(offset) is the layout
-- every CET mod on this install uses; ImGui.Columns was untested and is the
-- prime suspect for the crash on 2026-12-24.
local COL_TIER, COL_COPIES, COL_ICONIC = 300, 420, 500
local NAME_ROOM = COL_TIER - 20   -- pixels available for the item name

-- Cuts `text` to fit `room` pixels, ending in "..." when shortened.
local function fitText(text, room)
    if ImGui.CalcTextSize(text) <= room then return text end
    local cut = text
    while #cut > 1 do
        cut = cut:sub(1, -2)
        if ImGui.CalcTextSize(cut .. "...") <= room then return cut .. "..." end
    end
    return "..."
end

local function drawRows(rows, showIconic)
    ImGui.TextDisabled("Item")
    ImGui.SameLine(COL_TIER);   ImGui.TextDisabled("In backpack")
    ImGui.SameLine(COL_COPIES); ImGui.TextDisabled("Copies")
    if showIconic then
        ImGui.SameLine(COL_ICONIC); ImGui.TextDisabled("Iconic")
    end
    ImGui.Separator()
    for _, row in ipairs(rows) do
        ImGui.Text(fitText(row.info.name, NAME_ROOM))
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip(row.info.name .. "\n" .. row.info.record)
        end
        ImGui.SameLine(COL_TIER);   ImGui.Text(tierText(row.info))
        ImGui.SameLine(COL_COPIES); ImGui.Text(tostring(row.stashed))
        if showIconic and row.info.iconic then
            ImGui.SameLine(COL_ICONIC); ImGui.Text("yes")
        end
    end
end

local function drawWindow()
    ImGui.SetNextWindowSize(620, 460, ImGuiCond.FirstUseEver)
    if ImGui.Begin("StashCheck") then
        if ImGui.Button("Refresh") then refresh() end
        ImGui.SameLine()
        if ui.refreshedAt then
            ImGui.TextDisabled("refreshed " .. ui.refreshedAt)
        end

        if ui.error then
            ImGui.TextColored(1, 0.4, 0.4, 1, ui.error)
        elseif ui.report then
            local r = ui.report
            ImGui.TextDisabled(string.format("Backpack %d items, stash %d items",
                r.backpackTotal, r.stashTotal))
            ImGui.Spacing()

            ImGui.TextColored(1, 0.85, 0.3, 1,
                string.format("Weapons already stashed at Legendary++ (%d)", #r.weapons))
            if #r.weapons == 0 then
                ImGui.TextDisabled("none")
            else
                drawRows(r.weapons, true)
            end
            ImGui.Spacing()

            ImGui.TextColored(1, 0.85, 0.3, 1,
                string.format("Clothing already stashed (%d)", #r.clothing))
            if #r.clothing == 0 then
                ImGui.TextDisabled("none")
            else
                drawRows(r.clothing, false)
            end
        else
            ImGui.TextDisabled("Press Refresh.")
        end
    end
    ImGui.End()
end

registerForEvent("onOverlayOpen", function()
    ui.overlayOpen = true
    refresh()
end)

registerForEvent("onOverlayClose", function()
    ui.overlayOpen = false
end)

---------------------------------------------------------------------------
-- Bridge to the redscript half (r6\scripts\StashCheck\StashCheck.reds).
-- Vanilla redscript cannot build an EntityID from a hash, but CET can, so
-- CET hands the persistent stash entity to StashCheckSystem. The system
-- keeps a weak ref; if it ever goes null we register again.
---------------------------------------------------------------------------

local bridge = { sinceCheck = 0, failures = 0 }
local BRIDGE_INTERVAL = 2.0   -- seconds between checks
local BRIDGE_MAX_FAILURES = 5 -- stop logging after this many consecutive failures

local function bridgeTick(dt)
    bridge.sinceCheck = bridge.sinceCheck + (dt or 0)
    if bridge.sinceCheck < BRIDGE_INTERVAL then return end
    bridge.sinceCheck = 0
    if not Game.GetPlayer() then return end

    local ok, err = pcall(function()
        local system = Game.GetScriptableSystemsContainer():Get("StashCheck.StashCheckSystem")
        if not system then
            error("StashCheck.StashCheckSystem not found (redscript half not compiled?)")
        end
        if system:HasStash() then return end
        local stash = Game.FindEntityByID(entEntityID.new({ hash = STASH_ENTITY_HASH }))
        if stash then
            system:RegisterStash(stash)
            log("[StashCheck] registered stash entity with StashCheckSystem")
        end
    end)
    if ok then
        bridge.failures = 0
    else
        bridge.failures = bridge.failures + 1
        if bridge.failures <= BRIDGE_MAX_FAILURES then
            log("[StashCheck] bridge: " .. tostring(err))
        end
    end
end

registerForEvent("onUpdate", function(dt)
    if not ui.initialized then return end
    bridgeTick(dt)
    if ui.dirty and (ui.visible or ui.overlayOpen) then
        doRefresh()
    end
end)

registerForEvent("onDraw", function()
    if ui.initialized and (ui.visible or ui.overlayOpen) then
        drawWindow()
    end
end)

---------------------------------------------------------------------------

registerForEvent("onInit", function()
    ui.initialized = true
    log("[StashCheck] loaded")
end)

registerForEvent("onShutdown", function()
    ui.initialized = false
    ui.dirty = false
end)

registerHotkey("stashcheck_toggle_window", "Toggle the StashCheck window", function()
    StashCheck.ToggleWindow()
end)

registerHotkey("stashcheck_report", "Report backpack items already stashed", function()
    StashCheck.Report()
end)

registerHotkey("stashcheck_dump_backpack", "Dump backpack to console/log", function()
    StashCheck.DumpBackpack()
end)

registerHotkey("stashcheck_dump_stash", "Dump stash to console/log", function()
    StashCheck.DumpStash()
end)

return StashCheck
