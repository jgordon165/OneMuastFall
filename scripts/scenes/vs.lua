-- The VS screen (VS.BK), before every fight of the one and two player
-- games, as the original and OpenOMF's game/scenes/vs.c draw it: the left
-- half of the hangar mirrored onto the right, the two HARs on their
-- gantries (player 2's in its colours), the pilots' portraits at the
-- bottom corners, "CRYSTAL VS. SHIRRO" at the top, a welder and a
-- scientist at work.
--
--   one player: the two pilots' insults (ENGLISH.DAT 749 + 11 x you +
--     him, then 870 + 11 x him + you);
--   two player: player 1 picks the arena (Left/Right or Up/Down), its
--     picture, name and description in a panel;
--   Major Kreissack below VETERAN: "not impressed", and the game ends.
--
-- Punch or kick (Enter, A) starts the fight; Esc asks before leaving a
-- one player game, else goes back.
--
-- Tournament play (game/tournament.lua) shows the pilots' photos and the
-- opponent's quote, and after the fight Plug McEllis's financial report:
-- Plug in the corner with his verdict, your HAR alone in the hangar,
-- winnings, bonuses, repairs, profit and both sides' fight statistics.
--
-- args: { p1 = { pilot, har }, p2 = { pilot, har }, two_player = bool,
--         arena = n, level = GAMEPLAY level, on_go = fn(arena),
--         on_back = fn(), on_quit = fn() (a one player game) }
-- tournament: { tournament = true, p1 = { name, har, photo, load_colors },
--         p2 = {...} (none for the report), quote, report = { winnings,
--         bonuses, repair, profit, plug, sold, stats }, on_go, on_back }

local Stage   = require("core.stage")
local P       = require("core.player")
local scenes  = require("core.scenes")
local res     = require("game.res")
local pilots  = require("game.pilots")
local ladder  = require("game.ladder")
local ui      = require("ui.menu")
local text    = require("ui.text")
local dialog  = require("ui.dialog")

local M = {}

local YELLOW, YELLOW_SHADOW, GREEN = 0xCF, 0xCA, 0xA7
local PANEL_LINE, PANEL_BORDER1, PANEL_BORDER2 = 172, 164, 162   -- MenuBackgroundMeleeVs

local function clean(id) return (res.text(id):gsub("%s+$", "")) end

