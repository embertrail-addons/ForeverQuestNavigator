-- Mock frames, fonts and textures for UI tests. Returns mockUI, noOp.
local function noOp() end

local function mockUI()
    local frames = {}
    local methods = {}
    for _, method in ipairs({
        "SetPoint", "SetClampedToScreen", "SetMovable", "SetBackdrop", "SetBackdropColor",
        "EnableMouse", "RegisterForDrag", "StartMoving", "StopMovingOrSizing",
        "ClearAllPoints", "SetJustifyH", "SetMaxLines", "SetAllPoints", "SetColorTexture", "SetBackdropBorderColor",
        "SetFontString", "SetFontObject", "SetNormalFontObject", "SetDisabledFontObject",
        "SetFrameStrata", "SetTexture", "SetTexCoord", "SetTextColor", "SetAtlas", "SetVertexColor",
        "SetHighlightFontObject",
        "RegisterForClicks", "EnableMouseWheel",
        "SetStartPoint", "SetThickness",
        "SetHighlightTexture",
        "SetMultiLine", "SetAutoFocus", "SetFocus", "HighlightText", "SetVerticalScroll",
        "SetMaxLetters", "ClearFocus",
    }) do
        methods[method] = noOp
    end

    function methods:RegisterEvent(event) self.events[event] = true end
    function methods:SetHitRectInsets(...) self.hitInsets = {...} end
    function methods:SetAttribute(key, value)
        self.attributes = self.attributes or {} self.attributes[key] = value
    end
    function methods:SetCooldown(start, duration) self.cooldownStart, self.cooldownDuration = start, duration end
    function methods:SetScript(script, callback) self.scripts[script] = callback end
    function methods:HookScript(script, callback)
        local previous = self.scripts[script]
        self.scripts[script] = function(...)
            if previous then previous(...) end
            callback(...)
        end
    end
    function methods:GetCenter() return 500, 400 end
    function methods:IsShown() return self.shown end
    methods.IsVisible = methods.IsShown
    function methods:Hide() self:SetShown(false) end
    function methods:Show() self:SetShown(true) end
    function methods:SetEnabled(enabled) self.enabled = enabled end
    function methods:SetChecked(checked) self.checked = checked end
    function methods:SetAlpha(alpha) self.alpha = alpha end
    function methods:SetFontString(label) self.fontString = label end
    function methods:GetFontString() return self.fontString end
    function methods:GetText() return self.text end
    function methods:GetFont() return "Fonts/FRIZQT__.TTF", 12, "" end
    function methods:SetFont(_, size) self.fontSize = size end
    function methods:IsTruncated() return self.truncated == true end
    function methods:StartMoving() self.startedMoving = (self.startedMoving or 0) + 1 end
    function methods:SetBackdropColor(_, _, _, alpha) self.backdropAlpha = alpha end
    function methods:SetColorTexture(_, _, _, alpha) self.colorAlpha = alpha end
    function methods:SetBackdropBorderColor(_, _, _, alpha) self.borderAlpha = alpha end
    function methods:IsMouseOver() return false end
    function methods:SetHeight(height) self.height = height end
    function methods:GetHeight() return self.height end
    function methods:SetSize(width, height) self.width, self.height = width, height end
    function methods:SetWidth(width) self.width = width end
    function methods:GetWidth() return self.width end
    function methods:SetParent(parent) self.parent = parent end
    function methods:SetScale(scale) self.scale = scale end
    function methods:GetEffectiveScale() return 0.5 end
    function methods:SetPoint(...)
        self.point = {...} self.points = self.points or {} self.points[self.point[1]] = self.point
    end
    function methods:ClearAllPoints() self.point, self.points = nil, {} end
    function methods:GetFrameLevel() return 1 end
    function methods:SetFrameLevel() end

    function methods:Click(mouseButton)
        assert(self.shown and self.enabled ~= false, "Cannot click a hidden or disabled control")
        self.scripts.OnClick(self, mouseButton or "LeftButton")
    end

    function methods:CreateTexture()
        local texture = setmetatable({parent = self}, { __index = methods })
        self.textures = self.textures or {}
        self.textures[#self.textures + 1] = texture
        return texture
    end

    function methods:CreateLine()
        local line = setmetatable({parent = self}, { __index = methods })
        self.lines[#self.lines + 1] = line
        return line
    end

    function methods:SetEndPoint(_, _, x, y)
        self.tipX, self.tipY = x, y
    end

    function methods:CreateFontString()
        local fontString = setmetatable({ shown = true, parent = self }, { __index = methods })
        self.labels[#self.labels + 1] = fontString
        return fontString
    end

    function methods:SetText(value) self.text = value end
    function methods:SetScrollChild(child) self.child = child end
    function methods:GetStringHeight()
        if not self.text or self.text == "" then return 0 end
        local _, lineBreaks = self.text:gsub("\n", "")
        return (self.fontSize or 12) * (1 + lineBreaks)
    end
    function methods:GetStringWidth()
        return #(self.text or "") * (self.fontSize or 12) * 0.5
    end

    function methods:SetShown(shown)
        if self.shown ~= shown then
            self.shown = shown
            local callback = self.scripts and self.scripts[shown and "OnShow" or "OnHide"]
            if callback then callback(self) end
        end
    end

    local function createFrame(_, _, parent, template)
        local frame = setmetatable({ events = {}, scripts = {}, labels = {}, lines = {}, shown = true }, { __index = methods })
        frame.parent = parent
        frame.template = template
        frames[#frames + 1] = frame
        return frame
    end
    local function createFont()
        return setmetatable({}, { __index = methods })
    end
    return frames, createFrame, createFont
end

return mockUI, noOp
