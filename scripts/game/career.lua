-- A tournament pilot's career: the save (a .CHR file in the preferences
-- folder, in the original's format, formats/chr.h), a new pilot, and
-- entering a tournament.
--
-- A career is the table omf.chr_decode makes:
--   pilot     the player (name, money, rank, HAR and upgrades, stats,
--             colours, the tournament's name / title / PIC, difficulty)
--   enemies   { { pilot, trn_index } }: each opponent's state in this
--             tournament (name, wins, losses, rank, HAR, upgrades, money);
--             the rest of each (AI, quotes, photo, requirements) comes
--             from the TRN when the career is loaded (career.trn)
--   palette   the HAR's 48 colours; photo: the pilot's photo
-- plus, once loaded: trn (omf.trn of the tournament), file (the save's name).

local economy = require("game.economy")

local M = {}

M.LAST = "career.cfg"   -- which pilot was played last
M.START_MONEY = 2000
M.TOURNAMENTS = { "NORTH_AM.TRN", "KATUSHAI.TRN", "WAR.TRN", "WORLD.TRN" }
M.DIFFICULTY = { [0] = 444, 445, 446, 447 }   -- ENGLISH.DAT: ALUMINUM, IRON, STEEL, HEAVY METAL

--- NAME.CHR, as the original names saves: letters and digits, the rest _.
function M.filename(name)
    return (name:upper():gsub("[^%w]", "_")) .. ".CHR"
end

-- the AI pilots' and the tournament's own fields, from the TRN
local MERGE = { "pilot_id", "force_arena", "difficulty", "movement", "enhancements", "secret", "only_fight_once",
                "requires", "attitude", "ai", "learning", "forget", "photo", "quotes", "trn_rank_money",
                "trn_winnings_mult", "palette" }

function M.attach_trn(c)
    local name = c.pilot.trn_name
    if not name or name == "" then return end
    local trn = omf.trn(name)
    if not trn then return end
    c.trn = trn
    for _, e in ipairs(c.enemies) do
        local src = trn.enemies[(e.trn_index or 0) + 1]
        if src then
            -- not in the save's 43 bytes: always the TRN's
            for _, k in ipairs(MERGE) do
                if src[k] ~= nil then e.pilot[k] = src[k] end
            end
        end
    end
end

--- Every saved pilot: { file, career }
function M.list()
    local out = {}
    for _, f in ipairs(sys.saves(".CHR")) do
        local data = sys.load(f)
        local c = data and omf.chr_decode(data)
        if c then
            c.file = f
            out[#out + 1] = { file = f, career = c }
        end
    end
    table.sort(out, function(a, b) return a.career.pilot.name < b.career.pilot.name end)
    return out
end

function M.load(file)
    local data = sys.load(file)
    if not data then return nil, file .. ": not found" end
    local c, err = omf.chr_decode(data)
    if not c then return nil, err end
    c.file = file
    M.attach_trn(c)
    return c
end

function M.save(c)
    c.file = c.file or M.filename(c.pilot.name)
    local ok = sys.save(c.file, omf.chr_encode(c))
    sys.save(M.LAST, c.file)
    return ok
end

function M.delete(file)
    sys.remove(file)
    if sys.load(M.LAST) == file then sys.remove(M.LAST) end
end

function M.last()
    local f = sys.load(M.LAST)
    if f and f ~= "" then return M.load(f) end
end

--- A new pilot: 2,000K and a Jaguar, no tournament yet.
function M.new(name, photo, difficulty)
    return {
        pilot = {
            name = name:upper():sub(1, 17), money = M.START_MONEY, har = 0, rank = 0,
            wins = 0, losses = 0,
            arm_power = 0, leg_power = 0, arm_speed = 0, leg_speed = 0, armor = 0, stun_resistance = 0,
            power = 0, agility = 0, endurance = 0, offense = 0, defense = 0,
            color1 = 16, color2 = 16, color3 = 16,   -- 16: no colours chosen yet
            difficulty = difficulty or 0, photo = photo or 0, is_player = true,
            trn_name = "", trn_desc = "", trn_image = "",
            enemies_inc_unranked = 0, enemies_ex_unranked = 0,
            winnings = 0, total_value = 0, har_trades = 0,
        },
        enemies = {},
        extra = string.rep("\0", 20),
        unknown_b = 0,
        photo = { pic = "PLAYERS.PIC", index = photo or 0 },
    }
end

--- Enters the tournament `trn_file`: pays its fee, ranks its pilots (the
--- secret ones stay unranked) and puts you at the bottom; the pilots
--- without a HAR buy one, and they all spend the rest on upgrades.
function M.enter(c, trn_file, rnd)
    rnd = rnd or function(n) return math.random(0, n - 1) end
    local trn = assert(omf.trn(trn_file))
    local p = c.pilot
    p.money = math.max(0, p.money - trn.registration_fee)
    c.enemies = {}
    local ranked = 0
    for i, src in ipairs(trn.enemies) do
        local e = {}
        for k, v in pairs(src) do e[k] = v end
        e.raw = nil
        if src.secret then
            e.rank = 0
        else
            ranked = ranked + 1
            e.rank = ranked
        end
        if e.har == 255 then economy.buy_random_har(e, rnd) end
        economy.buy_random_upgrades(e, rnd)
        e.wins, e.losses = 0, 0
        c.enemies[i] = { pilot = e, trn_index = i - 1 }
    end
    p.enemies_inc_unranked = #trn.enemies
    p.enemies_ex_unranked = ranked
    p.rank = ranked + 1
    p.trn_rank_money = economy.rank_money(p, ranked, trn.assumed_initial_value)
    p.trn_winnings_mult = trn.winnings_multiplier
    p.trn_name = trn_file
    p.trn_desc = trn.locales[0].title
    p.trn_image = trn.pic_file
    c.trn = trn
    return c
end

--- The opponent ranked just above you (nil at the top).
function M.next_opponent(c)
    local want = c.pilot.rank - 1
    if want < 1 then return nil end
    for i, e in ipairs(c.enemies) do
        if e.pilot.rank == want then return e, i end
    end
end

--- Loads a pilot's HAR colours into player slot `slot` (0: 0..47, 1:
--- 48..95): their three ALTPALS bands, or `palette` (48 colours, from the
--- save or the TRN) while no colours are chosen (16).
--- A pilot's HAR colours as 48 RGB triples (144 bytes): each band from
--- ALTPALS, or from `palette` (the save's or the TRN's) while that band's
--- colour isn't chosen (16).
function M.color_bytes(altpal, pilot, palette)
    local pal = palette or pilot.palette
    local out = {}
    for band, col in ipairs({ pilot.color1 or 16, pilot.color2 or 16, pilot.color3 or 16 }) do
        if altpal and col < 16 then
            out[band] = altpal:sub(col * 48 + 1, (col + 1) * 48)
        elseif pal and #pal >= band * 48 then
            out[band] = pal:sub((band - 1) * 48 + 1, band * 48)
        else
            return nil
        end
    end
    return table.concat(out)
end

--- Loads a pilot's HAR colours into player slot `slot` (0: 0..47, 1:
--- 48..95).
function M.load_colors(altpal, slot, pilot, palette)
    local rgb = M.color_bytes(altpal, pilot, palette)
    if rgb then gfx.set_base(rgb, slot * 48) end
end

local pics = {}
local function pic(name)
    if not name or name == "" then return nil end
    name = name:upper()
    if pics[name] == nil then pics[name] = omf.pic(name) or false end
    return pics[name] or nil
end

--- The player's photo (a sprite) and whether she's female.
function M.player_photo(c)
    local entry = (pic("PLAYERS.PIC") or {})[c.pilot.photo or (c.photo and c.photo.index) or 0]
    local sprite = (c.photo and c.photo.img) and c.photo or (entry and entry.sprite)
    return sprite, entry and entry.sex == 1 or false
end

--- An opponent's photo from the tournament's PIC, and whether she's female.
function M.enemy_photo(c, e)
    local trn = c.trn
    local entry = trn and (pic(trn.pic_file) or {})[e.pilot.photo or 0]
    return entry and entry.sprite, entry and entry.sex == 1 or false
end

--- Money as the game shows it: "$ 1,500K".
function M.money(n) return "$ " .. economy.format(n) .. "K" end

return M
