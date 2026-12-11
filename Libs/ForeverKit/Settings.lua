-- ForeverKit settings window: a left column (logo on top, nav under it) and a right side with a
-- page header (title and subtitle of the page showing), the page and a footer, drawn
-- with flat textures (check mark, chevron, close X, slider dot and fade in the kit's media).
--
--   local S = Kit.NewSettings({
--     name = "MyAddonSettings",           -- global frame name (Escape closes it)
--     db = function() return db end,      -- where size, spot and last page are saved
--     header = { texture = path, width = 512, height = 128 } or { text = "MyAddon" }, -- fitted to the left column
--                                         -- header.fadeFrom: logo background opacity at the left edge (0.2)
--     pages = { { group = "Label", power = { get, set } }, { key, label, subtitle, build, db }, ... },
--     footer = { { "Label", width, onClick, group = groupDef }, ... },  -- off with its group
--     headerHeight = 92,                  -- optional
--     onError = fn(text),                 -- a page that fails to build
--     colors = { bg = {r,g,b,a}, ... },   -- optional: this window's own palette (see BASE below)
--     onShow = fn(), onHide = fn(),       -- optional: the window opened / closed
--   })
--
-- A page def may also carry: shown(page) and hidden(page) (the page came up / went away, also
-- with the window), tick(page) (once a second while it shows), and pinned = { height, build =
-- fn(frame, page) } for an area that stays at the top of the page and does not scroll.
--   S:Open(key)  S:Toggle()  S:IsShown()  S:Refresh()  S.pages[key]  S.frame
--
-- A page is a list of items stacked top to bottom. Each item has place(y, width), which
-- positions it and returns the next y, and an optional refresh(), which reloads its value.
-- Widgets are added with Page methods (page:Toggle, page:Slider, page:ItemList...). A page is
-- built the first time it is shown, refreshed every time it is shown or a setting changes, and
-- laid out again when the window is resized. A page def may bring its own db(); page:Toggle
-- and friends save there instead of the window's db.
--
-- A group with power = { get = fn() -> on, set = fn(on) } gets a power button on its heading.
-- While it is off, the group's nav entries and pages are greyed out and its pages take no clicks.

local _, ns = ...
local Kit = ns.ForeverKitLoading
if not Kit then
	return
end

local W, H = 780, 560
local MIN_W, MIN_H, MAX_W, MAX_H = 660, 500, 1200, 900
local HEADER_H, NAV_W, FOOTER_H = 92, 220, 46 -- HEADER_H: the default; opts.headerHeight changes it
local ROW_H, PAD = 30, 20
-- Font sizes, close to EllesmereUI's scale (sandy 2026-12-06: ours read too large).
local F = { title = 20, subtitle = 11, nav = 12, heading = 12, label = 12, note = 10, section = 10, button = 11 }

-- Colors: dark leather, gold trim, toxic green accent.
local BASE = {
	bg = { 0.075, 0.058, 0.043, 0.97 },
	panel = { 0.11, 0.085, 0.06, 1 },
	box = { 0.04, 0.03, 0.02, 1 },
	row = { 1, 0.9, 0.7, 0.035 },
	line = { 1, 0.9, 0.7, 0.08 },
	border = { 0.36, 0.28, 0.18, 1 },
	gold = { 0.95, 0.76, 0.35, 1 },
	accent = { 0.36, 0.62, 0.30, 1 },
	text = { 0.93, 0.90, 0.85, 1 },
	dim = { 0.62, 0.57, 0.50, 1 },
}
Kit.COLORS = BASE

-- The palette in use. A window may bring its own (opts.colors); it is the theme while that
-- window is built, shown or refreshed. Every function below reads its colors once, on entry
-- ("local C = theme"), so a control keeps the palette of the window it was made for.
local theme = BASE

-- Runs fn(...) with window's palette as the theme, then puts the earlier one back.
local function Themed(window, fn, ...)
	local was = theme
	theme = (window and window.colors) or BASE
	local ok, err = pcall(fn, ...)
	theme = was
	if not ok then
		error(err, 0)
	end
end
-- For an addon's own frames built outside a page (a card, a list window): Kit.Themed(window, fn, ...)
-- runs fn with that settings window's palette, so Kit.FlatButton and friends match it.
Kit.Themed = Themed

-- ----------------------------------------------------------------- drawing helpers

-- A flat color texture.
local function Tex(parent, color, layer)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return t
end
Kit.Tex = Tex

-- A texture that fades from color on the left to clear on the right along a soft curve.
local function Fade(parent, color, layer)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	t:SetTexture(Kit.MEDIA .. "fade")
	t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
	return t
end

-- A 1px outline drawn with four textures. Returns a function that recolors it.
local function Outline(f, color)
	local edges = {}
	for i = 1, 4 do
		edges[i] = Tex(f, color, "BORDER")
	end
	edges[1]:SetPoint("TOPLEFT")
	edges[1]:SetPoint("TOPRIGHT")
	edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT")
	edges[2]:SetPoint("BOTTOMRIGHT")
	edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT")
	edges[3]:SetPoint("BOTTOMLEFT")
	edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT")
	edges[4]:SetPoint("BOTTOMRIGHT")
	edges[4]:SetWidth(1)
	return function(c)
		for _, e in ipairs(edges) do
			e:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
		end
	end
end
Kit.Outline = Outline

-- A left-aligned font string in the game's standard font.
local function Text(parent, size, color)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont(_G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, "")
	fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
	fs:SetJustifyH("LEFT")
	return fs
end
Kit.Text = Text

-- A frame's width, or fallback before the game has sized it.
local function WidthOf(frame, fallback)
	local w = frame:GetWidth()
	return (type(w) == "number" and w > 0) and w or fallback
end

-- A font string's height once wrapped.
local function HeightOf(fs)
	return math.ceil(fs:GetStringHeight() or 12)
end

-- ----------------------------------------------------------------- controls

-- A flat button with a thin border that turns gold on hover.
local function FlatButton(parent, label, width, onClick)
	local C = theme
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 26)
	Tex(b, C.panel):SetAllPoints()
	local paint = Outline(b, C.border)
	b.label = Text(b, F.button, C.text)
	b.label:SetPoint("CENTER")
	b.label:SetText(label)
	b:SetScript("OnEnter", function()
		paint(C.gold)
	end)
	b:SetScript("OnLeave", function()
		paint(C.border)
	end)
	b:SetScript("OnClick", onClick)
	return b
