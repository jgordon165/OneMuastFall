-- A message box in the game's menu style (ui/menu.lua): the text, then
-- YES / NO or OK. Left/Right pick, Enter / punch / kick choose, Esc is NO
-- (or OK).
--
--   local d = dialog.new(text, { "YES", "NO" })
--   ... in update: local choice = d:update()   -- "YES", "NO", "OK" or nil
--   ... in draw:   d:draw(bk)

local ui   = require("ui.menu")
local text = require("ui.text")

local M = {}
M.__index = M

function M.new(msg, buttons, opts)
    opts = opts or {}
    local self = setmetatable({ msg = msg, buttons = buttons or { "OK" }, sel = 1, w = opts.w or 200 }, M)
    self.lines = #text.wrap(msg, self.w - 16, 1)
    self.h = self.lines * 7 + 30
    self.x = opts.x or (320 - self.w) // 2
    self.y = opts.y or (200 - self.h) // 2
    return self
end

local CONFIRM = { "return", "space", "pad_a", "pad_start", "right ctrl", "right shift", "left ctrl", "left shift" }

function M:update()
    local n = #self.buttons
    if input.pressed("left", "pad_left", "a") then self.sel = (self.sel - 2) % n + 1 end
    if input.pressed("right", "pad_right", "d") then self.sel = self.sel % n + 1 end
    if input.pressed(table.unpack(CONFIRM)) then return self.buttons[self.sel] end
    if input.pressed("escape", "pad_b", "pad_back") then return self.buttons[n] end
end

function M:draw(bk)
    ui.panel(bk, self.x, self.y, self.w, self.h)
    text.box(self.msg, self.x + 8, self.y + 6, self.w - 16, self.lines * 7, { color = ui.COLOR_INACTIVE })
    local n = #self.buttons
    local slot = self.w // n
    for i, b in ipairs(self.buttons) do
        local c = i == self.sel and ui.COLOR_ACTIVE or ui.COLOR_INACTIVE
        local bx = self.x + (i - 1) * slot + (slot - gfx.text_width(b, 0)) // 2
        gfx.text(b, bx, self.y + self.h - 14, c, 0)
    end
end

return M
