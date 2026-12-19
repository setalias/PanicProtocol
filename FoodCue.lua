-- PanicProtocol: food buff popup for healers (asked 2026-12-16: "tell me when my healing food is
-- gone, same way we monitor shields"). When Well Fed is gone, a food icon pops up between fights
-- (you cannot eat in a fight, and buffs are hidden from addons there). Click it to eat the food
-- you ate last, while you still carry it. Only as Restoration, only in a group. Not in cities
-- or inns unless asked. Movable with Unlock (drag "food").
--
-- The food you ate is learned, not guessed: the last item you used before Well Fed came on.
-- The click is a secure item button, set up out of combat only.
local _, ns = ...
local L = ns.L

local FoodCue = {}
ns.FoodCue = FoodCue

local SIZE = 39 -- like the weapon, totem and tracking popups
local DEFAULT_SPOT = { "CENTER", "CENTER", 48, 200 } -- right of the tracking popup
local FALLBACK_ICON = 133943 -- a meal
local WELL_FED_IDS = { 19705, 1249927 } -- classic Well Fed, and the one a player's probe showed
-- Buffs that outdo your food's Spirit: while one is on you, no popup (asked 2026-12-16, with
-- Divine Spirit up: "if a more powerful spell is active than my drink then don't bring up the popup").
local STRONGER = { 14752, 14818, 14819, 27841, 25312, 27681, 32999 } -- Divine Spirit, Prayer of Spirit
-- The game itself said no ("A more powerful spell is already active") when you ate: no popup for
-- this long (2026-12-17). Short: the blocking buff can end seconds later (it did).
local BOUNCED_QUIET = 30
local bouncedUntil = -1
FoodCue.STRONGER = STRONGER
local LEARN_WINDOW = 45 -- seconds from using an item to Well Fed (eating takes up to 30)

local icon, click
local mode = "live" -- live, test (preview), unlocked
local graceUntil = 0
local wasFed = nil -- last readable answer, to learn the food when Well Fed comes on
local lastUse = { id = nil, at = -100 }

local function Locked()
	return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- The names Well Fed goes by in this client's language.
local names
local function WellFedNames()
	if names then
		return names
	end
	names = { ["Well Fed"] = true }
	for _, id in ipairs(WELL_FED_IDS) do
		local ok, name = ns.Try(C_Spell and C_Spell.GetSpellName, id)
		if ok and type(name) == "string" and not ns.IsSecret(name) then
			names[name] = true
		end
	end
	return names
end