end
Kit.FlatButton = FlatButton

-- A clean square checkbox: dark box, green fill and a white check when on. enabled() (optional)
-- greys it out when it returns false. b.get() reads the setting.
local function Checkbox(parent, get, set, enabled)
	local C = theme
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(18, 18)
	Tex(b, C.box):SetAllPoints()
	local fill = Tex(b, C.accent, "ARTWORK")
	fill:SetPoint("TOPLEFT", 1, -1)
	fill:SetPoint("BOTTOMRIGHT", -1, 1)
	local mark = b:CreateTexture(nil, "OVERLAY")
	mark:SetTexture(Kit.MEDIA .. "check")
	mark:SetPoint("TOPLEFT", 1, -1)
	mark:SetPoint("BOTTOMRIGHT", -1, 1)
	local paint = Outline(b, C.border)
	b.Paint = function()
		local on = get() and true or false
		local active = not enabled or enabled()
		fill:SetShown(on)
		mark:SetShown(on)
		b:SetAlpha(active and 1 or 0.35)
		b:SetEnabled(active)
	end
	b:SetScript("OnClick", function()
		set(not get())
		b.Paint()
	end)
	b:SetScript("OnEnter", function()
		paint(C.gold)
	end)
	b:SetScript("OnLeave", function()
		paint(C.border)
	end)
	b.get = get -- for tests
	b.isCheck = true
	return b
end
Kit.Checkbox = Checkbox

-- A slider with a box showing the value (format(value)); a number typed in the box sets it too.
local function SliderControl(parent, min, max, step, get, set, format)
	local C = theme
	local holder = CreateFrame("Frame", nil, parent)
	holder:SetSize(240, 22)
	local sl = CreateFrame("Slider", nil, holder)
	sl:SetOrientation("HORIZONTAL")
	sl:SetSize(170, 14)
	sl:SetPoint("LEFT")
	sl:SetMinMaxValues(min, max)
	sl:SetValueStep(step)
	sl:SetObeyStepOnDrag(true)
	local track = Tex(sl, { 1, 0.9, 0.7, 0.14 })
	track:SetHeight(4)
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	sl:SetThumbTexture(Kit.MEDIA .. "dot")
	local thumb = sl:GetThumbTexture()
	if thumb then
		thumb:SetSize(14, 14)
		thumb:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
	end
	local box = CreateFrame("EditBox", nil, holder)
	box:SetSize(56, 22)
	box:SetPoint("RIGHT")
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlightSmall")
	box:SetJustifyH("CENTER")
	Tex(box, C.box):SetAllPoints()
	Outline(box, C.border)
	local quiet = false
	holder.Refresh = function()
		quiet = true
		sl:SetValue(get())
		quiet = false
		if not box:HasFocus() then
			box:SetText(format(get()))
		end
	end
	sl:SetScript("OnValueChanged", function(_, value)
		value = math.floor(value / step + 0.5) * step
		box:SetText(format(value))
		if not quiet then
			set(value)
		end
	end)
	box:SetScript("OnEnterPressed", function(self)
		local n = tonumber((self:GetText() or ""):match("[%d%.]+"))
		if n then
			set(math.min(max, math.max(min, math.floor(n / step + 0.5) * step)))
		end
		self:ClearFocus()
		holder.Refresh()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		holder.Refresh()
	end)
	holder.slider = sl
	return holder
end

