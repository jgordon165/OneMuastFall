-- The combo breaker (an extra, game/extras.lua): once you've been hit three
-- times in a row, or twice for 20% of your health, without getting back on
-- your feet, or blocked four hits in a row pinned down, punch + kick
-- together breaks out (one big hit alone isn't a combo: that's what the hit
-- cap is for):
--
--   you're back on your feet (or falling free), your stun cleared;
--   for 0.6 s nothing hits you;
--   the attacker is shoved back and his move cut off.
--
-- A combo lasts until you've had 0.4 s on your feet in control (walking,
-- crouching, jumping, attacking). One breaker a combo. Throws can't be
-- broken. The HUD shows BREAK! under your health while it's yours to use.
--
-- The HAR (game/har.lua) calls: B.hit / B.blocked when it's hit or blocks,
-- B.tick every tick, B.try at the top of its input, B.invincible from
-- is_invincible; and B.cap on each hit's damage for the hit cap.

local B = {}

B.HITS = 3          -- hits in a combo before it can be broken
B.SHARE = 20        -- or two hits for this % of your health
B.BLOCKS = 4        -- or blocks in a row
B.FREE = 40         -- ticks in control that end a combo
B.INVULN = 60       -- ticks nothing hits you after a breaker
B.PUSH = 9          -- the attacker's shove
B.WINDOW = 4        -- ticks to get punch and kick in together

local function enabled(o) return o.ctx and o.ctx.combo_breaker end

local function state(o)
    local h = o.h
    h.combo = h.combo or { hits = 0, damage = 0, blocks = 0, used = false, free = 0 }
    return h.combo
end

--- How many it's been, so far, and is it breakable?
function B.available(o)
    if not enabled(o) then return false end
    local c, h = state(o), o.h
    if c.used or h.throw_duration > 0 or h.is_grabbed or h.health <= 0 then return false end
    if h.state >= 11 then return false end   -- VICTORY and on
    return c.hits >= B.HITS or (c.hits >= 2 and c.damage * 100 >= B.SHARE * h.health_max)
        or c.blocks >= B.BLOCKS
end

function B.hit(o, dmg)
    local c = state(o)
    c.hits, c.damage, c.free = c.hits + 1, c.damage + dmg, 0
end

function B.blocked(o)
    local c = state(o)
    c.blocks, c.free = c.blocks + 1, 0
end

--- `free`: the HAR is on its feet and in control this tick.
function B.tick(o, free)
    local h, c = o.h, state(o)
    if (h.breaker_ticks or 0) > 0 then h.breaker_ticks = h.breaker_ticks - 1 end
    if h.bk_punch and h.bk_punch > 0 then h.bk_punch = h.bk_punch - 1 end
    if h.bk_kick and h.bk_kick > 0 then h.bk_kick = h.bk_kick - 1 end
    if free then
        c.free = c.free + 1
        if c.free >= B.FREE then c.hits, c.damage, c.blocks, c.used = 0, 0, 0, false end
    else
        c.free = 0
    end
end

function B.invincible(o) return (o.h.breaker_ticks or 0) > 0 end

--- Punch and kick within a few ticks of each other while breakable:
--- break out. `recover(o)` puts the HAR back on its feet (har.lua),
--- `cancel(e)` cuts the attacker's move short. Returns true if it broke.
function B.try(o, punch, kick, recover, cancel)
    if not enabled(o) then return false end
    local h = o.h
    if punch then h.bk_punch = B.WINDOW end
    if kick then h.bk_kick = B.WINDOW end
    if not ((h.bk_punch or 0) > 0 and (h.bk_kick or 0) > 0) then return false end
    if not B.available(o) then return false end
    h.bk_punch, h.bk_kick = 0, 0
    local c = state(o)
    c.used, c.hits, c.damage, c.blocks = true, 0, 0, 0
    h.breaker_ticks = B.INVULN
    recover(o)
    local e = o.enemy
    if e then
        local away = (e.x >= o.x) and 1 or -1
        e.vx = away * B.PUSH
        cancel(e)
    end
    if o.ctx.event then o.ctx:event("breaker", o) end
    return true
end

--- The hit cap: no hit takes more than cap % of the HAR's health.
function B.cap(o, dmg)
    local cap = o.ctx and o.ctx.hit_cap or 0
    if cap <= 0 then return dmg end
    return math.min(dmg, math.max(1, o.h.health_max * cap // 100))
end

return B
