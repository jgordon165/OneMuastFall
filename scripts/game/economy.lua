-- Tournament money: HAR and upgrade prices, a pilot's value, winnings.
-- Money is in thousands of credits ("1,500K").
--
-- [OG] = found in MASTER.DAT (docs/tournament.md); the rest follows OpenOMF
-- (game/scenes/mechlab/har_economy.c) until checked against the original.

local M = {}

-- [OG] 0x81d2c
M.HAR_PRICE = { [0] = 20000, 36000, 26000, 28000, 29000, 32000, 25000, 30000, 24000, 22000, 75000 }
-- [OG] 0x81fe4
M.UPGRADE_BASE = { [0] = 380, 400, 350, 400, 500, 330, 420, 370, 450, 360, 700 }
-- [OG] 0x82010
M.LEVEL_MULT = { [0] = 0, 1, 3, 7, 12, 18, 30, 50, 75, 120 }
-- [OG] 0x81e04, stored / 10: the POWER / AGILITY / ENDURANCE courses, by the level you're going to
M.TRAINING = { 5, 8, 12, 18, 24, 30, 45, 60, 80, 110, 150, 250, 400, 700, 1000, 1400, 2000, 2800, 4000,
               5500, 7500, 10000, 14000, 20000, 30000 }
M.MAX_TRAINING = #M.TRAINING   -- 25

-- the six upgrades, their price factor and (OpenOMF) the most each HAR takes
M.UPGRADES = {
    { key = "arm_power",       factor = 2, max = { [0] = 5, 5, 9, 8, 4, 6, 6, 5, 5, 6, 7 } },
    { key = "leg_power",       factor = 2, max = { [0] = 6, 6, 8, 4, 5, 7, 5, 7, 6, 7, 7 } },
    { key = "arm_speed",       factor = 2, max = { [0] = 6, 8, 4, 6, 9, 7, 8, 6, 9, 6, 7 } },
    { key = "leg_speed",       factor = 2, max = { [0] = 8, 9, 5, 6, 8, 8, 7, 6, 7, 5, 6 } },
    { key = "armor",           factor = 5, max = { [0] = 5, 7, 7, 8, 6, 8, 6, 9, 6, 6, 7 } },
    { key = "stun_resistance", factor = 3, max = { [0] = 8, 6, 8, 6, 7, 6, 6, 7, 7, 7, 6 } },
}
M.UPGRADE = {}
for _, u in ipairs(M.UPGRADES) do M.UPGRADE[u.key] = u end

-- [OG] 0x82398: the bonus by your rank
M.RANK_BONUS = { 500, 200, 160, 120, 100, 90, 80, 70, 60, 55, 50, 45, 40, 35, 30, 25, 20,
                 17, 15, 14, 13, 12, 11, 11, 10, 9, 8, 8, 7, 7, 6, 6, 5, 0 }

function M.can_upgrade(p, key)
    local u = M.UPGRADE[key]
    return (p[key] or 0) < (u.max[p.har] or 0)
end

--- The price of the next level of `key` on p's HAR.
function M.upgrade_price(p, key)
    local u = M.UPGRADE[key]
    return M.UPGRADE_BASE[p.har] * (M.LEVEL_MULT[(p[key] or 0) + 1] or 0) * u.factor
end

function M.upgrade(p, key)
    local price = M.upgrade_price(p, key)
    if not M.can_upgrade(p, key) or p.money < price then return false end
    p.money = p.money - price
    p[key] = p[key] + 1
    return true
end

--- The price of the next POWER / AGILITY / ENDURANCE course.
function M.training_price(p, stat)
    local next = (p[stat] or 0) + 1
    if next > M.MAX_TRAINING then return nil end
    return M.TRAINING[next] * 10
end

function M.train(p, stat)
    local price = M.training_price(p, stat)
    if not price or p.money < price then return false end
    p.money = p.money - price
    p[stat] = p[stat] + 1
    return true
end

--- What the HAR and its upgrades are worth (OpenOMF's update_total_value:
--- 70% of what was paid).
function M.har_value(p)
    local v = M.HAR_PRICE[p.har] or 0
    for _, u in ipairs(M.UPGRADES) do
        for lvl = 1, (p[u.key] or 0) - 1 do
            v = v + M.UPGRADE_BASE[p.har] * M.LEVEL_MULT[lvl] * u.factor
        end
    end
    return v * 70 // 100