-- True when Well Fed is on you, false when it is readably not, nil when the game hides it.
function FoodCue.Fed()
	local UA = _G.C_UnitAuras
	if ns.InCombat() or not (UA and type(UA.GetAuraDataByIndex) == "function") then
		return nil
	end
	local wanted = WellFedNames()
	for i = 1, 40 do
		local ok, aura = pcall(UA.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok or ns.IsSecret(aura) then
			return nil
		end
		if type(aura) ~= "table" then
			return false
		end
		local name = aura.name
		if not ns.IsSecret(name) and wanted[name] then
			return true
		end
	end
	return false
end

-- True when a buff that outdoes your food is on you (out of combat, readable).
function FoodCue.Covered()
	local UA = _G.C_UnitAuras
	if ns.InCombat() or not (UA and type(UA.GetPlayerAuraBySpellID) == "function") then
		return false
	end
	if ns.Now() < bouncedUntil then
		return true
	end
	for _, id in ipairs(STRONGER) do
		local ok, aura = pcall(UA.GetPlayerAuraBySpellID, id)
		if ok and aura ~= nil and not ns.IsSecret(aura) then
			return true
		end
	end
	-- Same buffs by name, for ranks whose IDs differ on this server.
	if type(UA.GetAuraDataByIndex) == "function" then
		local wanted = {}
		for _, id in ipairs(STRONGER) do
			local ok, name = ns.Try(C_Spell and C_Spell.GetSpellName, id)
			if ok and type(name) == "string" and not ns.IsSecret(name) then
				wanted[name] = true
			end
		end
		for i = 1, 40 do
			local ok, aura = pcall(UA.GetAuraDataByIndex, "player", i, "HELPFUL")
			if not ok or type(aura) ~= "table" or ns.IsSecret(aura) then
				break
			end
			local name = aura.name
			if not ns.IsSecret(name) and wanted[name] then
				return true
			end
		end
	end
	return false
end

-- The game refused your food because a stronger buff is on you: quiet for a while.
function FoodCue.Bounced(message)
	local text = _G.SPELL_FAILED_AURA_BOUNCED or "A more powerful spell is already active"
	if type(message) ~= "string" or ns.IsSecret(message) or message ~= text then
		return false
	end
	if FoodCue.want or (ns.Now() - lastUse.at < 5) or ns.Now() - (FoodCue.clickedAt or -100) < 5 then
		bouncedUntil = ns.Now() + BOUNCED_QUIET
		ns.Log("Food popup: the game said a stronger buff is on you; quiet for 30 seconds")
		FoodCue.Refresh()
		return true
	end
	return false
end

-- True when an item is a drink (its use spell is "Drink"), not a food. A drink used right
-- before Well Fed came on was taken for the food once (asked 2026-12-16: "that's mana not food").
local DRINK_SPELLS = { 430, 431, 432, 1133, 1135, 1137, 22734, 24355, 25696, 26475 }
local drinkNames
function FoodCue.IsDrink(id)
	if type(id) ~= "number" then
		return false
	end
	if not drinkNames then
		drinkNames = { Drink = true }
		for _, sid in ipairs(DRINK_SPELLS) do
			local ok, name = ns.Try(C_Spell and C_Spell.GetSpellName, sid)
			if ok and type(name) == "string" and not ns.IsSecret(name) then
				drinkNames[name] = true
			end
		end
	end
	local ok, name, spellID = ns.Try(C_Item and C_Item.GetItemSpell, id)
	if not ok or ns.IsSecret(name) then
		return false
	end
	for _, sid in ipairs(DRINK_SPELLS) do
		if spellID == sid then
			return true
		end
	end
	return type(name) == "string" and drinkNames[name] == true
end

-- Eating and drinking buffs that keep your food out ("A more powerful spell is already active"
-- when you drink your tea while drinking water, asked 2026-12-19: "this needs to go away").
local EAT_SPELLS = { 433, 434, 435, 1127, 1129, 1131, 2639, 18233, 18234, 24005, 25700, 25886 } -- Food
local MEAL_NAMES = { Food = true, Refreshment = true }
local mealNames
local function MealNames()
	if not mealNames then
		mealNames = {}
		for name in pairs(MEAL_NAMES) do
			mealNames[name] = true
		end
		FoodCue.IsDrink(0) -- (fills drinkNames)
		for name in pairs(drinkNames) do
			mealNames[name] = true
		end
		for _, sid in ipairs(EAT_SPELLS) do
			local ok, name = ns.Try(C_Spell and C_Spell.GetSpellName, sid)
			if ok and type(name) == "string" and not ns.IsSecret(name) then
				mealNames[name] = true
			end
		end
	end
	return mealNames
end

-- The eating or drinking buffs on you right now that are not your food's own (out of combat,
-- readable), as a list of names. Clicking the popup cancels them first, so your food goes on.
function FoodCue.Eating(id)
	local UA = _G.C_UnitAuras
	local found = {}
	if ns.InCombat() or not (UA and type(UA.GetAuraDataByIndex) == "function") then
		return found
	end
	local own
	if type(id) == "number" then
		local ok, name = ns.Try(C_Item and C_Item.GetItemSpell, id)
		own = ok and not ns.IsSecret(name) and name or nil
	end
	local wanted = MealNames()
	for i = 1, 40 do
		local ok, aura = pcall(UA.GetAuraDataByIndex, "player", i, "HELPFUL")
		if not ok or type(aura) ~= "table" or ns.IsSecret(aura) then
			break
		end
		local name = aura.name
		if type(name) == "string" and not ns.IsSecret(name) and wanted[name] and name ~= own then
			found[#found + 1] = name
		end
	end
	return found
end

-- The remembered food, when you still carry some: item ID, or nil.
function FoodCue.Item()
	local id = ns.db.food.item
	if type(id) ~= "number" then
		return nil
	end
	if FoodCue.IsDrink(id) then
		ns.db.food.item = nil -- learned by mistake: forget it
		return nil
	end
	local count = C_Item and C_Item.GetItemCount or _G.GetItemCount
	local ok, n = ns.Try(count, id)
	return ok and type(n) == "number" and not ns.IsSecret(n) and n > 0 and id or nil
end

-- True when the popup may show at all (not counting whether you are fed).
local function Allowed()
	local db = ns.db.food
	if not (ns.db.enabled and db.enabled and ns.Spec.Resto()) or ns.InCombat() or Locked() then
		return false
	end
	if ns.Now() < graceUntil then
		return false
	end
	local okD, dead = ns.Try(UnitIsDeadOrGhost, "player")
	local okT, taxi = ns.Try(UnitOnTaxi, "player")
	if (okD and dead == true) or (okT and taxi == true) then
		return false
	end
	-- Only in a group unless asked (asked 2026-12-16): solo, food can wait.
	if db.groupOnly ~= false then
		local okG, grouped = ns.Try(_G.IsInGroup)
		if okG and grouped ~= true then
			return false
		end
	end
	if not db.resting then
		local okR, resting = ns.Try(_G.IsResting)
		if okR and resting == true then
			return false
		end
	end
	return true
end

-- Builds the popup and its click button once.
function FoodCue.Build()
	if icon or not ns.db then
		return
	end
	icon = ns.NewIcon("PanicProtocolFood", SIZE)
	icon.noGCD = true
	click = CreateFrame("Button", "PanicProtocolFoodClick", UIParent, "SecureActionButtonTemplate")
	click:RegisterForClicks("AnyUp", "AnyDown")
	click:SetFrameStrata("HIGH")
	click:SetFrameLevel(icon.frame:GetFrameLevel() + 20)
	local hl = click:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.9, 0.7, 0.12)
	click:SetScript("OnEnter", function(self)
		local tip = _G.GameTooltip
		if not (tip and ns.db.tooltips ~= false) then
			return
		end
		tip:SetOwner(self, "ANCHOR_RIGHT")
		tip:SetText(L["Well Fed is gone"], 1, 0.82, 0)
		local id = FoodCue.Item()
		local ok, name = ns.Try(C_Item and C_Item.GetItemNameByID, id)
		if id and ok and type(name) == "string" then
			tip:AddLine(L["Click to eat %s."]:format(name), 1, 1, 1, true)
		end
		tip:AddLine(L["Right click: dismiss."], 0.7, 0.7, 0.7, true)
		tip:Show()
	end)
	click:SetScript("OnLeave", ns.HideTip)
	-- Right click dismisses it (asked 2026-12-17); it casts nothing (unknown type).
	click:SetAttribute("type2", "panicdismiss")
	click:HookScript("PostClick", function(_, button, down)
		if button == "RightButton" then
			if not down then
				FoodCue.Dismiss()
			end
			return
		end
		FoodCue.clickedAt = ns.Now()
	end)
	click:Hide()
	FoodCue.Place()
	local since = 0
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, dt)
		since = since + (dt or 0)
		if since >= 0.5 then
			since = 0
			local ok, err = pcall(FoodCue.Refresh)
			if not ok then
				ns.Log("Error in food popup: " .. tostring(err))
			end
		end
	end)
