-- The one player game's ladder, as the original runs it (MASTER.DAT: the
-- run's setup at 0x4a4d0, the opponent picker at 0x4a618, the opponent's
-- preparation at 0x494bc, the game loop at 0x4bc84):
--
--   * at the start every other pilot is "not yet beaten", and each pilot
--     is dealt a HAR for the whole run from a shuffled set (every HAR once;
--     Kreissack always flies Nova);
--   * the first opponent is the pilot under player 2's cursor on the
--     selection screen (unless that's you), then a random unbeaten one;
--   * when the nine are beaten: Major Kreissack in Nova, in the Stadium.
--     He only fights you on VETERAN or above;
--   * the arena starts random and moves on one every fight;
--   * before each fight the opponent is rebuilt from the original's tables:
--     his POWER / AGILITY / ENDURANCE shifted by the level (-5 PUNCHING BAG,
--     -2 ROOKIE, +2 CHAMPION), and his attack and defence skill:
--       offense = level x 14 + base x (level + 1) / 2 + beaten x level / 2
--       defense = level x 17 + base x (level + 1) / 3 + beaten x level / 2
--     (level 0..4, beaten = pilots out of the way so far, yourself
--     included; 10 against Kreissack), scaled by the level as below.
--     They drive the computer's AI (game/ai.lua), so each win makes the
--     next opponent sharper.

local pilots = require("game.pilots")

local M = {}
M.__index = M

local KREISSACK = pilots.KREISSACK
local NOVA = 10
M.VETERAN = 3   -- the GAMEPLAY level Kreissack asks for (PUNCHING BAG = 1)

-- the original's per-pilot bases for the AI's skill (0x8226c, 0x82278)
local OFFENSE = { [0] = -4, 7, 4, 8, 6, -7, -6, 10, 0, 9, 18 }
local DEFENSE = { [0] = 5, -5, -2, -8, -8, 11, 8, -5, 10, -6, 22 }

--- A new run for `pilot` (0-based); `first` is where player 2's cursor
--- was on the selection screen.
function M.new(pilot, first)
    local self = setmetatable({ pilot = pilot, first = first, fights = 0 }, M)
    self.remaining = {}
    for i = 0, KREISSACK do self.remaining[i] = i ~= pilot end
    -- the HARs, dealt out: a shuffled permutation of the ten, Nova for Kreissack
    self.hars = {}
    for i = 0, 9 do self.hars[i] = i end
    for _ = 1, 150 do
        local a, b = math.random(0, 9), math.random(0, 9)
        self.hars[a], self.hars[b] = self.hars[b], self.hars[a]
    end
    self.hars[KREISSACK] = NOVA
    self.arena = math.random(0, 4)
    return self
end

--- 1 while ordinary opponents are left, "boss" when only Kreissack is,
--- nil when he's beaten too (the game is won).
function M:status()
    for i = 0, 9 do if self.remaining[i] then return 1 end end
    if self.remaining[KREISSACK] then return "boss" end
    return nil
end

--- The next opponent: { pilot, har, arena }, or nil when the game is won.
function M:next()
    local st = self:status()
    if not st then return nil end
    local who
    if st == "boss" then
        who = KREISSACK
    else
        who = self.first
        while not (who and who >= 0 and who <= 9 and self.remaining[who]) do who = math.random(0, 9) end
        self.first = nil   -- after the first, random
    end
    self.arena = (self.arena + 1) % 5
    local arena = who == KREISSACK and 0 or self.arena
    self.current = { pilot = who, har = self.hars[who], arena = arena }
    return self.current
end

function M:beat(pilot)
    self.remaining[pilot] = false
    self.fights = self.fights + 1
end

--- Pilots out of the way, yourself included (the original's count).
function M:beaten()
    if self.current and self.current.pilot == KREISSACK then return 10 end
    local n = 0
    for i = 0, 9 do if not self.remaining[i] then n = n + 1 end end
    return n
end

--- The opponent as he fights at `level` (1 PUNCHING BAG .. 5 CHAMPION):
--- a pilot table for the arena and his AI skill.
function M:opponent(level)
    local id = self.current.pilot
    local base = pilots[id + 1]
    local d = math.max(0, math.min(6, level - 1))   -- the original's 0-based level
    local shift = ({ [0] = -5, -2, 0, 0, 2, 4, 7 })[d]
    local function stat(v) return math.max(0, math.min(25, v + shift)) end
    local p = {}
    for k, v in pairs(base) do p[k] = v end
    p.power, p.agility, p.endurance = stat(base.power), stat(base.agility), stat(base.endurance)

    local beaten = self:beaten()
    local off = d * 14 + OFFENSE[id] * (d + 1) // 2 + beaten * d // 2
    local def = DEFENSE[id] * (d + 1) // 3 + d * 17 + beaten * d // 2
    if d == 0 then off, def = off // 3, def // 3
    elseif d == 1 then off, def = off * 2 // 3, def * 2 // 3
    elseif d == 4 then off, def = off * 3 // 2, def * 3 // 2
    elseif d == 5 then off, def = off * 2 + 20, def * 2 + 20
    elseif d == 6 then off, def = off * 3 + 40, def * 3 + 40 end
    return p, { offense = math.max(1, off), defense = math.max(1, def) }
end

return M