-- A dropdown: a flat button showing the current choice; a click opens a menu of the choices.
-- list() returns { { value, label } } and is read again each time; with no choices the button
-- shows emptyText and does nothing.
local function DropdownControl(parent, list, get, set, emptyText, width)
	local C = theme
	local b = FlatButton(parent, "", width or 220, nil)
	b.label:ClearAllPoints()
	b.label:SetPoint("LEFT", 10, 0)
	b.label:SetPoint("RIGHT", -26, 0)
	b.label:SetWordWrap(false)
	local chevron = b:CreateTexture(nil, "OVERLAY")
	chevron:SetTexture(Kit.MEDIA .. "chevron")
	chevron:SetSize(14, 14)
	chevron:SetPoint("RIGHT", -8, 0)
	chevron:SetVertexColor(C.dim[1], C.dim[2], C.dim[3])
	b.Refresh = function()
		local entries = list()
		local name
		for _, e in ipairs(entries) do
			if e[1] == get() then
				name = e[2]
			end
		end
		b.label:SetText(name or (entries[1] and entries[1][2]) or emptyText or "")
		b:SetAlpha(#entries > 0 and 1 or 0.5)
	end
	b:SetScript("OnClick", function(self)
		if #list() == 0 then
			return
		end
		Kit.ContextMenu(self, function(_, root)
			-- A long list scrolls instead of filling the screen.
			if root.SetScrollMode then
				root:SetScrollMode(300)
			end
			for _, e in ipairs(list()) do
				root:CreateRadio(e[2], function()
					return get() == e[1]
				end, function()
					set(e[1])
					b.Refresh()
				end)
			end
		end)
	end)
	return b
end

-- A one-line text box. Enter calls apply(text), Escape puts back get().
local function EditControl(parent, width, maxLetters, get, apply)
	local C = theme
	local box = CreateFrame("EditBox", nil, parent)
	box:SetSize(width, 24)
	box:SetAutoFocus(false)
	box:SetFontObject("GameFontHighlight")
	box:SetTextInsets(8, 8, 0, 0)
	box:SetMaxLetters(maxLetters)
	Tex(box, C.box):SetAllPoints()
	local paint = Outline(box, C.border)
	box:SetScript("OnEditFocusGained", function()
		paint(C.gold)
	end)
	box:SetScript("OnEditFocusLost", function()
		paint(C.border)
	end)
	box:SetScript("OnEnterPressed", function(self)
		apply(self:GetText() or "")
		self:SetText(get())
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:SetText(get())
		self:ClearFocus()
	end)
	box.Refresh = function()
		if not box:HasFocus() then
			box:SetText(get())
		end
	end
	return box
end

-- A dropdown with < and > buttons either side, to step through the choices one click at a time
-- and see each take effect straight away. Same list(), get, set as DropdownControl.
local function CyclerControl(parent, list, get, set, width)
	local C = theme
	width = width or 180
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(width + 2 * 30, 26)
	local dd = DropdownControl(box, list, get, set, nil, width)
	dd:SetPoint("CENTER")
	-- Moves dir choices along the list, wrapping at the ends.
	local function Step(dir)
		local entries, at = list(), 1
		if #entries == 0 then
			return
		end
		for i, e in ipairs(entries) do
			if e[1] == get() then
				at = i
			end
		end
		set(entries[(at - 1 + dir) % #entries + 1][1])
		dd.Refresh()
	end
	box.steps = {} -- for tests: [1] back, [2] forward
	for i, side in ipairs({ { -1, "LEFT", -math.pi / 2 }, { 1, "RIGHT", math.pi / 2 } }) do
		local dir = side[1]
		local b = FlatButton(box, "", 26, function()
			Step(dir)
		end)
		b:SetPoint(side[2])
		local arrow = b:CreateTexture(nil, "OVERLAY")
		arrow:SetTexture(Kit.MEDIA .. "chevron")
		arrow:SetSize(14, 14)
		arrow:SetPoint("CENTER")
		arrow:SetRotation(side[3])
		arrow:SetVertexColor(C.dim[1], C.dim[2], C.dim[3])
		box.steps[i] = b
	end
	box.Refresh = dd.Refresh
	box.dropdown = dd
	return box
end

-- A color swatch: shows get() ({ r, g, b }); a click opens the game's color picker and each
-- pick calls set({ r, g, b }). Cancel in the picker puts the earlier color back.
local function ColorControl(parent, get, set)
	local C = theme
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(40, 22)
	local swatch = Tex(b, { 1, 1, 1, 1 }, "ARTWORK")
	swatch:SetPoint("TOPLEFT", 2, -2)
	swatch:SetPoint("BOTTOMRIGHT", -2, 2)
	local paint = Outline(b, C.border)
	b.Refresh = function()
		local c = get()
		swatch:SetColorTexture(c[1], c[2], c[3], 1)
	end
	b:SetScript("OnEnter", function()
		paint(C.gold)
	end)
	b:SetScript("OnLeave", function()
		paint(C.border)
	end)
	b:SetScript("OnClick", function()
		local picker = _G.ColorPickerFrame
		if not (picker and picker.SetupColorPickerAndShow) then
			return
		end
		local c = get()
		picker:SetupColorPickerAndShow({
			r = c[1],
			g = c[2],
			b = c[3],
			hasOpacity = false,
			swatchFunc = function()
				local r, g, bl = picker:GetColorRGB()
				set({ r, g, bl })
				b.Refresh()
			end,
			cancelFunc = function(prev)
				if type(prev) == "table" and prev.r then
					set({ prev.r, prev.g, prev.b })
					b.Refresh()
				end
			end,
		})
	end)
	return b
end

-- ----------------------------------------------------------------- pages

local Page = Kit.Page or {}
Kit.Page = Page
Page.__index = Page

-- Adds an item ({ place = fn(y, width) -> next y, refresh = fn or nil }) and returns it.
function Page:Add(item)
	self.items[#self.items + 1] = item
	return item
end

-- Places every item top to bottom and sizes the scroll content to fit.
function Page:Layout()
	local width = WidthOf(self.content, W - NAV_W - 2 * PAD)
	local y = 0
	for _, it in ipairs(self.items) do
		y = it.place(y, width)
	end
	self.content:SetHeight(y + 12)
end

-- Reloads every item's value, then lays the page out again. Wrapped text measures right only
-- after the game draws it, so the layout runs once more on the next frame.
function Page:Refresh()
	for _, it in ipairs(self.items) do
		if it.refresh then
			it.refresh()
		end
	end
	self:Layout()
	C_Timer.After(0, function()
		if self.scroll:IsVisible() then
			self:Layout()
		end
	end)
end

-- A section heading: small gold capitals over a thin line. aside (optional) is a quiet grey
-- hint beside the heading.
function Page:Section(label, aside)
	local C = theme
	local fs = Text(self.content, F.section, C.gold)
	fs:SetText(label:upper())
	if aside then
		local hint = Text(self.content, F.note, C.dim)
		hint:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 10, 0)
		hint:SetText(aside)
	end
	local line = Tex(self.content, C.line, "ARTWORK")
	line:SetHeight(1)
	local first = #self.items == 0
	return self:Add({
		place = function(y)
			local top = first and 0 or 14
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", 4, -(y + top))
			line:ClearAllPoints()
			line:SetPoint("TOPLEFT", 0, -(y + top + 16))
			line:SetPoint("TOPRIGHT", 0, -(y + top + 16))
			return y + top + 22
		end,
	})
end

-- A row: label (and a grey note under it) on the left, the control made by make(row) on the
-- right. Text wraps before the control instead of running under it. Clicking anywhere on a
-- checkbox row toggles it. enabled() (optional) greys the row out and blocks its control while it
-- returns false. Returns the item; item.control is the control.
function Page:Row(label, note, make, enabled)
	local C = theme
	local r = CreateFrame("Frame", nil, self.content)
	r:SetHeight(ROW_H)
	local hover = Tex(r, C.row)
	hover:SetAllPoints()
	hover:Hide()
	r:EnableMouse(true)
	r:SetScript("OnEnter", function()
		hover:Show()
	end)
	r:SetScript("OnLeave", function()
		hover:Hide()
	end)
	r.label = Text(r, F.label, C.text)
	r.label:SetWordWrap(true)
	r.label:SetText(label)
	r.note = false
	if note then
		r.note = Text(r, F.note, C.dim)
		r.note:SetWordWrap(true)
		r.note:SetText(note)
	end
	local control = make and make(r)
	if control then
		control:ClearAllPoints()
		control:SetPoint("RIGHT", r, "RIGHT", -10, 0)
		if control.isCheck then
			r:SetScript("OnMouseUp", function()
				if control:IsEnabled() then
					control:Click()
				end
			end)
		end
	end
	-- Over the control while the row is greyed out, so it takes no clicks.
	local blocker
	if enabled and control and not control.isCheck then
		blocker = CreateFrame("Frame", nil, r)
		blocker:SetAllPoints(control)
		blocker:SetFrameLevel((control:GetFrameLevel() or 1) + 10)
		blocker:EnableMouse(true)
		blocker:Hide()
	end
	local load = control and (control.Refresh or control.Paint) or nil
	return self:Add({
		frame = r,
		control = control,
		place = function(y, width)
			local textW = math.max(80, width - 32 - (control and WidthOf(control, 0) or 0))
			r.label:SetWidth(textW)
			local block = HeightOf(r.label)
			if r.note then
				r.note:SetWidth(textW)
				block = block + 2 + HeightOf(r.note)
			end
			local h = math.max(ROW_H, block + 10)
			r:SetHeight(h)
			local top = math.floor((h - block) / 2)
			r.label:ClearAllPoints()
			r.label:SetPoint("TOPLEFT", 10, -top)
			if r.note then
				r.note:ClearAllPoints()
				r.note:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -2)
			end
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -y)
			r:SetPoint("TOPRIGHT", 0, -y)
			return y + h + 2
		end,
		refresh = (load or enabled) and function()
			if load then
				load()
			end
			if enabled then
				local active = enabled() and true or false
				r.label:SetAlpha(active and 1 or 0.45)
				if r.note then
					r.note:SetAlpha(active and 1 or 0.45)
				end
				if blocker then
					control:SetAlpha(active and 1 or 0.35)
					blocker:SetShown(not active)
				end
			end
		end or nil,
	})
end

-- A checkbox row for any setting. After set(value), the open page refreshes (so settings that
-- depend on it grey out or come back).
function Page:Check(label, note, get, set, enabled)
	local window = self.window
	local item = self:Row(label, note, function(r)
		return Checkbox(r, get, function(v)
			set(v)
			window:Refresh()
		end, enabled)
	end, enabled)
	item.check = item.control -- for tests
	return item
end

-- A checkbox row for an on/off saved setting in the page's db (on unless set to false).
-- onChange(value) runs after the setting is saved.
function Page:Toggle(key, label, note, onChange, enabled)
	local db = self.db
	return self:Check(label, note, function()
		return db()[key] ~= false
	end, function(v)
		db()[key] = v
		if onChange then
			onChange(v)
		end
	end, enabled)
end

-- A row of small labelled checkboxes for related on/off settings. items = { { key, text } };
-- text may carry a color code. item.checks = { { check, key } }.
function Page:ToggleRow(label, note, items)
	local C = theme
	local db = self.db
	local window = self.window
	local boxes = {}
	local item = self:Row(label, note, function(r)
		local holder = CreateFrame("Frame", nil, r)
		local step = 74
		holder:SetSize(#items * step - 14, 20)
		for i, it in ipairs(items) do
			local key = it[1]
			local cb = Checkbox(holder, function()
				return db()[key] ~= false
			end, function(v)
				db()[key] = v
				window:Refresh() -- rows that depend on these grey out or come back
			end)
			cb:SetPoint("LEFT", (i - 1) * step, 0)
			local fs = Text(holder, 12, C.text)
			fs:SetText(it[2])
			fs:SetPoint("LEFT", cb, "RIGHT", 6, 0)
			boxes[i] = { check = cb, key = key }
		end
		holder.Refresh = function()
			for _, b in ipairs(boxes) do
				b.check.Paint()
			end
		end
		return holder
	end)
	item.checks = boxes -- for tests
	return item
end

-- A slider row from min to max in steps; format(value) is the text in its value box.
function Page:Slider(label, note, min, max, step, get, set, format, enabled)
	local item = self:Row(label, note, function(r)
		return SliderControl(r, min, max, step, get, set, format)
	end, enabled)
	item.slider = item.control.slider -- for tests
	return item
end

-- A dropdown row: list() returns { { value, label } }, get() the current value. emptyText
-- shows on the button when there are no choices. A label may carry a picture ("|T...|t Name").
function Page:Dropdown(label, note, list, get, set, emptyText, enabled)
	local item = self:Row(label, note, function(r)
		return DropdownControl(r, list, get, set, emptyText)
	end, enabled)
	item.list, item.set = list, set -- for tests
	return item
end

-- A dropdown row with < and > step buttons either side (see CyclerControl). width is the
-- dropdown's width (180).
function Page:Cycler(label, note, list, get, set, width, enabled)
	local item = self:Row(label, note, function(r)
		return CyclerControl(r, list, get, set, width)
	end, enabled)
	item.list, item.set, item.steps = list, set, item.control.steps -- for tests
	return item
end

-- A color swatch row: get() -> { r, g, b }, set({ r, g, b }).
function Page:Color(label, note, get, set, enabled)
	return self:Row(label, note, function(r)
		return ColorControl(r, get, set)
	end, enabled)
end

-- A text box row. Enter calls apply(text). width (170) and maxLetters (24) are optional.
function Page:Edit(label, note, get, apply, width, maxLetters, enabled)
	return self:Row(label, note, function(r)
		return EditControl(r, width or 170, maxLetters or 24, get, apply)
	end, enabled)
end

-- Text that wraps to the page width. Returns the item; item.fs is the font string.
function Page:Text(value, size, color)
	local C = theme
	local fs = Text(self.content, size or 12, color or C.dim)
	fs:SetWordWrap(true)
	fs:SetText(value)
	return self:Add({
		fs = fs,
		place = function(y, width)
			fs:SetWidth(width - 20)
			fs:ClearAllPoints()
			fs:SetPoint("TOPLEFT", 10, -(y + 6))
			return y + 6 + HeightOf(fs) + 8
		end,
	})
end

-- Text for page:Text that opens page key when clicked, in gold. Plain label when this window has
-- no such page.
function Page:PageLink(key, label)
	local C = theme
	if not self.window:PageDef(key) then
		return label
	end
	local g = C.gold
	return ("|Hforeverkit:%s|h|cff%02x%02x%02x%s|r|h"):format(key, g[1] * 255, g[2] * 255, g[3] * 255, label)
end

-- A row of flat buttons, wrapping to a second line when the page is narrow.
-- defs = { { label, width, onClick }, ... }.
function Page:Buttons(defs)
	local buttons = {}
	for i, d in ipairs(defs) do
		buttons[i] = FlatButton(self.content, d[1], d[2], d[3])
	end
	return self:Add({
		buttons = buttons, -- for tests
		place = function(y, width)
			local x, top = 10, y + 8
			for i, b in ipairs(buttons) do
				local bw = defs[i][2]
				if x > 10 and x + bw > width then
					x, top = 10, top + 34
				end
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", x, -top)
				x = x + bw + 8
			end
			return top + 26 + 10
		end,
	})
end

-- Two lined-up columns: { { left, right }, ... }, gold on the left, wrapping text on the right.
-- A false entry leaves a small gap between groups.
function Page:Table(rows)
	local C = theme
	local cells = {}
	for i, r in ipairs(rows) do
		if r then
			local key = Text(self.content, 12, C.gold)
			key:SetText(r[1])
			local value = Text(self.content, 12, C.text)
			value:SetWordWrap(true)
			value:SetText(r[2])
			cells[i] = { key = key, value = value }
		else
			cells[i] = false
		end
	end
	return self:Add({
		place = function(y, width)
			local keyW = 0
			for _, c in ipairs(cells) do
				if c then
					keyW = math.max(keyW, c.key:GetStringWidth() or 0)
				end
			end
			keyW = math.ceil(keyW) + 16
			y = y + 8
			for _, c in ipairs(cells) do
				if c then
					c.value:SetWidth(math.max(80, width - 20 - keyW))
					c.key:ClearAllPoints()
					c.key:SetPoint("TOPLEFT", 10, -y)
					c.value:ClearAllPoints()
					c.value:SetPoint("TOPLEFT", 10 + keyW, -y)
					y = y + math.max(HeightOf(c.key), HeightOf(c.value)) + 5
				else
					y = y + 8
				end
			end
			return y + 6
		end,
	})
end

-- A list of items with a Remove button each and a Clear all button (two clicks within a few
-- seconds, so one stray click cannot wipe the list). opts: map() -> { [itemID] = entry },
-- name(id, entry), note(entry) -> grey text or nil, summary(n) -> text, changed().
-- Returns the row frames (row.itemID, row.was, row.remove).
function Page:ItemList(opts)
	local C = theme
	local page = self
	local summary = page:Text("", 12, C.text)
	local rows, ids = {}, {}
	-- Row i, made the first time it is needed.
	local function Row(i)
		if rows[i] then
			return rows[i]
		end
		local r = CreateFrame("Frame", nil, page.content)
		r:SetHeight(28)
		Tex(r, C.row):SetAllPoints()
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(20, 20)
		r.icon:SetPoint("LEFT", 8, 0)
		r.name = Text(r, F.label, C.text)
		r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
		r.name:SetWordWrap(false)
		r.remove = FlatButton(r, Kit.L["Remove"], 76, function()
			local id = r.itemID
			if id then
				opts.map()[id] = nil
				opts.changed()
				page:Refresh()
			end
		end)
		r.remove:SetHeight(22)
		r.remove:SetPoint("RIGHT", -6, 0)
		r.was = Text(r, F.note, C.dim)
		r.was:SetJustifyH("RIGHT")
		r.was:SetPoint("RIGHT", r.remove, "LEFT", -10, 0)
		r.was:SetWordWrap(false)
		rows[i] = r
		return r
	end
	local clearAll = FlatButton(page.content, Kit.L["Clear all"], 110, nil)
	clearAll:SetScript("OnClick", function(button)
		if not button.armed then
			button.armed = true
			button.label:SetText(Kit.L["Click again"])
			C_Timer.After(3, function()
				button.armed = nil
				button.label:SetText(Kit.L["Clear all"])
			end)
			return
		end
		button.armed = nil
		button.label:SetText(Kit.L["Clear all"])
		wipe(opts.map())
		opts.changed()
		page:Refresh()
	end)
	page:Add({
		refresh = function()
			local map = opts.map()
			wipe(ids)
			for id in pairs(map) do
				ids[#ids + 1] = id
			end
			table.sort(ids, function(a, b)
				return opts.name(a, map[a]) < opts.name(b, map[b])
			end)
			summary.fs:SetText(opts.summary(#ids))
			for i, id in ipairs(ids) do
				local r = Row(i)
				r.itemID = id
				r.name:SetText(Kit.EscapeText(opts.name(id, map[id])))
				r.icon:SetTexture(Kit.ItemIcon(id))
				r.was:SetText(opts.note and opts.note(map[id]) or "")
			end
			for i = #ids + 1, #rows do
				rows[i]:Hide()
				rows[i].itemID = nil
			end
		end,
		place = function(y, width)
			for i = 1, #ids do
				local r = rows[i]
				r.name:SetWidth(math.max(80, width * 0.5 - 40))
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, -y)
				r:SetPoint("TOPRIGHT", 0, -y)
				r:Show()
				y = y + 30
			end
			if #ids > 0 then
				clearAll:ClearAllPoints()
				clearAll:SetPoint("TOPLEFT", 10, -(y + 6))
				clearAll:Show()
				y = y + 40
			else
				clearAll:Hide()
			end
			return y
		end,
	})
	return rows
end

-- ----------------------------------------------------------------- the window

local Window = Kit.SettingsWindow or {}
Kit.SettingsWindow = Window
Window.__index = Window

-- The page definition for key, or nil.
function Window:PageDef(key)
	for _, def in ipairs(self.defs) do
		if def.key and def.key == key then
			return def
		end
	end
	return nil
end

-- The group def a page def sits under, or nil.
function Window:GroupOf(def)
	local group
	for _, d in ipairs(self.defs) do
		if d.group then
			group = d
		elseif d == def then
			return group
		end
	end
	return nil
end

-- True when the page's group has a power button that is off.
function Window:IsOff(def)
	local group = self:GroupOf(def)
	return group ~= nil and group.power ~= nil and not group.power.get()
end

-- Brings the nav, subtitle and footer up to date for groups that are switched off: dim
-- headings and nav labels, the page greyed out behind a click blocker, its footer buttons off.
function Window:PaintPower()
	for k, b in pairs(self.navButtons) do
		b.SetSelected(k == self.current)
	end
	for def, b in pairs(self.powerButtons) do
		b.Paint()
		b.heading:SetAlpha(def.power.get() and 1 or 0.45)
	end
	local page = self.current and self.pages[self.current]
	if page then
		local off = self:IsOff(page.def)
		page.content:SetAlpha(off and 0.35 or 1)
		page.blocker:SetShown(off)
		self.frame.subtitle:SetText(off
			and (self:GroupOf(page.def).group .. " is off. Turn it on with the power button in the menu.")
			or (page.def.subtitle or ""))
	end
	for i, d in ipairs(self.footer or {}) do
		local b = self.frame.footerButtons[i]
		local on = not d.group or not d.group.power or d.group.power.get()
		b:SetEnabled(on)
		b:SetAlpha(on and 1 or 0.4)
	end
end

-- The first page in the nav.
function Window:FirstPage()
	for _, def in ipairs(self.defs) do
		if def.key then
			return def
		end
	end
	return nil
end

-- A new, empty page: a scroll frame in the window body.
function Window:NewPage(def)
	local scroll = CreateFrame("ScrollFrame", nil, self.frame.body)
	-- A pinned area stays at the top of the page; the scrolling part starts under it.
	local pin = type(def.pinned) == "table" and def.pinned or nil
	local pinH = pin and (tonumber(pin.height) or 80) or 0
	scroll:SetPoint("TOPLEFT", PAD, -(14 + pinH))
	scroll:SetPoint("BOTTOMRIGHT", -PAD, 8)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(W - NAV_W - 2 * PAD, 10)
	scroll:SetScrollChild(content)
	-- Links made by page:PageLink open their page.
	content:EnableMouse(true)
	content:SetHyperlinksEnabled(true)
	content:SetScript("OnHyperlinkClick", function(_, link)
		local key = type(link) == "string" and link:match("^foreverkit:(.+)$")
		if key and self:PageDef(key) then
			self:Select(key)
		end
	end)
	local page = setmetatable({ def = def, items = {}, scroll = scroll, content = content, window = self,
		db = def.db or self.db }, Page)
	scroll:SetScript("OnSizeChanged", function(_, width)
		if width and width > 0 then
			content:SetWidth(width)
			page:Layout()
		end
	end)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(f, delta)
		local most = math.max(0, (content:GetHeight() or 0) - (f:GetHeight() or 0))
		f:SetVerticalScroll(math.min(most, math.max(0, (f:GetVerticalScroll() or 0) - delta * 40)))
	end)
	-- Over the page while its group is switched off: takes the clicks, so nothing changes.
	local blocker = CreateFrame("Frame", nil, scroll)
	blocker:SetAllPoints()
	blocker:SetFrameLevel((content:GetFrameLevel() or 1) + 20)
	blocker:EnableMouse(true)
	blocker:Hide()
	page.blocker = blocker
	if pin then
		-- A child of the body, not of the scroll frame, which would clip it.
		local pinned = CreateFrame("Frame", nil, self.frame.body)
		pinned:SetPoint("TOPLEFT", PAD, -8)
		pinned:SetPoint("TOPRIGHT", -PAD, -8)
		pinned:SetHeight(pinH)
		pinned:Hide()
		scroll:SetScript("OnShow", function()
			pinned:Show()
		end)
		scroll:SetScript("OnHide", function()
			pinned:Hide()
		end)
		page.pinned = pinned
		if pin.build then
			pin.build(pinned, page)
		end
	end
	-- def.tick(page) runs once a second while the page shows (countdowns, live previews).
	if def.tick then
		local waited = 0
		scroll:SetScript("OnUpdate", function(_, dt)
			waited = waited + (dt or 0)
			if waited >= 1 then
				waited = 0
				Themed(self, def.tick, page)
			end
		end)
	end
	scroll:Hide()
	self.pages[def.key] = page
	return page
end

-- Shows page key (building it the first time) and remembers it for next time. A page that
-- fails to build is reported to onError and left blank, never thrown.
function Window:Select(key)
	local def = self:PageDef(key) or self:FirstPage()
	local pages = self.pages
	local old = self.current and pages[self.current]
	if old then
		old.scroll:Hide()
		if old.def ~= def and old.def.hidden then
			old.def.hidden(old)
		end
	end
	if not pages[def.key] then
		local page = self:NewPage(def)
		local ok, err = pcall(def.build, page)
		if not ok and self.onError then
			self.onError("settings page " .. def.key .. ": " .. tostring(err))
		end
	end
	self.current = def.key
	self.db().settingsPage = def.key
	local page = pages[def.key]
	page.scroll:Show()
	page.scroll:SetVerticalScroll(0)
	self.frame.title:SetText(def.title or def.label)
	self.frame.subtitle:SetText(def.subtitle or "")
	for k, b in pairs(self.navButtons) do
		b.SetSelected(k == def.key)
	end
	page:Refresh()
	self:PaintPower()
	if def.shown then
		def.shown(page)
	end
end

-- One nav button at y (pixels from the top of the nav).
function Window:NavButton(nav, def, y)
	local C = theme
	local b = CreateFrame("Button", nil, nav)
	b:SetHeight(30)
	b:SetPoint("TOPLEFT", 0, -y)
	b:SetPoint("TOPRIGHT", -1, -y)
	local sel = Fade(b, { C.accent[1], C.accent[2], C.accent[3], 0.45 })
	sel:SetPoint("TOPLEFT")
	sel:SetPoint("BOTTOMLEFT")
	local bar = Tex(b, C.gold, "ARTWORK")
	bar:SetWidth(3)
	bar:SetPoint("TOPLEFT")
	bar:SetPoint("BOTTOMLEFT")
	local hover = Fade(b, { 1, 0.9, 0.7, 0.07 })
	hover:SetPoint("TOPLEFT")
	hover:SetPoint("BOTTOMLEFT")
	hover:Hide()
	-- The fades end two thirds of the way across the row.
	local function Fit()
		local w = WidthOf(b, NAV_W - 1) * 2 / 3
		sel:SetWidth(w)
		hover:SetWidth(w)
	end
	Fit()
	b:SetScript("OnSizeChanged", Fit)
	local label = Text(b, F.nav, C.text)
	label:SetPoint("LEFT", 18, 0)
	label:SetText(def.label)
	-- Selected: green fade, bar and gold text. A page whose group is off reads dim.
	b.SetSelected = function(on)
		local off = self:IsOff(def)
		sel:SetShown(on)
		bar:SetShown(on)
		local c = on and C.gold or (off and C.dim or C.text)
		label:SetTextColor(c[1], c[2], c[3], off and 0.6 or 1)
	end
	b:SetScript("OnEnter", function()
		hover:Show()
	end)
	b:SetScript("OnLeave", function()
		hover:Hide()
	end)
	b:SetScript("OnClick", function()
		self:Select(def.key)
	end)
	self.navButtons[def.key] = b
end

-- Moves the window by dragging frame, saving where it ends up.
function Window:DragBy(frame)
	local win = self.frame
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function()
		win:StartMoving()
	end)
	frame:SetScript("OnDragStop", function()
		win:StopMovingOrSizing()
		Kit.SavePoint(self.db(), win, "settingsPoint")
	end)
end

-- The logo block at the top of the left column: drag handle, background fading in from the
-- left, the banner (fitted to the column) or name.
function Window:CreateLogo()
	local C = theme
	local win = self.frame
	local logo = CreateFrame("Frame", nil, win)
	logo:SetPoint("TOPLEFT")
	logo:SetSize(NAV_W, self.headerH)
	self:DragBy(logo)
	-- header.fadeFrom (20% by default) on the left, solid at the column's edge.
	local p = C.panel
	local from = (self.header and tonumber(self.header.fadeFrom)) or 0.2 -- opacity at the left edge
	local fade = Tex(logo, { 1, 1, 1, 1 })
	fade:SetAllPoints()
	if fade.SetGradient and _G.CreateColor then
		fade:SetGradient("HORIZONTAL", _G.CreateColor(p[1], p[2], p[3], from), _G.CreateColor(p[1], p[2], p[3], 1))
	else
		fade:SetColorTexture(p[1], p[2], p[3], from)
	end
	local line = Tex(logo, C.gold, "ARTWORK")
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetAlpha(0.5)
	local h = self.header or {}
	if h.texture then
		-- The picture sits in the top-left width x height of a texW x texH texture.
		local tw, th = h.texWidth or 512, h.texHeight or 256
		local x = h.x or 6
		local banner = logo:CreateTexture(nil, "ARTWORK")
		banner:SetTexture(h.texture)
		banner:SetTexCoord(0, h.width / tw, 0, h.height / th)
		local bh = math.min(self.headerH - (h.margin or 6), h.height, (NAV_W - 2 * x) * h.height / h.width)
		banner:SetSize(bh * h.width / h.height, bh)
		banner:SetPoint("CENTER", 0, 0)
		win.banner = banner
	else
		local name = Text(logo, 24, C.gold)
		name:SetPoint("CENTER")
		name:SetText(h.text or "")
		win.banner = name
	end
end

-- The page header, right of the logo: drag handle, the page's title and subtitle (set by
-- Select), a quiet close X.
function Window:CreateHeader()
	local C = theme
	local win = self.frame
	local header = CreateFrame("Frame", nil, win)
	header:SetPoint("TOPLEFT", NAV_W, 0)
	header:SetPoint("TOPRIGHT")
	header:SetHeight(self.headerH)
	self:DragBy(header)
	Tex(header, C.panel):SetAllPoints()
	local line = Tex(header, C.gold, "ARTWORK")
	line:SetHeight(1)
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetAlpha(0.5)
	-- Title and subtitle, centred as a block in the header.
	win.title = Text(header, F.title, C.text)
	win.title:SetPoint("BOTTOMLEFT", header, "LEFT", PAD + 4, 2)
	win.subtitle = Text(header, F.subtitle, C.dim)
	win.subtitle:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -6)
	win.subtitle:SetPoint("RIGHT", header, "RIGHT", -52, 0) -- wraps before the close X
	local close = CreateFrame("Button", nil, header)
	close:SetSize(28, 28)
	close:SetPoint("RIGHT", -12, 0)
	local x = close:CreateTexture(nil, "ARTWORK")
	x:SetTexture(Kit.MEDIA .. "close")
	x:SetSize(18, 18)
	x:SetPoint("CENTER")
	x:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.45)
	close:SetScript("OnEnter", function()
		x:SetVertexColor(C.text[1], C.text[2], C.text[3], 0.8)
	end)
	close:SetScript("OnLeave", function()
		x:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.45)
	end)
	close:SetScript("OnClick", function()
		win:Hide()
	end)
