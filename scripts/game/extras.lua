-- EXTRAS: optional rules that aren't in the original, off by default.
-- Shown in GAMEPLAY, kept in the preferences folder as extras.cfg.
--
--   combo_breaker  break out of a combo or a corner (game/breaker.lua)
--   hit_cap        no single hit takes more than this % of a HAR's health
--                  (0: off)

local M = {}

M.FILE = "extras.cfg"
M.HIT_CAPS = { 0, 15, 20, 25 }

M.values = { combo_breaker = false, hit_cap = 0 }

function M.load()
    local s = sys.load(M.FILE)
    if not s then return end
    for k, v in s:gmatch("([%w_]+)%s*=%s*([%w_]+)") do
        if k == "combo_breaker" then M.values.combo_breaker = v == "1" or v == "true"
        elseif k == "hit_cap" then
            local n = tonumber(v) or 0
            for _, c in ipairs(M.HIT_CAPS) do if c == n then M.values.hit_cap = n end end
        end
    end
end

function M.save()
    local v = M.values
    sys.save(M.FILE, string.format("combo_breaker=%d\nhit_cap=%d\n", v.combo_breaker and 1 or 0, v.hit_cap))
end

--- The next hit cap (d = 1 / -1).
function M.cycle_cap(d)
    local i = 1
    for k, c in ipairs(M.HIT_CAPS) do if c == M.values.hit_cap then i = k end end
    M.values.hit_cap = M.HIT_CAPS[(i - 1 + d) % #M.HIT_CAPS + 1]
end

return M
