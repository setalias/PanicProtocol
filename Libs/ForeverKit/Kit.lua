-- ForeverKit: small shared pieces for setalias's WoW: Forever addons (BagsNasty, PackYerBags).
-- Each addon ships its own copy in Libs/ForeverKit. LibStub keeps only the newest copy: an
-- older or equal copy loaded later skips every file, a newer one replaces the functions.
--
-- This file: secret-value guards, text helpers, money, events, the log and saved window spots.
-- Nothing here reads the game at file scope.

local MAJOR, MINOR = "ForeverKit-1", 4 -- raise on every kit change, so the newest copy wins

local ADDON, ns = ...
local Kit = LibStub:NewLibrary(MAJOR, MINOR)
-- The other kit files load only when this copy is the one in use.
ns.ForeverKitLoading = Kit
if not Kit then
	return
end

Kit.MINOR = MINOR
-- Where the kit's own textures live, in whichever addon's folder this copy came from.
Kit.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Libs\\ForeverKit\\media\\"

-- -------------------------------------------------------------------- secret values

-- True when the client handed over a "secret" value, which may not be compared or used in
-- arithmetic. Every secret value is treated as unknown.
function Kit.IsSecret(value)
	return type(issecretvalue) == "function" and issecretvalue(value) == true
end

-- The value, or nil when it is secret.
function Kit.Known(value)
	if Kit.IsSecret(value) then
		return nil
	end
	return value
end

-- A known number, or nil.
function Kit.Number(value)
	value = Kit.Known(value)
	if type(value) == "number" then
		return value
	end
	return nil
end

-- A known, non-empty string, or nil.
function Kit.String(value)
	value = Kit.Known(value)
	if type(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

-- -------------------------------------------------------------------- text

-- Escape "|" so text typed by a player or read from the game is shown as typed.
function Kit.EscapeText(text)
	return (tostring(text):gsub("|", "||"))
end

-- Text with the game's color codes taken out ("|cffff0000Red|r" -> "Red").
function Kit.StripColors(text)
	return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", ""))
end

-- Plain text for a log: links become their [name], colors and icons go.
function Kit.PlainText(text)
	text = tostring(text):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
	return Kit.StripColors(text)
end

-- True while the player is in combat.
function Kit.InCombat()
	return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

-- Seconds since the client started, or 0 where the game will not say.
function Kit.Now()
	return type(GetTime) == "function" and GetTime() or 0
end

-- An addon's version from its TOC, or "dev" in an unpackaged copy.
function Kit.Version(addon)
	local version
	local A = C_AddOns
	if type(A) == "table" and type(A.GetAddOnMetadata) == "function" then
		local ok, v = pcall(A.GetAddOnMetadata, addon, "Version")
		version = ok and Kit.String(v) or nil
	end
	if not version or version:sub(1, 1) == "@" then
		return "dev"
	end
	return version
end

-- -------------------------------------------------------------------- money

-- "1g 2s 3c", "2s 3c" or "3c". "?" for anything but a number.
function Kit.MoneyText(copper)
	if type(copper) ~= "number" then
		return "?"
	end
	local g = math.floor(copper / 10000)
	local s = math.floor(copper / 100) % 100
	local c = copper % 100
	if g > 0 then
		return ("%dg %ds %dc"):format(g, s, c)
	elseif s > 0 then
		return ("%ds %dc"):format(s, c)
	end
	return ("%dc"):format(c)
end

-- Money with the game's coin icons where the client offers them, else Kit.MoneyText.
function Kit.Money(copper)
	local C = C_CurrencyInfo
	local fn = (type(C) == "table" and C.GetCoinTextureString) or GetCoinTextureString
	if type(fn) == "function" and type(copper) == "number" then
		local ok, text = pcall(fn, copper)
		if ok and type(text) == "string" and text ~= "" then
			return text
		end
	end
	return Kit.MoneyText(copper)
end

-- -------------------------------------------------------------------- events

-- A private event hub: returns On(event, handler). Several handlers may listen to one event;
-- each runs under pcall, and onError(event .. ": " .. message) hears about a failure.
function Kit.NewEvents(onError)
	local frame = CreateFrame("Frame")
	local handlers = {}
	frame:SetScript("OnEvent", function(_, event, ...)
		for _, handler in ipairs(handlers[event] or {}) do
			local ok, err = pcall(handler, event, ...)
			if not ok and onError then
				onError(event .. ": " .. tostring(err))
			end
		end
	end)
	return function(event, handler)
		if not handlers[event] then
			handlers[event] = {}
			frame:RegisterEvent(event)
		end
		table.insert(handlers[event], handler)
	end
end

-- -------------------------------------------------------------------- the log

Kit.LOG_MAX = 500

-- Adds a line to db.log, newest last, at most Kit.LOG_MAX lines. The same line twice in a row
-- is kept once. Swaps, sales and errors go here instead of chat.
function Kit.Log(db, message)
	if type(db) ~= "table" then
		return
	end
	local text = Kit.PlainText(message)
	if db.logLast == text then
		return
	end
	db.logLast = text
	local log = type(db.log) == "table" and db.log or {}
	db.log = log
	local stamp = type(date) == "function" and date("%Y-%m-%d %H:%M:%S") or "?"
	log[#log + 1] = stamp .. "  " .. text
	while #log > Kit.LOG_MAX do
		table.remove(log, 1)
	end
end

-- -------------------------------------------------------------------- window spots

-- Saves where a window sits as db[key] = { point, relativePoint, x, y }.
function Kit.SavePoint(db, frame, key)
	local point, _, relativePoint, x, y = frame:GetPoint(1)
	if point and type(db) == "table" then
		db[key] = { point, relativePoint, x, y }
	end
end

-- Puts a window back where Kit.SavePoint left it. Returns true when there was a saved spot.
function Kit.RestorePoint(db, frame, key)
	local p = type(db) == "table" and db[key]
	if type(p) ~= "table" or not p[1] then
		return false
	end
	frame:ClearAllPoints()
	frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	return true
end