-- where the welder and scientist stand (OpenOMF's spawn_position):
-- even = left, odd = right; the scientist only uses the top two
local function spot(i, scientist, rnd)
    if i == 0 then
        if scientist then return 90, 80 end
        return ({ 90, 30, 120 })[rnd(3) + 1], 80
    elseif i == 1 then
        if scientist then return 230, 80 end
        return ({ 230, 200, 260 })[rnd(3) + 1], 80
    elseif i == 2 then return 90, 118
    elseif i == 3 then return 230, 118
    elseif i == 4 then return 90, 150
    elseif i == 5 then return 230, 150 end
    return 160, 200
end

function M:enter(args)
    self.args = args
    self.bk = res.bk("VS.BK")
    self.stage = Stage.new(self.bk)
    if not audio.music_playing() then audio.music("MENU.PSM", true) end
    -- spawned things (the welder's sparks) start where their parent is
    local stage = self.stage
    function stage.spawn(st, parent, id, x, y)
        local a = st.bk.anims[id]
        if not a then return end
        local o = st:add(a, (parent and parent.x or 0) + x, (parent and parent.y or 0) + y, Stage.LAYER_MIDDLE, true)
        o.dir = parent and parent.dir or 1
        return o
    end

    -- the right half: the left half, mirrored
    self.mirror = self.bk.background:crop(0, 0, 160, 200)

    -- colours: player 1's HAR at 0..47, player 2's at 48..95
    local alt = omf.altpals()
    alt = alt and alt[0]
    for slot, side in ipairs({ args.p1, args.p2 }) do
        if side.load_colors then side.load_colors(alt, slot - 1)
        elseif side.pilot then pilots.load_colors(alt, slot - 1, pilots[side.pilot + 1]) end
    end
    self.palette_set = true

    -- the welder and the scientist, on different sides and levels
    local rnd = function(n) return math.random(0, n - 1) end
    local sci = rnd(4)
    local wel
    repeat wel = rnd(6)
    until not ((wel % 2) == (sci % 2) or (sci < 2 and wel < 2) or (sci > 1 and wel > 1 and wel < 4))
    if args.report and sci % 2 == 1 then sci = sci - 1 end   -- no right gantry for Plug
    if args.report and wel % 2 == 1 then wel = wel - 1 end
    local sx, sy = spot(sci, true, rnd)
    sx = sx + (sci % 2 == 1 and 50 or -50)
    local s = self.stage:add(self.bk.anims[8], sx, sy, Stage.LAYER_MIDDLE)
    s.dir = sci % 2 == 1 and -1 or 1
    s.repeat_ = true
    local wx, wy = spot(wel, false, rnd)
    local w = self.stage:add(self.bk.anims[7], wx, wy, Stage.LAYER_MIDDLE)
    w.dir = wel % 2 == 1 and -1 or 1
    w.repeat_ = true
    self.stage:flush()

    self.arena = args.arena or 0
    self.kreissack_gate = not args.two_player and not args.tournament and args.p2.pilot == pilots.KREISSACK
        and (args.level or 0) < ladder.VETERAN
    if self.kreissack_gate then
        -- "%s level required to challenge %s"
        local msg = clean(748):gsub("%%s", clean(342 + ladder.VETERAN), 1):gsub("%%s", clean(30), 1)
        self.dialog = dialog.new((msg:gsub("\n%.", ".")), { "OK" }, { y = 40 })
    end
    self.quit = nil
end

function M:leave() self.stage = nil end

local function panel(x, y, w, h)
    for lx = x + 5, x + w - 1, 5 do gfx.line(lx, y, lx, y + h - 1, PANEL_LINE) end
    for ly = y + 4, y + h - 1, 5 do gfx.line(x, ly, x + w - 1, ly, PANEL_LINE) end
    gfx.rect(x + 1, y + 1, w - 1, h - 1, PANEL_BORDER2)
    gfx.rect(x, y, w - 1, h - 1, PANEL_BORDER1)
end

local CONFIRM = { "return", "space", "pad_a", "pad_start", "right ctrl", "right shift", "left ctrl", "left shift" }

function M:update(dt)
    local a = self.args
    if self.dialog then
        if self.dialog:update() then
            self.dialog = nil
            if a.on_quit then a.on_quit() end   -- Kreissack turned you away: the game is over
        end
        self.stage:update(dt)
        return
    end
    if self.quit then
        local c = self.quit:update()
        if c == "YES" then self.quit = nil; a.on_quit(); return end
        if c == "NO" then self.quit = nil end
        self.stage:update(dt)
        return
    end
    if a.report then
        if input.pressed("escape", "pad_back", table.unpack(CONFIRM)) then a.on_go(); return end
        self.stage:update(dt)
        return
    end
    if input.pressed("escape", "pad_back") then
        if a.on_quit then
            self.quit = dialog.new(clean(212), { "YES", "NO" })   -- Are you sure you want to quit this game?
        elseif a.on_back then
            a.on_back()
            return
        end
    end
    if a.two_player then
        local d = 0
        if input.pressed("left", "up", "a", "w", "pad_left", "pad_up") then d = -1 end
        if input.pressed("right", "down", "d", "x", "pad_right", "pad_down") then d = 1 end
        if d ~= 0 then
            self.arena = (self.arena + d) % 5
            audio.sound(19, { pan = 0 })
        end
    end
    if input.pressed(table.unpack(CONFIRM)) then
        a.on_go(self.arena)
        return
    end
    self.stage:update(dt)
end

function M:draw()
    ui.pulse(self.stage.tick // 3)
    local a = self.args
    self.stage:palette()
    gfx.draw(self.bk.background, 0, 0, false, false, true)
    if not a.report then gfx.draw(self.mirror, 160, 0, true, false, true) end

    -- the HARs (animation 5, one sprite per HAR), facing each other
    local hars = self.bk.anims[5].sprites
    local h1, h2 = hars[a.p1.har + 1], a.p2 and hars[a.p2.har + 1]
    if h1 then gfx.draw(h1.img, 160 + h1.x, h1.y) end
    if h2 and not a.report then gfx.draw(h2.img, 160 - h2.x - h2.w, h2.y, true, false, false, nil, 48, 95) end

    for layer = Stage.LAYER_BOTTOM, Stage.LAYER_TOP do
        for _, o in ipairs(self.stage.objects) do if o.layer == layer then P.draw(o) end end
    end
    -- the gantries in front, both sides
    local g = self.bk.anims[11] and self.bk.anims[11].sprites[1]
    if g then
        gfx.draw(g.img, g.x, g.y)
        if not a.report then gfx.draw(g.img, 320 - g.x - g.w, g.y, true) end
    end
    if a.report then self:draw_report(); return end

    -- the portraits (animation 4, by pilot)
    local faces = self.bk.anims[4].sprites
    local f1, f2
    if a.tournament then f1, f2 = a.p1.photo, a.p2.photo
    else f1, f2 = faces[a.p1.pilot + 1], faces[a.p2.pilot + 1] end
    if f1 and f1.img then gfx.draw(f1.img, -10 + f1.x, 150 + f1.y) end
    if f2 and f2.img then gfx.draw(f2.img, 330 - f2.x - f2.w, 150 + f2.y, true) end

    local n1 = a.tournament and a.p1.name or clean(20 + a.p1.pilot)
    local n2 = a.tournament and a.p2.name or clean(20 + a.p2.pilot)
    local title = string.format("%s VS. %s", n1:upper(), n2:upper())
    text.box(title, 0, 3, 320, 6, { color = YELLOW, shadow = YELLOW_SHADOW })

    if a.two_player then
        panel(55, 150, 211, 50)
        local pics = self.bk.anims[3] and self.bk.anims[3].sprites
        local pic = pics and pics[self.arena + 1]
        if pic then gfx.draw(pic.img, 59 + pic.x, 155 + pic.y) end
        text.box(clean(56 + self.arena), 128, 152, 137, 6, { color = GREEN })
        text.box(clean(66 + self.arena), 128, 153, 137, 50, { color = GREEN, valign = "middle" })
    elseif a.tournament then
        text.box(a.quote or "", 100, 145, 150, 55, { color = YELLOW, valign = "middle" })
    elseif self.kreissack_gate then
        text.box(clean(747), 80, 165, 170, 30, { color = YELLOW, valign = "middle" })
    else
        local p1, p2 = a.p1.pilot, a.p2.pilot
        text.box(clean(749 + 11 * p1 + p2), 77, 150, 150, 30, { color = YELLOW, valign = "middle" })
        text.box(clean(870 + 11 * p2 + p1), 110, 170, 150, 30, { color = YELLOW, valign = "middle" })
    end

    if self.dialog then self.dialog:draw(self.bk) end
    if self.quit then self.quit:draw(self.bk) end
end

-- Plug's report (OpenOMF vs.c's vs_render_fight_stats)
local LABEL, VALUE = 0xFE, GREEN

local function money(n)
    local s = tostring(math.floor(math.abs(n))):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return "$ " .. (n < 0 and "-" or "") .. s .. "K"
end

local function column(lines, x, y, w, align, color)
    for i, l in ipairs(lines) do
        text.box(l, x, y + (i - 1) * 7, w, 7, { color = color, align = align })
    end
end

function M:draw_report()
    local r = self.args.report
    -- Plug: happy (sprite 2) with an enhancement or a big win
    local plug = self.bk.anims[2] and self.bk.anims[2].sprites
    local happy = r.plug == 0 or (r.plug >= 13 and r.plug <= 15)
    local ps = plug and plug[happy and 2 or 1]
    if ps then gfx.draw(ps.img, -10 + ps.x, 150 + ps.y) end
    local whine = clean(587 + (r.plug or 2)):gsub("%%s", r.sold or "")
    text.box(whine, 90, 156, 200, 44, { color = YELLOW, shadow = YELLOW_SHADOW, valign = "middle" })

    text.box("FINANCIAL REPORT", 163, 6, 150, 7, { color = VALUE })
    column({ "WINNINGS:", "BONUSES:", "REPAIR COST:", "PROFIT:" }, 94, 16, 150, "right", LABEL)
    column({ money(r.winnings or 0), money(r.bonuses or 0), money(r.repair or 0), money(r.profit or 0) },
        250, 16, 70, "left", VALUE)

    local st = r.stats or { {}, {} }
    local function stat_lines(s)
        return { tostring(s.hits or 0), string.format("%.1f", s.average or 0), tostring(s.failed or 0),
                 (s.ratio or 0) .. "%" }
    end
    local labels = { "HITS LANDED:", "AVERAGE DAMAGE:", "FAILED ATTACKS:", "HIT/MISS RATIO:" }
    text.box("FIGHT\nSTATISTICS", 163, 60, 150, 14, { color = VALUE })
    column(labels, 120, 79, 150, "right", LABEL)
    column(stat_lines(st[1] or {}), 276, 79, 44, "left", VALUE)
    text.box("OPPONENT", 163, 108, 150, 7, { color = VALUE })
    column(labels, 120, 115, 150, "right", LABEL)
    column(stat_lines(st[2] or {}), 276, 115, 44, "left", VALUE)
end

return M
