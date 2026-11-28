-- Text in boxes: word wrap, alignment and the game's shadows. Font 0 is
-- the big font (8 px), 1 the small one (6 px).

local M = {}

local LINE = { [0] = 9, [1] = 7 }

--- The lines `s` makes in `width` pixels (explicit newlines kept).
function M.wrap(s, width, font)
    font = font or 1
    local cols = math.max(1, width // gfx.text_width("M", font))
    local lines = {}
    for para in (s .. "\n"):gmatch("([^\n]*)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            if line == "" then line = word
            elseif #line + 1 + #word <= cols then line = line .. " " .. word
            else lines[#lines + 1] = line; line = word end
        end
        lines[#lines + 1] = line
    end
    while #lines > 0 and lines[#lines] == "" do lines[#lines] = nil end
    return lines
end

--- Draws `s` in the box x, y, w, h. opts: font (1), color, shadow,
--- shadow_dir (1 bottom-right, -1 top-left), align ("center"/"left"/
--- "right"), valign ("top"/"middle"), line (pixels per line).
function M.box(s, x, y, w, h, opts)
    opts = opts or {}
    local font = opts.font or 1
    local lh = opts.line or LINE[font]
    local lines = M.wrap(s, w, font)
    local top = y
    if opts.valign == "middle" then top = y + math.max(0, (h - #lines * lh) // 2) end
    for i, l in ipairs(lines) do
        local ly = top + (i - 1) * lh
        if ly + lh > y + h + lh then break end
        local tw = gfx.text_width(l, font)
        local lx = x
        if (opts.align or "center") == "center" then lx = x + (w - tw) // 2
        elseif opts.align == "right" then lx = x + w - tw end
        gfx.text(l, lx, ly, opts.color or 0xFD, font, opts.shadow, opts.shadow_dir)
    end
    return #lines
end

return M
