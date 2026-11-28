-- The tournament menus (MECHLAB.BK): a sheet of buttons drawn in the
-- bottom panel and the "hand of doom" (animation 29) that slides to the
-- button you pick and punches it, as OpenOMF's gui/trn_menu.c and
-- spritebutton.c do.
--
--   - the sheet is one sprite of animation 1; each button is a sprite of
--     another animation, drawn only while pressed (10 ticks) or, dimmed,
--     when disabled;
--   - the d-pad moves to the nearest button that way (by the buttons'
--     edges and centres, as trn_menu's find_next_button);
--   - punch / kick / Enter / A presses; Esc / B goes back.
--
-- local m = labmenu.new(bk, {
--     sheet = 2,                    -- sprite of animation 1
--     anim = 8,                     -- the buttons' animation
--     buttons = { { label = "ARENA", valign = "top", vertical = false,
--                   pad = { top, left }, enabled = fn() -> bool,
--                   on = fn(), hint = string or fn() -> string,
--                   on_focus = fn() (an arrow: runs when the hand gets
--                   there, and the hand goes back to button 1) } },
--     title = { text, x, y, w, h },
-- })
-- m:update() -> "back" on Esc; m:draw(); m:hint()

local text = require("ui.text")

local M = {}
M.__index = M

M.TEXT = 0xAB          -- TEXT_TRN_BLUE
M.TEXT_ACTIVE = 0xFF
M.TEXT_DISABLED = 0xC0
M.TITLE = 0xFE         -- TEXT_MEDIUM_GREEN

local HAND = { 1, 2, 3, 4, 5, 4, 3, 2 }   -- A2-B2-C2-D2-E5-D2-C2-B2
local HAND_TICKS = { 2, 2, 2, 2, 5, 2, 2, 2 }

local CONFIRM = { "return", "space", "pad_a", "pad_start", "right ctrl", "right shift", "left ctrl",
                  "left shift" }
M.CONFIRM = CONFIRM

function M.new(bk, def)
    local self = setmetatable({ bk = bk, def = def, sel = def.start or 1, flash = {}, tick = 0 }, M)
    local sheet = bk.anims[1].sprites[(def.sheet or 2) + 1]
    self.sheet = sheet
    self.buttons = {}
    local sprites = bk.anims[def.anim].sprites
    for i, b in ipairs(def.buttons) do
        local s = sprites[i]
        local btn = setmetatable({ s = s, x = s.x, y = s.y, w = s.w, h = s.h }, { __index = b })
        self.buttons[i] = btn
    end
    if not self:enabled(self.sel) then self.sel = self:first_enabled() or 1 end
    local c = self:center(self.sel)
    self.hand = { x = c.x, y = c.y, from = nil, to = nil, t = 1, frame = 0, play = false }
    return self
end

function M:enabled(i)
    local b = self.buttons[i]
    return b and (b.enabled == nil or b.enabled())
end

function M:first_enabled()
    for i = 1, #self.buttons do if self:enabled(i) then return i end end
end

function M:center(i)
    local b = self.buttons[i]
    return { x = b.x + b.w // 2, y = b.y + b.h // 2 }
end

local function dist(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

--- The nearest selectable button in direction d ("left"/"right"/"up"/"down").
function M:find(d)
    local cur = self.buttons[self.sel]
    local best, bi = math.huge, nil
    for i, t in ipairs(self.buttons) do
        if i ~= self.sel and self:enabled(i) then
            local dd
            if d == "left" and t.x < cur.x then
                dd = dist(t.x + t.w, t.y + t.h / 2, cur.x, cur.y + cur.h / 2)
            elseif d == "right" and t.x > cur.x then
                dd = dist(t.x, t.y + t.h / 2, cur.x + cur.w, cur.y + cur.h / 2)
            elseif d == "up" and t.y < cur.y then
                dd = dist(t.x + t.w / 2, t.y + t.h / 2, cur.x + cur.w / 2, cur.y + cur.h / 2)
            elseif d == "down" and t.y > cur.y then
                dd = dist(t.x + t.w / 2, t.y + t.h / 2, cur.x + cur.w / 2, cur.y + cur.h / 2)
            end
            if dd and dd < best then best, bi = dd, i end
        end
    end
    return bi
end

function M:select(i)
    if not i or i == self.sel then return false end
    self.sel = i
    local c = self:center(i)
    self.hand.from = { x = self.hand.x, y = self.hand.y }
    self.hand.to = c
    self.hand.t = 0
    local b = self.buttons[i]
    if b.on_focus then
        b.on_focus()
        self.flash[i] = 10
        self.returning = true
    end
    return true
end

function M:hint()
    local b = self.buttons[self.sel]
    if not b then return nil end
    if type(b.hint) == "function" then return b.hint() end
    return b.hint
end

function M:press()
    local b = self.buttons[self.sel]
    if not b or not self:enabled(self.sel) then return end
    self.flash[self.sel] = 10
    self.hand.play, self.hand.frame, self.hand.ft = true, 1, 0
    audio.sound(19, { pan = 0 })
    if b.on_focus then b.on_focus() end
    if b.on then b.on() end
end

local DIRS = {
    left = { "left", "pad_left" }, right = { "right", "pad_right" },
    up = { "up", "pad_up" }, down = { "down", "pad_down" },
}

--- One frame of input; ticks are advanced by step(). Returns "back" on Esc.
function M:update()
    if not self:enabled(self.sel) then
        local f = self:first_enabled()
        if f then self.sel = f; local c = self:center(f); self.hand.x, self.hand.y = c.x, c.y end
    end
    for d, keys in pairs(DIRS) do
        if input.pressed(table.unpack(keys)) then
            if self:select(self:find(d)) then audio.sound(19, { pan = 0 }) end
        end
    end
    if input.pressed(table.unpack(CONFIRM)) then self:press() end
    if input.pressed("escape", "pad_b", "pad_back") then return "back" end
end

--- One 10 ms tick: the hand's slide (5% a tick) and punch, the flashes.
function M:step()
    self.tick = self.tick + 1
    for i, n in pairs(self.flash) do self.flash[i] = n > 1 and n - 1 or nil end
    local h = self.hand
    if h.to then
        h.t = h.t + 0.05
        if h.t >= 1 then
            h.x, h.y, h.to = h.to.x, h.to.y, nil
            if self.returning then
                self.returning = false
                self:select(1)
            end
        else
            h.x = math.floor(h.from.x + (h.to.x - h.from.x) * h.t)
            h.y = math.floor(h.from.y + (h.to.y - h.from.y) * h.t)
        end
    end
    if h.play then
        h.ft = h.ft + 1
        if h.ft >= HAND_TICKS[h.frame] then
            h.ft = 0
            h.frame = h.frame + 1
            if h.frame > #HAND then h.play, h.frame = false, 0 end
        end
    end
end

local function draw_label(b, color)
    local label = b.label
    if not label or label == "" then return end
    local pad = b.pad or {}
    if b.vertical then
        -- one letter a row, centred
        local n = #label
        local y = b.y + (pad.top or 0) + (b.h - n * 7) // 2
        for k = 1, n do
            local ch = label:sub(k, k)
            gfx.text(ch, b.x + (b.w - gfx.text_width(ch, 1)) // 2, y + (k - 1) * 7, color, 1)
        end
        return
    end
    local x, w = b.x + (pad.left or 0), b.w - (pad.left or 0)
    local top = b.y + (pad.top or 0)
    if b.valign == "top" then
        text.box(label, x, top + 1, w, b.h, { color = color })
    else
        text.box(label, x, top, w, b.h - (pad.top or 0), { color = color, valign = "middle" })
    end
end

function M:draw()
    local sh = self.sheet
    if sh then gfx.draw(sh.img, sh.x, sh.y) end
    for i, b in ipairs(self.buttons) do
        local en = self:enabled(i)
        local color = M.TEXT
        if not en then
            gfx.draw(b.s.img, b.x, b.y, false, false, false, nil, 5, 0x5F)   -- video_draw_offset(5, 0x5F)
            color = M.TEXT_DISABLED
        elseif self.flash[i] then
            gfx.draw(b.s.img, b.x, b.y)
            color = M.TEXT_ACTIVE
        end
        draw_label(b, color)
    end
    local t = self.def.title
    if t then text.box(t[1], t[2], t[3], t[4], t[5], { color = M.TITLE, valign = "middle" }) end
    local hand = self.bk.anims[29]
    if hand then
        local s = hand.sprites[HAND[self.hand.frame] or 1]
        if s then gfx.draw(s.img, self.hand.x + s.x, self.hand.y + s.y) end
    end
end

return M