end

-- Puts it at its saved spot and size.
function FoodCue.Place()
	if not icon then
		return
	end
	local f = icon.frame
	f:SetScale(ns.Scale and ns.Scale("food") or 1)
	if not ns.Kit.RestorePoint(ns.db.food, f, "point") then
		f:ClearAllPoints()
		f:SetPoint(DEFAULT_SPOT[1], UIParent, DEFAULT_SPOT[2], DEFAULT_SPOT[3], DEFAULT_SPOT[4])
	end
	FoodCue.Sync()
end

-- Puts the click button over the popup (out of combat only), set to eat the remembered food.
function FoodCue.Sync()
	if not click or Locked() then
		return
	end
	local f = icon.frame
	local x, y = f:GetCenter()
	local id = FoodCue.Item()
	if mode ~= "live" or not FoodCue.want or not f:IsShown() or not x then
		click:Hide()
		return
	end
	local k = (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
	click:ClearAllPoints()
	click:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * k, y * k)
	click:SetSize(SIZE * k, SIZE * k)
	-- Drinking water (or eating) when you click: stop that first, then eat, or the game says
	-- "A more powerful spell is already active".
	local eating = id and FoodCue.Eating(id) or {}
	local macro = nil
	if #eating > 0 then
		local lines = {}
		for _, name in ipairs(eating) do
			lines[#lines + 1] = "/cancelaura " .. name
		end
		lines[#lines + 1] = "/use item:" .. id
		macro = table.concat(lines, "\n")
	end
	if click:GetAttribute("macrotext") ~= macro then
		click:SetAttribute("macrotext", macro)
	end
	click:SetAttribute("type", macro and "macro" or (id and "item") or nil)
	click:SetAttribute("item", id and ("item:" .. id) or nil)
	click:Show() -- (also without a food: the tooltip says what is missing)
end

-- The icon to show: your food's own icon, else a meal.
local function Art()
	local id = FoodCue.Item() and ns.db.food.item
	local ok, tex = ns.Try(C_Item and C_Item.GetItemIconByID, id)
	return id and ok and tex and not ns.IsSecret(tex) and tex or FALLBACK_ICON
end

-- Right click: quiet until you are fed again, or DISMISS_FOR seconds pass.
local DISMISS_FOR = 30 * 60
function FoodCue.Dismiss()
	FoodCue.dismissedUntil = ns.Now() + DISMISS_FOR
	ns.HideTip()
	FoodCue.Refresh()
	if icon then
		icon:HideNow() -- (at once, no fade: you asked)
	end
end

-- Redraws: shows the popup when Well Fed is gone, hides it otherwise.
function FoodCue.Refresh()
	if not icon then
		return
	end
	local want = false
	if mode ~= "live" then
		want = true
	elseif Allowed() then
		local fed = FoodCue.Fed()
		if fed == true and wasFed == false and lastUse.id and ns.Now() - lastUse.at < LEARN_WINDOW
			and not FoodCue.IsDrink(lastUse.id) then
			ns.db.food.item = lastUse.id -- the food you just ate
			lastUse.id = nil
		end
		if fed ~= nil then
			wasFed = fed
		end
		if fed == true or (FoodCue.dismissedUntil and ns.Now() >= FoodCue.dismissedUntil) then
			FoodCue.dismissedUntil = nil
		end
		want = fed == false and not FoodCue.Covered() and not FoodCue.dismissedUntil
	end
	FoodCue.want = want or nil
	if want then
		icon:SetIcon(Art())
		icon:SetLabel(mode == "unlocked" and L["food"] or nil)
		icon:Glow(mode ~= "unlocked")
		icon:Appear()
	elseif icon:IsShown() then
		if ns.InCombat() or Locked() then
			icon:HideNow()
		else
			icon:Vanish()
		end
	end
	FoodCue.Sync()
end

-- Unlocked (true): shows it with a label so you can drag it. Only as Restoration.
function FoodCue.SetUnlocked(unlocked)
	FoodCue.Build()
	if not icon then
		return
	end
	unlocked = unlocked and ns.Spec.Resto() and true or false
	mode = unlocked and "unlocked" or (mode == "unlocked" and "live" or mode)
	icon:SetMovable(unlocked, function(f)
		ns.Kit.SavePoint(ns.db.food, f, "point")
		FoodCue.Sync()
	end)
	FoodCue.Refresh()
end

-- A preview (true) or back to live (false/nil). Returns true while the preview is up.
function FoodCue.Preview(on)
	FoodCue.Build()
	if not icon then
		return false
	end
	if on then
		mode = "test"
	elseif mode == "test" then
		mode = "live"
	end
	FoodCue.Refresh()
	return mode == "test"
end

-- Back to the default spot.
function FoodCue.Reset()
	ns.db.food.point = nil
	FoodCue.Place()
end

-- Remembers an item you used out of combat (post-hooks only: nothing of ours runs before the
-- game's own code).
local function Used(id)
	if type(id) == "number" and not ns.IsSecret(id) and not ns.InCombat() and not FoodCue.IsDrink(id) then
		lastUse.id, lastUse.at = id, ns.Now()
	end
end
FoodCue.Used = Used -- (tests)

ns.OnReady(function()
	FoodCue.Build()
	local CC = _G.C_Container
	if CC and type(CC.UseContainerItem) == "function" then
		pcall(hooksecurefunc, CC, "UseContainerItem", function(bag, slot)
			local ok, id = ns.Try(CC.GetContainerItemID, bag, slot)
			if ok then
				Used(id)
			end
		end)
	end
	if type(_G.UseAction) == "function" then
		pcall(hooksecurefunc, "UseAction", function(slot)
			local ok, kind, id = ns.Try(_G.GetActionInfo, slot)
			if ok and kind == "item" then
				Used(id)
			end
		end)
	end
end)

ns.On("UI_ERROR_MESSAGE", function(_, _, message)
	FoodCue.Bounced(message)
end)

ns.On("PLAYER_ENTERING_WORLD", function()
	graceUntil = ns.Now() + 3
	if icon then
		FoodCue.Refresh()
	end
end)

-- A fight starts: down at once, before the game locks the click button.
ns.On("PLAYER_REGEN_DISABLED", function()
	if mode == "test" then
		mode = "live"
	end
	FoodCue.want = nil
	if icon then
		icon:HideNow()
	end
	if click then
		click:Hide()
	end
end)

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_UNGHOST", "PLAYER_ALIVE", "PLAYER_UPDATE_RESTING" }) do
	ns.On(event, function()
		if icon then
			FoodCue.Refresh()
		end
	end)
end
