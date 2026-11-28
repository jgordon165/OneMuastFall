-- The one player game's ending, after Major Kreissack: three scenes, as
-- the original and OpenOMF's game/scenes/cutscene.c play them, to END.PSM.
--
--   END.BK   everyone's ending (ENGLISH.DAT 992), at the top
--   END1.BK  your pilot's face and story (993 + pilot), at the bottom
--   END2.BK  your pilot's last words (1003 + pilot)
--
-- One page per line of the text; punch, kick or Enter turns the page.
-- args: { pilot, on_done }

local Stage  = require("core.stage")
local scenes = require("core.scenes")
local res    = require("game.res")
local text   = require("ui.text")

local M = {}

M.PARTS = {
    { bk = "END.BK",  text = function() return 992 end, x = 10, y = 5, color = 0xF8, start = { [1] = true } },
    { bk = "END1.BK", text = function(p) return 993 + p end, x = 10, y = 157, color = 0xFD, start = { [1] = true },
      face = true },
    { bk = "END2.BK", text = function(p) return 1003 + p end, x = 10, y = 160, color = 0xF8,
      start = { [1] = true, [11] = true } },
}

local function pages(s)
    local out = {}
    for line in (s .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then out[#out + 1] = line end
    end
    if #out == 0 then out[1] = "" end
    return out
end

function M:enter(args)
    self.args = args
    self.part = args.part or 1
    local part = M.PARTS[self.part]
    self.bk = res.bk(part.bk)
    self.stage = Stage.new(self.bk, {
        random_spawns = true,
        startup = function(id) if part.start[id] then return true, false end end,
    })
    if self.part == 1 then audio.music("END.PSM", true) end
    if part.face then
        -- the pilot's face (animation 3, drawn in draw) and its effects
        -- (animation 10 + pilot)
        local fx = self.bk.anims[10 + args.pilot]
        if fx then self.stage:add(fx, 0, 0, Stage.LAYER_TOP) end
        self.stage:flush()
    end
    self.pages = pages(res.text(part.text(args.pilot)))
    self.page = 1
end

function M:leave() self.stage = nil end

local TURN = { "return", "space", "escape", "pad_a", "pad_start", "right ctrl", "right shift", "left ctrl", "left shift" }

function M:update(dt)
    if input.pressed(table.unpack(TURN)) then
        if self.page < #self.pages then
            self.page = self.page + 1
        elseif self.part < #M.PARTS then
            scenes.switch(M, { pilot = self.args.pilot, on_done = self.args.on_done, part = self.part + 1 })
            return
        else
            self.args.on_done()
            return
        end
    end
    self.stage:update(dt)
end

function M:draw()
    local part = M.PARTS[self.part]
    self.stage:palette()
    gfx.draw(self.bk.background, 0, 0, false, false, true)
    if part.face then
        -- the pilot's face, under its effects
        local face = self.bk.anims[3] and self.bk.anims[3].sprites[self.args.pilot + 1]
        if face then gfx.draw(face.img, face.x, face.y) end
    end
    self.stage:draw(true)
    text.box(self.pages[self.page], part.x, part.y, 300, 200 - part.y, { color = part.color })
end

return M
