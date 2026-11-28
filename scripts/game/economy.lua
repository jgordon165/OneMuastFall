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

--- What the HAR and its upgrades are worth: 85% of its price and of every
--- upgrade level bought. [OG] MASTER.DAT's 0x3c764 (OpenOMF: 70%, and
--- one level short).
function M.har_value(p)
    local v = M.HAR_PRICE[p.har] or 0
    for _, u in ipairs(M.UPGRADES) do
        for lvl = 1, (p[u.key] or 0) do
            v = v + M.UPGRADE_BASE[p.har] * M.LEVEL_MULT[lvl] * u.factor
        end
    end
    return v * 85 // 100
end

--- A trade-in is worth the same.
M.trade_value = M.har_value

--- What an upgrade's current level sells back for: 70% of its price
--- (factor x 70 / 100, in integers). [OG] 0x3c764 (OpenOMF: 85%)
function M.sell_price(p, key)
    local lvl = p[key] or 0
    if lvl <= 0 then return 0 end
    return M.UPGRADE_BASE[p.har] * M.LEVEL_MULT[lvl] * (M.UPGRADE[key].factor * 70) // 100
end

function M.sell(p, key)
    local price = M.sell_price(p, key)
    if price <= 0 then return false end
    p.money = p.money + price
    p[key] = p[key] - 1
    return true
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

-- (1 + 0.1 (rank - 1)) squared (the first factor rounded to a float) x
-- (1 + 0.2 (rank - 1))
local function rank_scale(rank)
    local r = rank - 1
    local a = r * 0.1 + 1.0
    local af = string.unpack("f", string.pack("f", a))
    return af * a * (r * 0.2 + 1.0)
end

local function trunc(x) return x < 0 and -math.floor(-x) or math.floor(x) end

--- The purse for beating `loser`. [OG] MASTER.DAT 0x63ecf..0x64038:
---   loser's worth = (his value + money) / 45 + his winnings   (integers)
---   w = loser's worth + (your value - 17,000 - 500) / rank scale / 30
---   w = w + the tournament's rank money x the bonus for your rank (5 past 34)
---   w = w x 0.7, then x the tournament's winnings multiplier
--- truncated to whole K after each step.
function M.winnings(winner, loser, multiplier)
    winner.total_value = M.har_value(winner)
    loser.total_value = M.har_value(loser)
    local adjusted = winner.total_value - M.HAR_PRICE[0] * 85 // 100 - 500
    local loser_value = (loser.total_value + loser.money) // 45 + (loser.winnings or 0)
    local rank = math.max(1, winner.rank or 1)
    local w = trunc(loser_value + adjusted / rank_scale(rank) / 30)
    w = trunc(w + (winner.trn_rank_money or 0) * (rank - 1 < 34 and M.RANK_BONUS[rank] or 5))
    w = trunc(w * 0.7)
    return trunc(w * (multiplier or 1))
end

--- The money the tournament pays per rank (OpenOMF's sd_chr_from_trn).
function M.rank_money(p, ranked, assumed_initial_value)
    local total = M.trade_value(p) + p.money + M.HAR_PRICE[0] * 85 // 100
    local extra = math.floor((total - assumed_initial_value) / 320 / 0.6)
    extra = math.max(0, math.min(1500, extra))
    return (ranked + 10) * 0.5 + extra // 15
end

-- [OG] 0x823dc: how dear each HAR is to fix
M.REPAIR_FACTOR = { [0] = 1.05, 1.10, 1.00, 1.25, 1.12, 1.14, 1.05, 1.10, 1.20, 1.27, 1.42 }

--- Plug's repair bill, from the HP your HAR lost. [OG] MASTER.DAT 0x63a90:
---   (max HP - HP) x 0.55 x (S / 37 + 0.77) x the HAR's factor, where
---   S = 8 (arm speed + leg speed + arm power + leg power) + 4 armor
---       + 10 stun resistance
function M.repair_cost(p, hp_max, hp)
    local S = 8 * ((p.arm_speed or 0) + (p.leg_speed or 0) + (p.arm_power or 0) + (p.leg_power or 0))
              + 4 * (p.armor or 0) + 10 * (p.stun_resistance or 0)
    local lost = math.max(0, (hp_max or 0) - math.max(0, hp or 0))
    return trunc(lost * 0.55 * (S / 37 + 0.77) * (M.REPAIR_FACTOR[p.har] or 1))
end

M.SOLD_NAMES = { arm_power = "ARM POWER", arm_speed = "ARM SPEED", leg_power = "LEG POWER",
                 leg_speed = "LEG SPEED", stun_resistance = "STUN RES.", armor = "ARMOR PLATE" }

--- In debt after a fight, Plug sells the priciest upgrade at its sell
--- price, preferring arm speed, leg speed, arm power, leg power, stun
--- resistance, armor on a tie. [OG] 0x3cbb0. Returns what he sold
--- ("LEVEL 3 ARM SPEED"), or nil when there's nothing to sell.
function M.sell_highest(p)
    local best, key = 0, nil
    for _, k in ipairs({ "arm_speed", "leg_speed", "arm_power", "leg_power", "stun_resistance", "armor" }) do
        local price = M.sell_price(p, k)
        if price > best then best, key = price, k end
    end
    if not key then return nil end
    local sold = string.format("LEVEL %d %s", p[key], M.SOLD_NAMES[key])
    M.sell(p, key)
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
