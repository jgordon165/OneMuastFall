-- A tournament won (OpenOMF's cutscene.c, SCENE_TRN_CUTSCENE): the
-- tournament's own BK (NORTH_AM.BK, KATUSHAI.BK, WAR.BK, WORLD.BK) with
-- every animation but the other HARs' (10..20 are one per HAR), END.PSM,
-- and the TRN's ending for your HAR, a page at a time (punch or kick
-- turns it) in yellow at the bottom, or the top in the World Championship.
--
-- The HAR's three bands of 16 colours are stretched to three bands of 32
-- (colours 1..95), as the cutscenes are drawn for them (OpenOMF's
-- palette_set_player_expanded_color); the World Championship's isn't.
--
-- args: { career, on_done }

local Stage   = require("core.stage")
local scenes  = require("core.scenes")
local career  = require("game.career")
local res     = require("game.res")
local text    = require("ui.text")

local M = {}

local TEXT = 0xF8
local WORLD = 4   -- the World Championship's tournament_id

--- 48 colours (144 bytes) -> 96: each band of 16 stretched to 32.
function M.expand(rgb)
    local out = {}
    for band = 0, 2 do
        for i = 0, 31 do
            local pos = i * 15 / 31
            local lo = math.floor(pos)
            local t = pos - lo
            local hi = math.min(lo + 1, 15)
            for k = 1, 3 do
                local a = rgb:byte((band * 16 + lo) * 3 + k)
                local b = rgb:byte((band * 16 + hi) * 3 + k)
                out[#out + 1] = string.char(math.floor((1 - t) * a + t * b + 0.5))
            end
        end
    end
    return table.concat(out)
end

function M:enter(args)
    self.args = args
    local c = args.career
    local trn = c.trn or omf.trn(c.pilot.trn_name)
    self.trn = trn
    self.bk = trn and omf.bk(trn.bk_name)
    self.pages = {}
    local har = c.pilot.har or 0
    local endings = trn and trn.locales[0].endings[har] or {}
    for _, page in ipairs(endings) do
        if page and #page > 0 then self.pages[#self.pages + 1] = page end
    end
    if not self.bk or #self.pages == 0 then args.on_done(); return end
    self.page = 1
    self.world = trn.tournament_id == WORLD
    self.stage = Stage.new(self.bk, {
        startup = function(id)
            if id >= 10 and id <= 20 and id ~= 10 + har then return false end
            return true, false
        end,
    })
    self.stage.no_music = true
    audio.music("END.PSM", true)
    if not self.world then
        -- the HAR's colours, stretched over 1..95
        local rgb = career.color_bytes(omf.altpals() and omf.altpals()[0], c.pilot, c.palette)
        if rgb then
            local wide = M.expand(rgb)
            gfx.set_base(wide:sub(4), 1)
        end
    end
end

function M:leave() self.stage = nil end

local TURN = { "return", "space", "pad_a", "pad_b", "pad_start", "right ctrl", "right shift", "left ctrl",
               "left shift", "escape" }

function M:update(dt)
    if not self.stage then return end
    if input.pressed(table.unpack(TURN)) then
        self.page = self.page + 1
        if self.page > #self.pages then
            audio.music("MENU.PSM", true)
            self.args.on_done()
            return
        end
    end
    self.stage:update(dt)
end

function M:draw()
    if not self.stage then return end
    self.stage:draw()
    local y = self.world and 10 or 160
    text.box(self.pages[self.page] or "", 10, y, 300, 40, { color = TEXT })
end

return M
