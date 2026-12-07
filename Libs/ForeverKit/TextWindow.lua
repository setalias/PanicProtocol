-- ForeverKit text window: a movable window with a copyable, scrollable edit box. The text is
-- selected when shown, so Ctrl+C copies it at once; Ctrl+A selects it again and Escape closes
-- it. Built on first use from templates Blizzard's own Forever UI uses (ButtonFrameTemplate,
-- UIPanelScrollFrameTemplate).
--
--   local W = Kit.NewTextWindow("MyAddonTextWindow")
--   W:Show(title, text)  W:Hide()  W:IsShown()

local _, ns = ...
local Kit = ns.ForeverKitLoading
if not Kit then
	return
end

local WIDTH, HEIGHT = 640, 460

local TextWindow = Kit.TextWindow or {}
Kit.TextWindow = TextWindow
TextWindow.__index = TextWindow

-- Creates the window: a movable frame with a scrolling, selectable edit box.
function TextWindow:Build()
	local name = self.name
	local frame = CreateFrame("Frame", name, UIParent, "ButtonFrameTemplate")
	self.frame = frame
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings window (DIALOG), whose frames sit at high levels
	frame:SetToplevel(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetClampedToScreen(true)
	frame:Hide()
	table.insert(UISpecialFrames, name)
	if type(ButtonFrameTemplate_HidePortrait) == "function" then
		pcall(ButtonFrameTemplate_HidePortrait, frame)
	end

	local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", 14, -32)
	hint:SetText("Ctrl+C copies the selected text. Ctrl+A selects all. Escape closes.")
	frame.hint = hint

	local scroll = CreateFrame("ScrollFrame", name .. "Scroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 14, -52)
	scroll:SetPoint("BOTTOMRIGHT", -34, 14)
	frame.scroll = scroll

	local box = CreateFrame("EditBox", name .. "Text", scroll)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject("ChatFontNormal")
	box:SetWidth(WIDTH - 60)
	box:SetMaxLetters(0)
	box:SetScript("OnEscapePressed", function()
		frame:Hide()
	end)
	box:SetScript("OnKeyDown", function(b, key)
		if key == "A" and IsControlKeyDown() then
			b:HighlightText()
		end
	end)
	-- The text is a report, not a form: typing puts the report back.
	box:SetScript("OnTextChanged", function(b, userInput)
		if userInput and frame.text then
			b:SetText(frame.text)
			b:HighlightText()
		end
	end)
	scroll:SetScrollChild(box)
	frame.box = box
end

-- Shows text under a title, selected so Ctrl+C copies it.
function TextWindow:Show(title, text)
	if not self.frame then
		self:Build()
	end
	local frame = self.frame
	if frame.SetTitle then
		frame:SetTitle(title)
	end
	frame.text = text
	frame.box:SetText(text)
	frame:Show()
	frame:Raise()
	frame.box:SetFocus()
	frame.box:SetCursorPosition(0)
	frame.box:HighlightText()
	frame.scroll:SetVerticalScroll(0)
end

-- Closes the window.
function TextWindow:Hide()
	if self.frame then
		self.frame:Hide()
	end
end

-- True while the window is open.
function TextWindow:IsShown()
	return self.frame ~= nil and self.frame:IsShown()
end

-- A text window named name (a global frame name), built the first time it is shown.
function Kit.NewTextWindow(name)
	return setmetatable({ name = name }, TextWindow)
end