end

--- A trade-in: 70% of the HAR and its upgrades (OpenOMF's trade value).
function M.trade_value(p)
    local v = M.HAR_PRICE[p.har] or 0
    for _, u in ipairs(M.UPGRADES) do
        for lvl = 1, (p[u.key] or 0) do
            v = v + M.UPGRADE_BASE[p.har] * M.LEVEL_MULT[lvl] * u.factor
        end
    end
    return v * 70 // 100
end

--- Buys a HAR the pilot can afford at random (an opponent with HAR 255).
function M.buy_random_har(p, rnd)
    local can = {}
    for h = 0, 9 do if p.money >= M.HAR_PRICE[h] then can[#can + 1] = h end end
    if #can == 0 then p.har = 0; return end
    p.har = can[rnd(#can) + 1]
    p.money = p.money - M.HAR_PRICE[p.har]
end

--- Spends what's left on random upgrades.
function M.buy_random_upgrades(p, rnd)
    while true do
        local can = {}
        for _, u in ipairs(M.UPGRADES) do
            if M.can_upgrade(p, u.key) and p.money >= M.upgrade_price(p, u.key) then can[#can + 1] = u.key end
        end
        if #can == 0 then return end
        M.upgrade(p, can[rnd(#can) + 1])
    end
end

local function rank_scale(rank)
    local r = rank - 1
    local a, b = r * 0.1 + 1.0, r * 0.2 + 1.0
    return b * a * a
end

--- The winner's purse for beating `loser` (OpenOMF's calculate_winnings;
--- the rank bonus table is the original's).
function M.winnings(winner, loser, multiplier)
    winner.total_value = M.har_value(winner)
    loser.total_value = M.har_value(loser)
    local adjusted = winner.total_value - M.HAR_PRICE[0] * 85 // 100 - 500
    local loser_value = (loser.total_value + loser.money) / 45.0 + (loser.winnings or 0)
    local w = loser_value + adjusted / rank_scale(math.max(1, winner.rank)) / 30.0
    w = w + (winner.trn_rank_money or 0) * (M.RANK_BONUS[math.max(1, winner.rank)] or 5)
    return math.floor(w * 0.7 * (multiplier or 1))
end

--- The money the tournament pays per rank (OpenOMF's sd_chr_from_trn).
function M.rank_money(p, ranked, assumed_initial_value)
    local total = M.trade_value(p) + p.money + M.HAR_PRICE[0] * 85 // 100
    local extra = math.floor((total - assumed_initial_value) / 320 / 0.6)
    extra = math.max(0, math.min(1500, extra))
    return (ranked + 10) * 0.5 + extra // 15
end

--- Plug's repair bill (OpenOMF's arena_end, which calls its own formula
--- a placeholder; MASTER.DAT's is still to be traced): a win costs the
--- damage taken as a share of 1% of the HAR's trade value, a loss all of it.
function M.repair_cost(p, won, health_pct)
    local v = M.trade_value(p) // 100
    if won then return math.floor((1 - (health_pct or 100) / 100) * v) end
    return v
end

M.SOLD_NAMES = { arm_power = "ARM POWER", arm_speed = "ARM SPEED", leg_power = "LEG POWER",
                 leg_speed = "LEG SPEED", stun_resistance = "STUN RES.", armor = "ARMOR PLATE" }

--- In debt after a loss, Plug sells the priciest upgrade for 85% of its
--- level's price (OpenOMF's sell_highest_value_upgrade). Returns what he
--- sold ("LEVEL 3 ARM POWER"), or nil.
function M.sell_highest(p)
    local best, key = 0, nil
    for _, k in ipairs({ "arm_power", "arm_speed", "leg_power", "leg_speed", "stun_resistance", "armor" }) do
        local price = M.UPGRADE_BASE[p.har] * (M.LEVEL_MULT[p[k] or 0] or 0) * M.UPGRADE[k].factor
        if price > best then best, key = price, k end
    end
    if not key then return nil end
    p.money = p.money + math.floor(best * 0.85)
    local sold = string.format("LEVEL %d %s", p[key] + 1, M.SOLD_NAMES[key])
    p[key] = p[key] - 1
    return sold
end

--- 1,234
function M.format(n)
    local s = tostring(math.floor(n))
    local neg = s:sub(1, 1) == "-"
    if neg then s = s:sub(2) end
    s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (neg and "-" or "") .. s
end

return M
