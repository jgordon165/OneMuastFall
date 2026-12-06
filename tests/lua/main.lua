-- Lua unit tests: the animation string parser and the stage's tick logic,
-- with stand-ins for the engine's gfx/audio.

local script = require("core.script")
local fails = 0
local function check(c, msg)
    if not c then
        fails = fails + 1
        print("FAIL: " .. msg)
    end
end

-- ---- parser ------------------------------------------------------------------

do
    local sc = script.parse("s3l40A10-bpd63bpn255B5-Z100")
    check(#sc.frames == 3, "three frames")
    check(sc.total == 115, "total ticks")
    local f1 = sc.frames[1]
    check(f1.sprite == 0 and f1.ticks == 10, "frame 1 is A10")
    check(f1.tags.s == 3 and f1.tags.l == 40, "s and l tags")
    check(sc.frames[2].tags.bpd == 63 and sc.frames[2].tags.bpn == 255, "three-letter tags")
    check(sc.frames[3].sprite == 25, "Z is sprite 25")
end

do
    -- "x=" is its own tag (not "x" then "="), and negative values parse
    local sc = script.parse("x=-250A10-x=250B20")
    check(sc.frames[1].tags["x="] == -250, "x= negative")
    check(sc.frames[2].tags["x="] == 250, "x= positive")
    check(sc.frames[1].tags.x == nil, "no stray x tag")
end

do
    -- a tag without a number followed by a number falls back to a shorter tag
    local sc = script.parse("mp1m5A1")
    check(sc.frames[1].tags.mp == 1 and sc.frames[1].tags.m == 5, "mp then m")
    local sc2 = script.parse("brA2")
    check(sc2.frames[1].tags.br == true, "flag tag")
end

do
    -- d loops back
    local sc = script.parse("A5-B5-d1C5")
    check(sc.frames[3].tags.d == 1, "d value")
    check(script.frame_at(sc, 0) == 1 and script.frame_at(sc, 7) == 2 and script.frame_at(sc, 14) == 3, "frame_at")
    check(script.frame_at(sc, 15) == nil, "past the end")
end

do
    -- the invalid lone letters some files have are skipped
    local sc = script.parse("cA3")
    check(#sc.frames == 1 and sc.frames[1].sprite == 0, "invalid tag skipped")
end

-- ---- stage --------------------------------------------------------------------

gfx = setmetatable({}, { __index = function() return function() end end })
audio = setmetatable({ played = {} }, { __index = function() return function() end end })
function audio.sound(id) audio.played[#audio.played + 1] = id end

local Stage = require("core.stage")
do
    local bk = {
        palettes = { [0] = string.rep("\0", 768) }, remaps = {}, sound_table = { [0] = 0, [1] = 5 },
        anims = {
            [1] = { id = 1, start_x = 0, start_y = 0, probability = 0, sprites = {},
                    script = "s1A2-m2mx10my20B3" },
            [2] = { id = 2, start_x = 1, start_y = 1, probability = 0, sprites = {}, script = "A4" },
        },
    }
    local st = Stage.new(bk, { startup = function(id) return id == 1 end })
    check(#st.objects == 1, "one startup object")
    st:step()
    check(#audio.played == 1 and audio.played[1] == 4, "s1 plays sound table[1]-1")
    st:step(); st:step()        -- tick 2: frame B, spawns anim 2
    check(#st.objects == 2, "m spawned an object")
    local o = st.objects[2]
    check(o.x == 11 and o.y == 21, "spawn position is mx/my + start")
    for _ = 1, 10 do st:step() end
    check(#st.objects == 0, "finished objects are removed")
end

do
    local bk = { palettes = { [0] = string.rep("\0", 768) }, remaps = {}, sound_table = {},
                 anims = { [3] = { id = 3, start_x = 0, start_y = 0, probability = 0, sprites = {},
                                   script = "x=0A1-A9-x=100A1" } } }
    local st = Stage.new(bk, { startup = function(id) return true end })
    for _ = 1, 6 do st:step() end
    local o = st.objects[1]
    check(o.x > 40 and o.x < 70, "x= slides between frames (x=" .. tostring(o.x) .. ")")
end

-- ---- fighting ------------------------------------------------------------------------

input = { down = function() return false end, pressed = function() return false end }
do
    local AI = require("game.ai")
    -- "P6321": 1, 2, 3, 6 then punch, held on 6
    local s = AI.inputs_for("P6321", 1)
    check(#s == 6, "ai: motion + button + release")
    check(s[1][1] == "1" and s[2][1] == "2" and s[3][1] == "3" and s[4][1] == "6", "ai: motion order")
    check(s[5][1] == "6" and s[5][2] == true and not s[5][3], "ai: punch on the last direction")
    -- facing left, forward is 4
    local l = AI.inputs_for("K6", -1)
    check(l[1][1] == "4" and l[2][3] == true, "ai: mirrored for a HAR facing left")
    local b = AI.inputs_for("K", 1)
    check(b[1][1] == "5" and b[2][3] == true, "ai: plain kick")
end

do
    local H = require("game.har")
    check(H.flip_input("6", -1) == "4" and H.flip_input("3", -1) == "1" and H.flip_input("8", -1) == "8",
          "har: inputs mirror when facing left")
    check(H.flip_input("6", 1) == "6", "har: unchanged facing right")
end

do
    local control = require("game.control")
    local c = control.scripted({ { "6" }, { "6", true }, { "5", false, true } })
    local d, p, k = c:take()
    check(d == "6" and not p and not k, "scripted controller step 1")
    d, p, k = c:take()
    check(p == true, "scripted controller punch")
    d, p, k = c:take()
    check(k == true and d == "5", "scripted controller kick")
end

do
    -- the keyboard keeps the stick positions passed between two ticks
    local control = require("game.control")
    local held = {}
    input = { down = function(k) return held[k] == true end,
              pressed = function(k) return held[k] == "pressed" end }
    local kb = control.keyboard(1)
    held = { down = true }; kb:poll()                    -- 2
    held = { down = true, right = true }; kb:poll()      -- 3
    held = { right = true, ["return"] = "pressed" }; kb:poll()   -- 6 + punch
    local d, p, k, between = kb:take()
    check(d == "6" and p == true and not k, "keyboard: last stick + punch")
    check(#between == 2 and between[1] == "2" and between[2] == "3", "keyboard: 2, 3 kept for the move buffer")
    local d2, p2, _, b2 = kb:take()
    check(d2 == "6" and not p2 and #b2 == 0, "keyboard: latches cleared after a tick")
end

do
    -- OpenOMF's arena tick: 28 ms at the default speed (5 + 5), 68 ms in a KO slow-down
    local arena = require("scenes.arena")
    check(arena.tick_ms(10) == 28, "arena: 28 ms ticks at speed 5")
    check(arena.tick_ms(0) == 68, "arena: 68 ms in the slow-down")
end

do
    -- the scoreboard file: SCORES.DAT entries round-trip, and new scores
    -- find their place
    local scores = require("game.scores")
    local pages = scores.parse(nil)
    check(#pages == 4 and #pages[1] == 20 and pages[1][1].score == 0, "scores: empty board")
    scores.insert(pages, 2, 1, { score = 1250400, name = "JOEL", har = 2, pilot = 9 })
    scores.insert(pages, 2, 2, { score = 40000, name = "ANGEL", har = 5, pilot = 7 })
    local data = scores.serialize(pages)
    check(#data == 4 * 20 * 24, "scores: 1920 bytes")
    local back = scores.parse(data)
    local e = back[2][1]
    check(e.score == 1250400 and e.name == "JOEL" and e.har == 2 and e.pilot == 9, "scores: round trip")
    check(back[2][2].name == "ANGEL" and back[1][1].score == 0, "scores: other entries")
    check(scores.slot(back, 2, 500000) == 2 and scores.slot(back, 2, 0) == nil, "scores: slot")
    check(scores.slot(back, 2, 2000000) == 1, "scores: a new top score")
    scores.insert(back, 2, 2, { score = 500000, name = "ACE", har = 0, pilot = 0 })
    check(back[2][3].name == "ANGEL" and #back[2] == 20, "scores: entries move down, 20 kept")
end

do
    -- the announcer's scoring
    gfx.text_width = function(s) return #s * 6 end
    package.loaded["game.res"] = { text = function(id)
        return ({ [201] = " CONSECUTIVE HITS", [202] = " HIT COMBO", [203] = "PERFECT ROUND", [204] = "VITALITY",
                  [205] = "SCRAP BONUS", [206] = "DESTRUCTION BONUS" })[id] or ""
    end }
    package.loaded["game.score"] = nil
    local Score = require("game.score")
    check(Score.format(1234567) == "1,234,567" and Score.format(600) == "600", "score: commas")
    check(Score.multiplier(1) == 20 and Score.multiplier(5) == 100 and Score.multiplier(6) == 150
        and Score.multiplier(7) == 200 and Score.multiplier(nil) == 100, "score: multipliers")
    local s = Score.new(1, true, 100, 1000)
    for _ = 1, 5 do s:hit(6) end
    check(s.total == 1000 + 3000, "score: hits x multiplier")
    s:end_combo(100, 100)
    check(#s.texts == 1 and s.texts[1].text == "5 HIT COMBO 12,000", "score: combo callout")
    s:interrupted(100, 100)
    check(#s.texts == 2 and s.texts[2].text == "5 CONSECUTIVE HITS 3,000", "score: consecutive callout")
    s:victory(100, 100, 100)
    check(s.texts[3].text == "PERFECT ROUND 200,000" and s.texts[4].text == "VITALITY 200,000", "score: perfect")
    for _ = 1, 1000 do s:tick() end
    check(not s:busy() and s.total == 4000 + 12000 + 3000 + 400000, "score: callouts land in the total")
    local cpu = Score.new(2, false, 100)
    cpu:hit(6); cpu:hit(6); cpu:end_combo(0, 0)
    check(cpu.total == 0 and cpu.texts[1].text == "2 HIT COMBO", "score: the computer scores nothing")
    local short = Score.new(1, true, 100)
    short:hit(5); short:hit(5); short:hit(5); short:interrupted(0, 0)
    check(#short.texts == 0, "score: three in a row isn't a run")
end

do
    -- the one player ladder (MASTER.DAT's rules)
    package.loaded["game.pilots"] = nil
    local Ladder = require("game.ladder")
    math.randomseed(2097)
    for _ = 1, 20 do
        local me = math.random(0, 9)
        local l = Ladder.new(me, 4)
        local seen, hars = {}, {}
        for i = 0, 9 do hars[l.hars[i]] = true end
        local all = true
        for h = 0, 9 do all = all and hars[h] == true end
        check(all and l.hars[10] == 10, "ladder: every HAR dealt once, Nova for Kreissack")
        local first = l:next()
        check(first.pilot == (me == 4 and first.pilot or 4), "ladder: player 2's pilot first")
        local fights, last_arena, skill = 1, first.arena, -1
        local cur = first
        while cur do
            check(cur.pilot ~= me and not seen[cur.pilot], "ladder: never yourself, never twice")
            seen[cur.pilot] = true
            check(cur.har == l.hars[cur.pilot], "ladder: the pilot's dealt HAR")
            local _, sk = l:opponent(5)
            check(sk.offense >= 1 and sk.defense >= 1, "ladder: skill")
            if cur.pilot == 10 then
                check(fights == 10 and cur.arena == 0 and cur.har == 10, "ladder: Kreissack last, Nova, stadium")
                check(l:beaten() == 10, "ladder: beaten count against Kreissack")
            elseif fights > 1 then
                check(cur.arena == (last_arena + 1) % 5, "ladder: the next arena")
            end
            last_arena = cur.arena
            l:beat(cur.pilot)
            cur = l:next()
            fights = fights + 1
        end
        check(fights == 11 and l:status() == nil, "ladder: 9 pilots and Kreissack, then the end")
    end
    -- the skill grows with each pilot beaten, at a fixed pilot and level
    local l = Ladder.new(0, 1)
    l:next()
    local _, a = l:opponent(4)
    for i = 2, 9 do l.remaining[i] = false end
    local _, b = l:opponent(4)
    check(b.offense > a.offense and b.defense > a.defense, "ladder: opponents sharpen as you win")
    local p0 = l:opponent(1)
    check(p0.power == math.max(0, 13 - 5), "ladder: PUNCHING BAG weakens the pilot")

    -- the newsroom's stories: by result and the winner's health
    package.loaded["game.res"] = { text = function() return "" end }
    package.loaded["scenes.newsroom"] = nil
    local news = require("scenes.newsroom")
    check(news.story(true, 100, 0) == 0 and news.story(true, 60, 2) == 10, "news: wins")
    check(news.story(true, 20, 0) == 12 and news.story(true, 19, 0) == 18, "news: 20% is the line")
    check(news.story(false, 80, 1) == 26 and news.story(false, 0, 2) == 46, "news: losses")
end

do
    -- the tournament economy
    local E = require("game.economy")
    local p = { har = 0, money = 2000, arm_power = 0, leg_power = 0, arm_speed = 0, leg_speed = 0,
                armor = 0, stun_resistance = 0, power = 0, agility = 0, endurance = 0, rank = 11 }
    check(E.upgrade_price(p, "arm_power") == 380 * 1 * 2, "economy: first arm upgrade")
    check(E.upgrade_price(p, "armor") == 380 * 5, "economy: armor costs x5")
    check(E.upgrade(p, "arm_power") and p.money == 1240 and p.arm_power == 1, "economy: buy")
    check(E.upgrade_price(p, "arm_power") == 380 * 3 * 2, "economy: second level")
    p.armor = 5
    check(not E.can_upgrade(p, "armor"), "economy: Jaguar armor tops out at 5")
    check(E.training_price(p, "power") == 50 and E.train(p, "power") and p.power == 1, "economy: training")
    check(E.har_value({ har = 0 }) == 17000, "economy: a bare Jaguar is worth 85%")
    check(E.har_value({ har = 0, arm_power = 2 }) == (20000 + 380 * 1 * 2 + 380 * 3 * 2) * 85 // 100,
          "economy: value counts every level bought")
    check(E.sell_price({ har = 0, armor = 2 }, "armor") == 380 * 3 * 350 // 100, "economy: armor sells for 70%")
    -- Plug's bill: 100 HP lost on a bare Jaguar = 100 x 0.55 x 0.77 x 1.05
    check(E.repair_cost({ har = 0 }, 300, 200) == 44, "economy: repair, bare")
    -- with arm speed 2 and stun 1: S = 26, x (26/37 + 0.77)
    check(E.repair_cost({ har = 3, arm_speed = 2, stun_resistance = 1 }, 300, 0) == 303, "economy: repair, upgraded")
    check(E.format(1234567) == "1,234,567" and E.format(-1500) == "-1,500" and E.format(12) == "12", "economy: format")
    local seq = { 3, 0, 1, 2 }
    local i = 0
    local rnd = function(n) i = i + 1; return (seq[(i - 1) % #seq + 1]) % n end
    local ai = { har = 255, money = 30000, arm_power = 0, leg_power = 0, arm_speed = 0, leg_speed = 0, armor = 0, stun_resistance = 0 }
    E.buy_random_har(ai, rnd)
    check(ai.har ~= 255 and ai.money == 30000 - E.HAR_PRICE[ai.har], "economy: AI buys a HAR")
    E.buy_random_upgrades(ai, rnd)
    local cheapest = math.huge
    for _, u in ipairs(E.UPGRADES) do
        if E.can_upgrade(ai, u.key) then cheapest = math.min(cheapest, E.upgrade_price(ai, u.key)) end
    end
    check(ai.money < cheapest, "economy: AI spends until it can't")
    local C = require("game.career")
    check(C.filename("Ace Pilot!") == "ACE_PILOT_.CHR", "career: save name")
end

do
    -- a tournament's description: the layout tags, then the text
    package.loaded["game.res"] = { text = function() return "" end, bk = function() end }
    package.loaded["scenes.mechlab"] = nil
    local lab = require("scenes.mechlab")
    local d = lab.parse_description("{WIDTH 240}\n{CENTER 202}{VMOVE 53}{SIZE 6}The WAR invitational.\n\nFEE: 5,000k\n{CENTER 160}")
    check(d.width == 240 and d.center == 202 and d.vmove == 53 and d.color == -1, "mechlab: description tags")
    check(d.text == "The WAR invitational.\n\nFEE: 5,000k" and d.x == 82, "mechlab: description text")
    local n = lab.parse_description("{WIDTH 290}\n{VMOVE 63}{SIZE 6}{COLOR 153}Hi")
    check(n.color == 153 and n.x == 15 and n.text == "Hi", "mechlab: centred when no CENTER")
end

do
    -- a tournament result: ranks swap, money and Plug's verdict
    package.loaded["game.career"] = nil
    local C = require("game.career")
    C.save = function() return true end
    package.loaded["game.tournament"] = nil
    local T = require("game.tournament")
    local function pilot(rank, extra)
        local p = { rank = rank, har = 0, money = 1000, wins = 0, losses = 0, arm_power = 0, leg_power = 0,
                    arm_speed = 0, leg_speed = 0, armor = 0, stun_resistance = 0 }
        for k, v in pairs(extra or {}) do p[k] = v end
        return p
    end
    local function career()
        local c = { pilot = pilot(3, { enemies_ex_unranked = 3, trn_rank_money = 10, trn_winnings_mult = 1 }),
                    enemies = { { pilot = pilot(1) }, { pilot = pilot(2) }, { pilot = pilot(4) }, { pilot = pilot(0) } } }
        return c
    end
    local zero = function() return 0 end
    local c = career()
    local r = T.result(c, c.enemies[2], true, { health = { 80, 0 } }, 5000, zero)
    check(c.pilot.rank == 2 and c.enemies[2].pilot.rank == 3 and c.enemies[1].pilot.rank == 1, "tournament: a win swaps ranks")
    check(c.pilot.wins == 1 and c.enemies[2].pilot.losses == 1, "tournament: wins and losses")
    check(r.bonuses == 5 and r.profit == r.bonuses + r.winnings - r.repair and r.plug == T.PLUG.WIN_BIG, "tournament: the report")
    check(c.pilot.money == 1000 + r.profit, "tournament: profit paid")
    c = career()
    T.result(c, c.enemies[4], true, { health = { 50, 0 } }, 0, zero)
    check(c.pilot.rank == 3, "tournament: a secret pilot doesn't move your rank")
    c = career()
    r = T.result(c, c.enemies[2], false, { health = { 0, 50 } }, 0, zero)
    check(c.pilot.rank == 4 and c.enemies[3].pilot.rank == 3 and r.plug == T.PLUG.LOSE, "tournament: a loss drops you one")
    c = career()
    c.pilot.money, c.pilot.armor = -500, 2
    r = T.result(c, c.enemies[2], false, { health = { 0, 50 } }, 0, zero)
    check(r.plug == T.PLUG.SOLD_UPGRADE and r.sold == "LEVEL 2 ARMOR PLATE" and c.pilot.armor == 1, "tournament: Plug sells an upgrade")
    c = career()
    c.pilot.money = -500
    r = T.result(c, c.enemies[2], false, { health = { 0, 50 } }, 0, zero)
    check(r.plug == T.PLUG.KICK_OUT and c.pilot.rank == 0 and c.pilot.money == 0, "tournament: kicked out the second time")
    c = career()
    c.pilot.rank = 2
    r = T.result(c, c.enemies[1], true, { health = { 50, 0 } }, 0, zero)
    check(r.champion and c.pilot.rank == 1 and c.enemies[1].pilot.rank == 2, "tournament: champion")
end

do
    -- secret challengers, enhancements, retiring
    package.loaded["game.career"] = nil
    local C = require("game.career")
    C.save = function() return true end
    package.loaded["game.tournament"] = nil
    local T = require("game.tournament")
    local function req(t)
        local q = { rank = 0, max_rank = 0, vitality = 0, accuracy = 0, avg_damage = 0, difficulty = 0, har = 0,
                    enemy = 0, scrap = false, destroy = false }
        for k, v in pairs(t or {}) do q[k] = v end
        return q
    end
    local function pl(rank, t)
        local p = { rank = rank, har = 0, money = 500, wins = 0, losses = 0, requires = req(),
                    enhancements = { [0] = 0 } }
        for k, v in pairs(t or {}) do p[k] = v end
        return { pilot = p }
    end
    local c = { pilot = { rank = 3, har = 0, money = 500, difficulty = 1, wins = 0, losses = 0,
                          enhancements = { [0] = 0 }, enemies_inc_unranked = 6, enemies_ex_unranked = 4 },
                enemies = { pl(1), pl(2), pl(4),
                            pl(0, { name = "Christian", secret = true, requires = req({ enemy = 2, destroy = true }),
                                    enhancements = { [0] = 1 } }),
                            pl(0, { name = "Jazzy", secret = true, requires = req({ rank = 2, vitality = 50, scrap = true }) }) } }
    local info = { health = { 80, 0 }, stats = { { ratio = 50, average = 10 } }, finish = "scrap" }
    check(T.find_challenger(c, c.enemies[2], info) == nil, "challenger: none without the finish")
    info.finish = "destruction"
    c.pilot.rank = 2
    local ch = T.find_challenger(c, c.enemies[2], info)
    check(ch == c.enemies[4], "challenger: the requirements met")
    -- after beating a secret pilot only one that requires him may follow
    c.enemies[2].pilot.secret = true
    check(T.find_challenger(c, c.enemies[2], info) == c.enemies[4], "challenger: chained to the one beaten")
    c.enemies[3].pilot.secret = true
    check(T.find_challenger(c, c.enemies[3], info) == nil, "challenger: no chain from another secret")
    c.enemies[3].pilot.secret = nil
    -- destroying Christian hands over his enhancement, and he's gone
    local r = T.result(c, c.enemies[4], true, { health = { 60, 0 }, finish = "destruction" }, 0, function() return 0 end)
    check(c.pilot.enhancements[0] == 1 and r.plug == T.PLUG.ENHANCEMENT, "enhancement handed over")
    check(c.enemies[4].pilot.rank == 7, "a beaten secret pilot is retired")
    -- the cutscene's colours: 16 shades stretched to 32
    package.loaded["scenes.trn_cutscene"] = nil
    local cut = require("scenes.trn_cutscene")
    local band = {}
    for i = 0, 15 do band[#band + 1] = string.char(i * 16, 0, 255 - i * 16) end
    local rgb = table.concat(band):rep(3)
    local wide = cut.expand(rgb)
    check(#wide == 96 * 3 and wide:byte(1) == 0 and wide:byte(31 * 3 + 1) == 240, "cutscene: colours stretched")
end

do
    -- the combo breaker and the hit cap (extras)
    package.loaded["game.breaker"] = nil
    local B = require("game.breaker")
    local events = {}
    local function har(x)
        return { x = x, vx = 0, ctx = { combo_breaker = true, hit_cap = 0, event = function(_, k) events[#events + 1] = k end },
                 h = { health = 200, health_max = 200, state = 1, throw_duration = 0, is_grabbed = false } }
    end
    local o, e = har(100), har(130)
    o.enemy = e
    local recovered, cut = false, false
    local function rec() recovered = true end
    local function cutf() cut = true end
    B.hit(o, 30)
    check(not B.available(o), "breaker: one big hit isn't a combo")
    check(not B.try(o, true, true, rec, cutf), "breaker: not yet")
    B.hit(o, 12)
    check(B.available(o), "breaker: two hits for 20%")
    o.h.bk_punch, o.h.bk_kick = 0, 0
    check(not B.try(o, true, false, rec, cutf), "breaker: punch alone does nothing")
    check(B.try(o, false, true, rec, cutf), "breaker: kick within the window breaks")
    check(recovered and cut and e.vx == B.PUSH and B.invincible(o) and events[#events] == "breaker",
          "breaker: free, invincible, attacker shoved")
    B.hit(o, 5); B.hit(o, 5); B.hit(o, 5)
    check(not B.available(o), "breaker: one a combo")
    for _ = 1, math.max(B.FREE, B.INVULN) do B.tick(o, true) end
    check(not B.invincible(o), "breaker: invincibility wears off")
    for _ = 1, 3 do B.hit(o, 1) end
    check(B.available(o), "breaker: a new combo after time on your feet")
    local p = har(0)
    for _ = 1, 3 do B.blocked(p) end
    check(not B.available(p), "breaker: three blocks aren't pinned")
    B.blocked(p)
    check(B.available(p), "breaker: four blocks in a row are")
    p.h.throw_duration = 20
    check(not B.available(p), "breaker: not out of a throw")
    p.ctx.combo_breaker = false
    p.h.throw_duration = 0
    check(not B.available(p), "breaker: off unless chosen")
    check(B.cap(p, 80) == 80, "hit cap: off")
    p.ctx.hit_cap = 15
    check(B.cap(p, 80) == 30 and B.cap(p, 10) == 10, "hit cap: 15% of 200")
end

if fails > 0 then error(fails .. " Lua test(s) failed") end
print("all Lua tests passed")