end

-- The power button on a group heading: on or off for the whole group. A click saves it, then
-- the nav and the page showing reload (greyed out while off).
function Window:PowerButton(nav, def, y)
	local C = theme
	local b = CreateFrame("Button", nil, nav)
	b:SetSize(20, 20)
	b:SetPoint("TOPRIGHT", -12, -y)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(Kit.MEDIA .. "power")
	icon:SetAllPoints()
	local hover = false
	b.Paint = function()
		local on = def.power.get() and true or false
		local c = on and C.text or C.dim
		icon:SetVertexColor(c[1], c[2], c[3], on and (hover and 1 or 0.9) or (hover and 0.75 or 0.5))
		b.on = on -- for tests
	end
	b:SetScript("OnEnter", function()
		hover = true
		b.Paint()
		GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
		GameTooltip:AddLine(def.group .. (def.power.get() and " is on" or " is off"))
		GameTooltip:AddLine(def.power.get() and Kit.L["Click to turn it off."] or Kit.L["Click to turn it on."], 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function()
		hover = false
		b.Paint()
		GameTooltip:Hide()
	end)
	b:SetScript("OnClick", function()
		def.power.set(not def.power.get())
		GameTooltip:Hide()
		self:Refresh()
	end)
	b.Paint()
	self.powerButtons[def] = b
	return b
end

-- The left nav, under the logo: a group label over each group's pages.
function Window:CreateNav()
	local C = theme
	local nav = CreateFrame("Frame", nil, self.frame)
	nav:SetPoint("TOPLEFT", 0, -self.headerH)
	nav:SetPoint("BOTTOMLEFT")
	nav:SetWidth(NAV_W)
	Tex(nav, { 0, 0, 0, 0.25 }):SetAllPoints() -- no edge line: sandy wants a smooth join
	local y = 6
	for _, def in ipairs(self.defs) do
		if def.group then
			local fs = Text(nav, F.heading, C.gold)
			fs:SetText(def.group)
			fs:SetPoint("TOPLEFT", 18, -(y + 12))
			if def.power then
				self:PowerButton(nav, def, y + 8).heading = fs
			end
			y = y + 32
		else
			self:NavButton(nav, def, y)
			y = y + 31
		end
	end
end

-- The footer: the window's own buttons, then Close on the right.
function Window:CreateFooter()
	local C = theme
	local win = self.frame
	local footer = CreateFrame("Frame", nil, win)
	footer:SetPoint("BOTTOMLEFT", NAV_W, 0)
	footer:SetPoint("BOTTOMRIGHT")
	footer:SetHeight(FOOTER_H)
	local line = Tex(footer, C.line, "ARTWORK")
	line:SetHeight(1)
	line:SetPoint("TOPLEFT")
	line:SetPoint("TOPRIGHT")
	local last = FlatButton(footer, Kit.L["Close"], 110, function()
		win:Hide()
	end)
	last:SetPoint("RIGHT", -PAD, 0)
	win.footerButtons = {}
	for i = #(self.footer or {}), 1, -1 do
		local d = self.footer[i]
		local b = FlatButton(footer, d[1], d[2], d[3])
		b:SetPoint("RIGHT", last, "LEFT", -10, 0)
		win.footerButtons[i] = b
		last = b
	end
	return footer
end

-- The resize grip, bottom right: three short diagonal lines. Remembers the size.
function Window:CreateGrip(footer)
	local C = theme
	local win = self.frame
	local grip = CreateFrame("Button", nil, win)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetFrameLevel((footer:GetFrameLevel() or 1) + 5)
	local lines = {}
	for i = 1, 3 do
		local l = Tex(grip, C.dim, "OVERLAY")
		l:SetSize(i * 5, 1)
		l:SetPoint("BOTTOMRIGHT", -1, i * 4 - 3)
		lines[i] = l
	end
	-- Colors the three lines.
	local function Paint(c)
		for _, l in ipairs(lines) do
			l:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
		end
	end
	grip:SetScript("OnEnter", function()
		Paint(C.gold)
	end)
	grip:SetScript("OnLeave", function()
		Paint(C.dim)
	end)
	grip:SetScript("OnMouseDown", function()
		win:StartSizing("BOTTOMRIGHT")
	end)
	grip:SetScript("OnMouseUp", function()
		win:StopMovingOrSizing()
		self.db().settingsSize = { math.floor((win:GetWidth() or W) + 0.5), math.floor((win:GetHeight() or H) + 0.5) }
		Kit.SavePoint(self.db(), win, "settingsPoint")
	end)
end

-- Builds the window (hidden), at its saved size and spot.
function Window:Create()
	local C = theme
	local name = self.name
	local win = CreateFrame("Frame", name, UIParent)
	self.frame = win
	win:SetSize(W, H)
	win:SetFrameStrata("DIALOG")
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:SetMovable(true)
	win:EnableMouse(true)
	win:SetResizable(true)
	if win.SetResizeBounds then
		win:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
	end
	local db = self.db()
	local size = db.settingsSize
	if type(size) == "table" and tonumber(size[1]) and tonumber(size[2]) then
		win:SetSize(math.min(MAX_W, math.max(MIN_W, size[1])), math.min(MAX_H, math.max(MIN_H, size[2])))
	end
	if not Kit.RestorePoint(db, win, "settingsPoint") then
		win:SetPoint("CENTER")
	end
	-- Escape closes it.
	if name then
		table.insert(UISpecialFrames, name)
	end
	-- The background starts below the logo block, so the logo's fade shows the game behind.
	local bg = Tex(win, C.bg)
	bg:SetPoint("TOPLEFT", 0, -self.headerH)
	bg:SetPoint("BOTTOMRIGHT")
	Outline(win, C.border)
	self:CreateLogo()
	self:CreateHeader()
	self:CreateNav()
	win.body = CreateFrame("Frame", nil, win)
	win.body:SetPoint("TOPLEFT", NAV_W, -self.headerH)
	win.body:SetPoint("BOTTOMRIGHT", 0, FOOTER_H)
	self:CreateGrip(self:CreateFooter())
	win:SetScript("OnShow", function()
		if self.onShow then
			self.onShow()
		end
		self:Refresh()
		local page = self.current and self.pages[self.current]
		if page and page.def.shown then
			page.def.shown(page)
		end
	end)
	win:SetScript("OnHide", function()
		local page = self.current and self.pages[self.current]
		if page and page.def.hidden then
			page.def.hidden(page)
		end
		if self.onHide then
			self.onHide()
		end
	end)
	win:Hide()
end

-- Opens the window on page key (or the last page shown).
function Window:Open(key)
	if not self.frame then
		self:Create()
	end
	self.frame:Show()
	self:Select(key or self.current or self.db().settingsPage)
end

-- Opens or closes the window.
function Window:Toggle()
	if self:IsShown() then
		self.frame:Hide()
	else
		self:Open()
	end
end

-- True while the window is open.
function Window:IsShown()
	return self.frame ~= nil and self.frame:IsShown()
end

-- Closes the window.
function Window:Close()
	if self.frame then
		self.frame:Hide()
	end
end

-- Reloads the page showing (after a slash command or another window changes a setting).
function Window:Refresh()
	local page = self.current and self.pages[self.current]
	if page and self:IsShown() then
		page:Refresh()
		self:PaintPower()
	end
end

-- A settings window (not built until first opened). See the top of this file for opts.
function Kit.NewSettings(opts)
	return setmetatable({
		name = opts.name,
		db = opts.db,
		header = opts.header,
		headerH = opts.headerHeight or HEADER_H,
		defs = opts.pages,
		footer = opts.footer,
		onError = opts.onError,
		onShow = opts.onShow,
		onHide = opts.onHide,
		-- The window's own palette: its colors over the kit's, or the kit's.
		colors = type(opts.colors) == "table" and setmetatable(opts.colors, { __index = BASE }) or BASE,
		pages = {},
		navButtons = {},
		powerButtons = {},
	}, Window)
end

-- Building, showing and refreshing run with the window's own palette as the theme.
for _, name in ipairs({ "Create", "Select", "Refresh" }) do
	local raw = Window[name]
	Window[name] = function(self, ...)
		Themed(self, raw, self, ...)
	end
end
for _, name in ipairs({ "Layout", "Refresh" }) do
	local raw = Page[name]
	Page[name] = function(self, ...)
		Themed(self.window, raw, self, ...)
	end
end
