-- A tournament fight, from the mechlab's ARENA and back (OpenOMF's
-- mechlab ARENA -> vs -> arena -> newsroom -> vs (Plug) -> mechlab):
--
--   the VS screen: the two photos, the opponent's quote, ARENA to go;
--   one round in a random arena, with tournament stats (game/har.lua: HP
--     x1.5, arm / leg power and armor in the damage, speed upgrades in the
--     moves, stun resistance) and the AI at the career's difficulty;
--   the result (M.result): ranks, wins, losses, winnings, the repair bill,
--     Plug's verdict, and the save;
--   the newsroom (the champion's story at rank 1);
--   Plug's financial report; the mechlab.
--
-- Esc on the VS screen goes back to the mechlab; Esc in the fight forfeits.
--
-- After a win a secret pilot whose requirements you met may issue a public
-- challenge (M.find_challenger): after Plug's report the newsroom tells of
-- it and asks; yes goes straight to the VS screen. Destroying a secret
-- pilot one enhancement ahead of you hands it over (enhanced special
-- moves). Beating the champion plays the tournament's cutscene and your
-- HAR's ending (scenes/trn_cutscene.lua) before Plug's report.

local scenes  = require("core.scenes")
local career  = require("game.career")
local economy = require("game.economy")

local M = {}

-- the career's difficulty -> the computer's level (OpenOMF: ALUMINUM ~
-- VETERAN, IRON ~ CHAMPION, STEEL ~ DEADLY, HEAVY METAL ~ ULTIMATE)
M.AI_LEVEL = { [0] = 3, 5, 6, 7 }

-- Plug's lines: ENGLISH.DAT 587 + one of these
M.PLUG = { ENHANCEMENT = 0, FORFEIT = 1, LOSE = 2, WIN = 7, WIN_OK = 10, WIN_BIG = 13, WARNING = 16,
           KICK_OUT = 17, SOLD_UPGRADE = 18 }
M.PLUG_TEXT = 587

local function mechlab()
    scenes.switch(require("scenes.mechlab"))
end

local function side(c, pilot, photo, female, palette)
    return {
        name = pilot.name, har = pilot.har, photo = photo, female = female,
        load_colors = function(alt, slot) career.load_colors(alt, slot, pilot, palette) end,
    }
end

--- The two sides as the VS screen, the arena and the newsroom take them.
function M.sides(c, e)
    local ph, fem = career.player_photo(c)
    local eph, efem = career.enemy_photo(c, e)
    return side(c, c.pilot, ph, fem, c.palette), side(c, e.pilot, eph, efem, e.pilot.palette)
end

--- ARENA: the next opponent, on the VS screen.
function M.start(c)
    local e = career.next_opponent(c)
    if not e then return false end
    M.vs(c, e)
    return true
end

function M.vs(c, e)
    local p1, p2 = M.sides(c, e)
    scenes.switch(require("scenes.vs"), {
        tournament = true,
        p1 = p1, p2 = p2,
        quote = (e.pilot.quotes and e.pilot.quotes[0]) or "",
        on_go = function() M.fight(c, e) end,
        on_back = mechlab,
    })
end

function M.fight(c, e)
    local p1, p2 = M.sides(c, e)
    local arena = math.random(0, 4)
    if (e.pilot.force_arena or 0) > 0 then arena = (e.pilot.force_arena - 1) % 5 end
    local level = M.AI_LEVEL[c.pilot.difficulty or 0] or 3
    local function done(winner, totals, info)
        local res = M.result(c, e, winner == 0, info or {}, totals and totals[1] or 0)
        M.after(c, e, res, arena, info or {})
    end
    scenes.switch(require("scenes.arena"), {
        tournament = true, arena = arena, rounds = 1,
        -- [OG] 0x30cba: points x 50 / 100 / 150 / 200 by the difficulty
        score_multiplier = 50 * ((c.pilot.difficulty or 0) + 1),
        players = {
            { har = c.pilot.har, pilot = c.pilot, photo = p1.photo, load_colors = p1.load_colors, score = 0 },
            { har = e.pilot.har, pilot = e.pilot, photo = p2.photo, load_colors = p2.load_colors,
              ai = level, skill = { offense = e.pilot.offense or 0, defense = e.pilot.defense or 0 } },
        },
        on_done = done,
        -- Esc forfeits: a loss, and Plug calls you a chicken
        on_quit = function(info)
            info = info or {}
            info.forfeit = true
            local res = M.result(c, e, false, info, 0)
            M.report(c, res)
        end,
    })
end

--- What a fight did to the career (MASTER.DAT 0x63bc8, OpenOMF's
--- arena_end for the ranks): returns the report { won, winnings, bonuses,
--- repair, profit, plug, sold, champion, stats }. `info`: { health = { p1 %,
--- p2 % }, hp = { p1, p2 }, hp_max = { p1, p2 }, stats, forfeit }.
function M.result(c, e, won, info, score, rnd)
    rnd = rnd or function(n) return math.random(0, n - 1) end
    local p, ep = c.pilot, e.pilot
    local health = info.health or { 0, 0 }
    local r = { won = won, winnings = 0, stats = info.stats }
    if won then
        -- a ranked opponent swaps ranks with you; secret ones don't count
        if (ep.rank or 0) > 0 then
            p.rank = math.max(1, p.rank - 1)
            for _, o in ipairs(c.enemies) do
                if o.pilot.rank == p.rank then o.pilot.rank = o.pilot.rank + 1; break end
            end
        end
        r.winnings = economy.winnings(p, ep, p.trn_winnings_mult or 1)
    else
        local last = (p.enemies_ex_unranked or 0) + 1
        if p.rank <= (p.enemies_ex_unranked or 0) and (ep.rank or 0) > 0 then
            p.rank = math.min(last, p.rank + 1)
            for _, o in ipairs(c.enemies) do
                if o.pilot.rank == p.rank and o ~= e then o.pilot.rank = o.pilot.rank - 1; break end
            end
        end
    end
    if won then p.wins = (p.wins or 0) + 1; ep.losses = (ep.losses or 0) + 1
    else p.losses = (p.losses or 0) + 1; ep.wins = (ep.wins or 0) + 1 end

    -- the repair bill is the HP your HAR lost, won or lost
    local hp, hp_max = info.hp or {}, info.hp_max or {}
    local max1 = hp_max[1] or 100
    local hp1 = hp[1] or (max1 * (health[1] or 0) // 100)
    r.repair = economy.repair_cost(p, max1, hp1)
    r.bonuses = (score or 0) // 1000
    r.profit = r.bonuses + r.winnings - r.repair
    local warned = p.money < 0
    p.money = p.money + r.profit

    local P = M.PLUG
    if info.forfeit then
        r.plug = P.FORFEIT
    elseif won then
        local pct = health[1] or 0
        if pct >= 70 then r.plug = P.WIN_BIG + rnd(3)
        elseif pct >= 30 then r.plug = P.WIN_OK + rnd(3)
        else r.plug = P.WIN + rnd(3) end
    else
        r.plug = P.LOSE + rnd(5)
    end
    -- destroying a secret pilot one enhancement ahead hands it over
    local har = p.har or 0
    local mine = p.enhancements and p.enhancements[har] or 0
    local theirs = ep.enhancements and ep.enhancements[har] or 0
    if won and (ep.rank or 0) == 0 and info.finish == "destruction" and theirs == mine + 1 then
        p.enhancements = p.enhancements or {}
        p.enhancements[har] = theirs
        r.plug = P.ENHANCEMENT
    end
    -- in debt after any fight: Plug sells an upgrade (and writes off the
    -- rest); with none left a warning, and the second time you're out
    if p.money < 0 then
        r.sold = economy.sell_highest(p)
        if r.sold then
            r.plug = P.SOLD_UPGRADE
            if p.money < 0 then p.money = 0 end
        elseif warned then
            r.plug = P.KICK_OUT
            p.money = 0
            M.exit(c)
        else
            r.plug = P.WARNING
        end
    end
    r.champion = won and p.rank == 1 and (ep.rank or 0) > 0
    -- a secret pilot you beat (or one who fights only once) is gone for
    -- the rest of the tournament (OpenOMF: ranked past everyone)
    if (ep.rank or 0) == 0 and (ep.only_fight_once or (ep.secret and won)) then
        ep.rank = (p.enemies_inc_unranked or #c.enemies) + 1
    end
    if won and not r.champion then r.challenger = M.find_challenger(c, e, info) end
    career.save(c)
    return r
end

-- which requirements a challenger meets, as bits: the stronger match wins
local function req_score(c, beaten, q, health, st, finish)
    local p = c.pilot
    local bits = 0
    local function bit(n, ok) if ok then bits = bits | (1 << n) end end
    bit(0, q.max_rank > 0 and q.max_rank >= p.rank)
    bit(1, q.vitality > 0 and q.vitality <= health)
    bit(2, q.accuracy > 0 and q.accuracy <= (st.ratio or 0))
    bit(3, q.avg_damage > 0 and q.avg_damage <= (st.average or 0))
    bit(4, q.difficulty > 0 and q.difficulty <= (p.difficulty or 0))
    bit(5, q.har > 0 and q.har == p.har)
    bit(6, q.scrap and (finish == "scrap" or finish == "destruction"))
    bit(7, q.destroy and finish == "destruction")
    bit(8, q.enemy > 0 and c.enemies[q.enemy] == beaten)
    return bits
end

--- A secret pilot whose requirements this win met (OpenOMF's newsroom):
--- rank, best rank, vitality %, accuracy %, average damage, difficulty,
--- HAR, a scrap or destruction finish, having beaten a given pilot. After
--- beating a secret pilot only one that requires beating him may follow.
function M.find_challenger(c, beaten, info)
    local p = c.pilot
    local health = (info.health or {})[1] or 0
    local st = (info.stats or {})[1] or {}
    local finish = info.finish
    local best, best_score = nil, -1
    for _, e in ipairs(c.enemies) do
        local q = e.pilot.requires
        if e ~= beaten and (e.pilot.rank or 0) == 0 and q then
            local ok = (q.rank == 0 or q.rank == p.rank)
                and (q.max_rank == 0 or q.max_rank >= p.rank)
                and (q.vitality == 0 or q.vitality <= health)
                and (q.accuracy == 0 or q.accuracy <= (st.ratio or 0))
                and (q.avg_damage == 0 or q.avg_damage <= (st.average or 0))
                and (q.enemy == 0 or c.enemies[q.enemy] == beaten)
                and (q.difficulty == 0 or q.difficulty <= (p.difficulty or 0))
                and (q.har == 0 or q.har == p.har)
                and (not q.scrap or finish == "scrap" or finish == "destruction")
                and (not q.destroy or finish == "destruction")
            local chain = not beaten.pilot.secret or (q.enemy > 0 and c.enemies[q.enemy] == beaten)
            if ok and chain then
                local sc = req_score(c, beaten, q, health, st, finish)
                if sc > best_score then best, best_score = e, sc end
            end
        end
    end
    return best
end

--- Kicked out (or forfeited the tournament): no rank, no tournament.
function M.exit(c)
    local p = c.pilot
    p.rank = 0
    p.trn_name, p.trn_desc, p.trn_image = "", "", ""
end

function M.after(c, e, r, arena, info)
    local p1, p2 = M.sides(c, e)
    local health = info.health or { 0, 0 }
    scenes.switch(require("scenes.newsroom"), {
        tournament = true,
        won = r.won,
        health = r.won and health[1] or health[2],
        p1 = p1, p2 = p2, arena = arena,
        photos = info.photos,
        champion = r.champion,
        on_next = function()
            if r.champion then
                scenes.switch(require("scenes.trn_cutscene"), {
                    career = c, on_done = function() M.report(c, r) end })
            else
                M.report(c, r)
            end
        end,
    })
end

--- The newsroom's challenge: two pages, then "Do you want to fight this
--- challenger?" Yes: the VS screen against him.
function M.challenge(c, e)
    local p1, p2 = M.sides(c, e)
    scenes.switch(require("scenes.newsroom"), {
        tournament = true, won = true, health = 100,
        p1 = p1, p2 = p2, challenger = true,
        on_next = mechlab,
        on_challenge = function(yes)
            if yes then M.vs(c, e) else mechlab() end
        end,
    })
end

--- Plug's financial report on the VS screen, then the mechlab.
function M.report(c, r)
    local ph = career.player_photo(c)
    local p1 = side(c, c.pilot, ph, false, c.palette)
    scenes.switch(require("scenes.vs"), {
        tournament = true,
        p1 = p1,
        report = r,
        on_go = function() if r.challenger then M.challenge(c, r.challenger) else mechlab() end end,
        on_back = function() if r.challenger then M.challenge(c, r.challenger) else mechlab() end end,
    })
end

return M
