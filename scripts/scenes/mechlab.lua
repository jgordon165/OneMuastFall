-- The mechlab (MECHLAB.BK): tournament play's home. The room (animation
-- 14) with your HAR turning on the platform (15 + HAR) in its colours, the
-- pilot's dashboard on the walls, and the button panel at the bottom with
-- the hand of doom (ui/labmenu.lua). As OpenOMF's game/scenes/mechlab.c:
--
--   main        ARENA, TRAINING COURSES, BUY, SELL, LOAD, NEW, DELETE,
--               SIM, QUIT, NEW TOURNAMENT; the focused one's help in yellow
--   NEW         name (keyboard, or the d-pad's letter wheel), photo
--               (PLAYERS.PIC), difficulty (ALUMINUM .. HEAVY METAL), then a
--               tournament: its logo and description; pay the fee, enter,
--               save
--   LOAD/DELETE browse the saves with Left/Right, the dashboard showing each
--
-- The last pilot played is loaded on entry and saved on the way out
-- (game/career.lua). args: { on_quit = fn(), on_arena = fn(career) }

local Stage  = require("core.stage")
local scenes = require("core.scenes")
local res    = require("game.res")
local career = require("game.career")
local economy = require("game.economy")
local labmenu = require("ui.labmenu")
local text   = require("ui.text")
local dialog = require("ui.dialog")

local M = {}

M.BRIGHT, M.DARK, M.YELLOW = 167, 165, 207   -- MECHLAB_BRIGHT_GREEN / DARK_GREEN / YELLOW
local GAUGE_ON = { { 0xA7, 0xA6, 0xA5 }, { 0xA5, 0xA4, 0xA3 }, { 0xA3, 0xA2, 0xA1 } }
local GAUGE_OFF = { { 0xA3, 0xA2, 0xA1 }, { 0xA2, 0xA1, 0xA0 }, { 0xA1, 0xA0, 0xA0 } }
local NAME_MAX = 16
local WHEEL = " ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"

local function clean(id) return (res.text(id):gsub("%s+$", "")) end
local function fmt(id, ...)
    local s = clean(id)
    for _, v in ipairs({ ... }) do s = s:gsub("%%[sd]", (tostring(v):gsub("%%", "%%%%")), 1) end
    return s
end

-- the photos new pilots pick from
local pics
local function players_pic()
    pics = pics or omf.pic("PLAYERS.PIC") or {}
    return pics
end

-- {WIDTH n}{CENTER n}{VMOVE n}{SIZE n}{COLOR n} then the text (OpenOMF's
-- parse_tournament_description)
function M.parse_description(desc)
    local d = { width = 320, center = 0, vmove = 0, color = -1 }
    for k, v in desc:gmatch("{(%u+) (%-?%d+)}") do
        if k == "WIDTH" then d.width = tonumber(v)
        elseif k == "CENTER" then d.center = d.center ~= 0 and d.center or tonumber(v)
        elseif k == "VMOVE" then d.vmove = tonumber(v)
        elseif k == "COLOR" then d.color = tonumber(v) end
    end
    -- the text runs from after the last leading tag to the next tag
    local body = desc:gsub("^%s*", "")
    while true do
        local rest = body:match("^{%u+ %-?%d+}%s*(.*)$")
        if not rest then break end
        body = rest
    end
    d.text = (body:match("^([^{]*)") or body):gsub("%s+$", "")
    d.x = 0
    if d.center ~= 0 then d.x = d.center - d.width // 2
    elseif d.width ~= 320 then d.x = (320 - d.width) // 2 end
    return d
end

--- The tournaments on the disk: the original four first.
function M.tournaments()
    local out, seen = {}, {}
    for _, n in ipairs(career.TOURNAMENTS) do
        if fs.exists(n) then out[#out + 1] = n; seen[n] = true end
    end
    for _, f in ipairs(fs.list()) do
        local n = f.name:upper()
        if n:match("%.TRN$") and not seen[n] then out[#out + 1] = n; seen[n] = true end
    end
    return out
end

---------------------------------------------------------------- the scene

function M:enter(args)
    self.args = args or {}
    self.bk = res.bk("MECHLAB.BK")
    self.stage = Stage.new(self.bk)
    self.stage.no_music = true
    if not audio.music_playing() then audio.music("MENU.PSM", true) end
    self.altpal = omf.altpals()
    self.altpal = self.altpal and self.altpal[0]
    self.c = career.last()
    self:show(self.c)
    self:main_menu()
end

function M:leave()
    if self.c then career.save(self.c) end
    self.stage = nil
end

--- Shows `c` (a career, or nil) on the platform and the dashboard.
function M:show(c)
    self.view = c
    if self.mech then
        local keep = {}
        for _, o in ipairs(self.stage.objects) do if o ~= self.mech then keep[#keep + 1] = o end end
        self.stage.objects = keep
        self.mech = nil
    end
    if c then
        local a = self.bk.anims[15 + (c.pilot.har or 0)]
        if a then
            self.mech = self.stage:add(a, 0, 0, Stage.LAYER_MIDDLE)
            self.mech.repeat_ = true
        end
    end
    self.stage:flush()
end

-- the HAR's colours (0..47): the pilot's three ALTPALS bands, or the
-- palette in the save (a new pilot's: the photo's) while none is chosen
function M:colors(c)
    local p = c.pilot
    if self.altpal and (p.color1 or 16) < 16 then
        for band, col in ipairs({ p.color1, p.color2, p.color3 }) do
            local src = col * 16
            gfx.set_base(self.altpal:sub(src * 3 + 1, (src + 16) * 3), (band - 1) * 16)
        end
    elseif c.palette and #c.palette >= 144 then
        gfx.set_base(c.palette:sub(1, 144), 0)
    end
end

function M:photo(c)
    if c.photo and c.photo.img then return c.photo end
    local p = players_pic()[c.photo and c.photo.index or 0]
    return p and p.sprite
end

function M:hint_text()
    if self.hint_override then return self.hint_override end
    return self.menu and self.menu:hint() or ""
end

function M:popup(msg)
    self.dialog = dialog.new(msg, { "OK" }, { y = 46 })
    self.on_dialog = nil
end

function M:ask(msg, fn)
    self.dialog = dialog.new(msg, { "YES", "NO" }, { y = 46 })
    self.on_dialog = fn
end

---------------------------------------------------------------- menus

local function rank_ok(self) return self.c ~= nil and (self.c.pilot.rank or 0) > 1 end
local function in_trn(self) return self.c ~= nil and (self.c.pilot.rank or 0) ~= 0 end

function M:main_menu()
    self.mode = "main"
    self.hint_override = nil
    self:show(self.c)
    local s = self
    local function later() return false end   -- the economy (step 5) and SIM aren't in yet
    self.menu = labmenu.new(self.bk, {
        sheet = 2, anim = 8,
        buttons = {
            { label = "ARENA", valign = "top", pad = { left = 2 },
              enabled = function() return rank_ok(s) end,
              hint = function()
                  local e = s.c and career.next_opponent(s.c)
                  return e and fmt(537, e.pilot.name) or ""
              end,
              on = function() s:arena() end },
            { label = "TRAINING COURSES", pad = { top = 22 }, enabled = later, hint = clean(538) },
            { label = "BUY", valign = "top", pad = { left = 2 }, enabled = later, hint = clean(539) },
            { label = "SELL", valign = "top", pad = { left = 2 }, enabled = later, hint = clean(540) },
            { label = "LOAD", pad = { top = 12 }, hint = clean(541), on = function() s:browse("load") end },
            { label = "NEW", pad = { top = 12 }, hint = clean(542), on = function() s:new_pilot() end },
            { label = "DELETE", pad = { top = 12 }, hint = clean(543), on = function() s:browse("delete") end },
            { label = "SIM", valign = "top", pad = { left = 2 }, enabled = later, hint = clean(544) },
            { label = "QUIT", vertical = true, pad = { top = 1 }, hint = clean(545), on = function() s:quit() end },
            { label = "NEW TOURNAMENT", enabled = function() return s.c ~= nil end, hint = clean(546),
              on = function() s:trn_select() end },
        },
    })
    self.back = function() s:quit() end
end

function M:quit()
    if self.c then career.save(self.c) end
    if self.args.on_quit then self.args.on_quit()
    else scenes.switch(require("scenes.menu")) end
end

function M:arena()
    if self.args.on_arena then
        career.save(self.c)
        self.args.on_arena(self.c)
    end
end

--- A SELECT / < / > menu (OpenOMF's lab_menu_select): Left and Right step,
--- SELECT picks, Esc backs out.
function M:select_menu(title, left, right, pick, back)
    self.menu = labmenu.new(self.bk, {
        sheet = 4, anim = 7,
        buttons = {
            { label = clean(223), on = pick },
            { on_focus = left },
            { on_focus = right },
        },
        title = { title, 87, 155, 150, 10 },
    })
    self.back = back
end

-- LOAD / DELETE: every save but the loaded one
function M:browse(kind)
    local list = {}
    for _, e in ipairs(career.list()) do
        if not (self.c and e.file == self.c.file) then list[#list + 1] = e end
    end
    if #list == 0 then
        if kind == "load" then self:popup(clean(self.c and 158 or 157))
        else self:popup(clean(159)) end
        return
    end
    self.mode = kind
    self.list, self.index = list, 1
    local s = self
    local function step(d)
        s.index = (s.index - 1 + d) % #s.list + 1
        s:show(s.list[s.index].career)
    end
    local function back() s:main_menu() end
    local pick
    if kind == "load" then
        pick = function()
            local e = s.list[s.index]
            if s.c then career.save(s.c) end
            s.c = career.load(e.file) or e.career
            sys.save(career.LAST, e.file)
            s:main_menu()
        end
    else
        pick = function()
            local e = s.list[s.index]
            s:ask(fmt(222, e.career.pilot.name), function(yes)
                if yes then career.delete(e.file) end
                s:main_menu()
            end)
        end
    end
    self:select_menu(clean(kind == "load" and 225 or 226), function() step(-1) end, function() step(1) end, pick, back)
    self:show(list[1].career)
end

-- NEW: the name first
function M:new_pilot()
    self.mode = "name"
    self.name, self.wheel = "", nil
    self.menu = nil
    -- the d-pad spells it out on a controller
    self.hint_override = "UP/DOWN: LETTER  RIGHT: NEXT  LEFT: ERASE"
    self.back = function() self:main_menu() end
end

function M:name_done()
    local name = self.name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return end
    local function go()
        self.new = career.new(name, 0, 0)
        local pic = players_pic()[0]
        if pic then self.new.palette = pic.palette; self.new.pilot.palette = pic.palette end
        self:photo_select()
    end
    local file = career.filename(name)
    if sys.load(file) then
        self:ask(fmt(221, name:upper()), function(yes) if yes then go() else self:new_pilot() end end)
    else
        go()
    end
end

function M:photo_select()
    self.mode = "photo"
    self.hint_override = nil
    self:show(self.new)
    local s = self
    local count = 0
    for _ in pairs(players_pic()) do count = count + 1 end
    local function step(d)
        local i = (s.new.photo.index + d) % math.max(1, count)
        s.new.photo = { pic = "PLAYERS.PIC", index = i }
        s.new.pilot.photo = i
        local p = players_pic()[i]
        if p then s.new.palette = p.palette; s.new.pilot.palette = p.palette end
    end
    self:select_menu(fmt(224, self.new.pilot.name), function() step(-1) end, function() step(1) end,
        function() s:difficulty_select() end, function() s:main_menu() end)
end

function M:difficulty_select()
    self.mode = "difficulty"
    local s = self
    local buttons = {}
    for i = 0, 3 do
        buttons[#buttons + 1] = { label = clean(444 + i), hint = clean(529 + i),
            on = function() s.new.pilot.difficulty = i; s:trn_select(s.new) end }
    end
    self.menu = labmenu.new(self.bk, { sheet = 6, anim = 2, buttons = buttons,
                                       title = { clean(487), 87, 155, 150, 10 } })
    self.back = function() s:main_menu() end
end

-- NEW TOURNAMENT (or the last step of NEW): the logos, Left/Right
function M:trn_select(new)
    self.trns = M.tournaments()
    if #self.trns == 0 then self:popup(clean(155)); return end
    self.mode = "trn"
    self.trn_index = 1
    self.entering = new or self.c
    self.hint_override = ""
    local s = self
    local function step(d)
        s.trn_index = (s.trn_index - 1 + d) % #s.trns + 1
        s:load_trn()
    end
    self:select_menu(clean(486), function() step(-1) end, function() step(1) end,
        function() s:trn_pick() end, function() s:main_menu() end)
    self:load_trn()
end

function M:load_trn()
    local name = self.trns[self.trn_index]
    self.trn = omf.trn(name)
    self.trn_name = name
    self.trn_desc = self.trn and M.parse_description(self.trn.locales[0].description)
end

function M:trn_pick()
    local c, t = self.entering, self.trn
    if not t then return end
    local title = t.locales[0].title:upper()
    local function enter()
        career.enter(c, self.trn_name)
        c.file = c.file or career.filename(c.pilot.name)
        career.save(c)
        self.c = career.load(c.file) or c
        self.new = nil
        self:main_menu()
    end
    local function afford()
        if c.pilot.money < t.registration_fee then self:ask(fmt(483, title), function(y) if y then enter() end end)
        else enter() end
    end
    local p = c.pilot
    if p.trn_name and p.trn_name ~= "" and (p.rank or 0) > 0 and c == self.c then
        local cur = (p.trn_desc or p.trn_name):upper()
        if p.trn_name:upper() == self.trn_name then
            self:ask(fmt(485, cur, title), function(y) if y then afford() end end)
        else
            self:ask(fmt(484, cur, title), function(y) if y then afford() end end)
        end
    else
        afford()
    end
end

---------------------------------------------------------------- input

local NAME_OK = { "return", "kp enter", "pad_a", "pad_start" }
local NAME_DEL = { "backspace", "left", "pad_left", "right shift", "pad_b" }

function M:name_input()
    if input.pressed("escape", "pad_back") then self:main_menu(); return end
    if input.pressed(table.unpack(NAME_OK)) then
        if self.wheel and #self.name < NAME_MAX then self.name = self.name .. WHEEL:sub(self.wheel, self.wheel) end
        self.wheel = nil
        self:name_done()
        return
    end
    if input.pressed(table.unpack(NAME_DEL)) then
        if self.wheel then self.wheel = nil
        else self.name = self.name:sub(1, -2) end
        return
    end
    local d = 0
    if input.pressed("up", "pad_up") then d = 1 end
    if input.pressed("down", "pad_down") then d = -1 end
    if d ~= 0 and #self.name < NAME_MAX then
        self.wheel = ((self.wheel or (d > 0 and 1 or 2)) - 1 + d) % #WHEEL + 1
        return
    end
    if input.pressed("right", "pad_right") then
        if self.wheel and #self.name < NAME_MAX then
            self.name = self.name .. WHEEL:sub(self.wheel, self.wheel)
            self.wheel = nil
        end
        return
    end
    local k = input.last()
    if #self.name < NAME_MAX then
        if k == "space" then self.name = self.name .. " "; self.wheel = nil
        elseif #k == 1 and k:match("[%w]") then self.name = self.name .. k:upper(); self.wheel = nil end
    end
end

function M:update(dt)
    if self.dialog and not self.on_dialog and #self.dialog.buttons == 1 then
        if input.any() then self.dialog = nil end   -- a message: any key
    elseif self.dialog then
        local ch = self.dialog:update()
        if ch then
            local fn = self.on_dialog
            self.dialog, self.on_dialog = nil, nil
            if fn then fn(ch == "YES") end
        end
    elseif self.mode == "name" then
        self:name_input()
    elseif self.menu then
        if self.menu:update() == "back" and self.back then self.back() end
    end
    if scenes.top() ~= self then return end
    self.acc = (self.acc or 0) + dt
    while self.acc >= Stage.TICK_MS do
        self.acc = self.acc - Stage.TICK_MS
        if self.menu then self.menu:step() end
        self.blink = ((self.blink or 0) + 1) % 60
    end
    self.stage:update(dt)
end

---------------------------------------------------------------- drawing

local function gauge(x, y, size, lit, big)
    local w = big and 8 or 3
    for k = 0, size - 1 do
        local img = k < lit and GAUGE_ON or GAUGE_OFF
        for row = 1, 3 do
            local c = img[row]
            if big then
                gfx.pset(x + k * w, y + row - 1, c[1])
                gfx.line(x + k * w + 1, y + row - 1, x + k * w + 6, y + row - 1, c[2])
                gfx.pset(x + k * w + 7, y + row - 1, c[3])
            else
                for col = 1, 3 do gfx.pset(x + k * w + col - 1, y + row - 1, c[col]) end
            end
        end
    end
end

local function label(s, x, y, color) gfx.text(s, x, y, color, 1) end

--- The pilot's dashboard (OpenOMF's lab_dash_main).
function M:dashboard(c)
    local p = c.pilot
    local ph = self:photo(c)
    if ph and ph.img then gfx.draw(ph.img, 12, 0) end
    label(p.name or "", 12, 58, M.BRIGHT)
    label((p.rank or 0) == 0 and "RANK: NO RANK" or ("RANK: " .. p.rank), 18, 64, M.DARK)
    label("WINS: " .. (p.wins or 0), 18, 70, M.DARK)
    label("LOSES: " .. (p.losses or 0), 12, 76, M.DARK)
    label("MONEY: " .. career.money(p.money or 0), 12, 82, M.DARK)
    label(p.trn_desc or "", 12, 88, M.BRIGHT)
    local har = p.har or 0
    text.box(clean(31 + har):upper(), 220, 2, 100, 6, { color = M.BRIGHT })
    text.box(res.text(492 + har), 220, 19, 100, 70, { color = M.BRIGHT, line = 6 })

    label("POWER", 12, 95, M.DARK);     gauge(12, 102, 25, (p.power or 0) + 1)
    label("AGILITY", 12, 106, M.DARK);  gauge(12, 113, 25, (p.agility or 0) + 1)
    label("ENDURANCE", 12, 117, M.DARK); gauge(12, 124, 25, (p.endurance or 0) + 1)
    local U = economy.UPGRADE
    local function big(key, name, x, y)
        label(name, x, y, M.DARK)
        gauge(x, y + 7, (U[key].max[har] or 0) + 1, (p[key] or 0) + 1, true)
    end
    big("arm_power", "ARM POWER", 125, 95)
    big("leg_power", "LEG POWER", 125, 106)
    big("armor", "ARMOR", 125, 117)
    big("arm_speed", "ARM SPEED", 228, 95)
    big("leg_speed", "LEG SPEED", 228, 106)
    big("stun_resistance", "STUN RES", 228, 117)
end

function M:draw_name()
    local s = self.bk.anims[1].sprites[6]
    if s then gfx.draw(s.img, s.x, s.y) end
    text.box(clean(192), 110, 43, 100, 50, { color = labmenu.TITLE })
    local shown = self.name
    if self.wheel then shown = shown .. WHEEL:sub(self.wheel, self.wheel) end
    local x = gfx.text(shown, 114, 62, M.BRIGHT, 1) or (114 + gfx.text_width(shown, 1))
    if self.blink < 30 and not self.wheel then gfx.text("_", x, 62, M.BRIGHT, 1) end
end

function M:draw_trn()
    local t = self.trn
    if not t then return end
    gfx.set_base(t.palette, 128)
    local logo = t.locales[0].logo
    if logo and logo.img then gfx.draw(logo.img, logo.x, logo.y) end
    local d = self.trn_desc
    text.box(d.text, d.x, d.vmove, d.width, 130 - d.vmove,
        { color = d.color >= 0 and d.color or 0xA5, valign = "middle" })
end

function M:draw()
    self.blink = self.blink or 0
    self.stage:load_palette(0)
    local shown = self.view
    if self.mode == "photo" or self.mode == "difficulty" then shown = self.new end
    if self.mode == "trn" and self.entering then shown = self.entering end
    if shown then self:colors(shown) end
    gfx.clear(0)
    gfx.draw(self.bk.background, 0, 0, false, false, true)
    local room = self.bk.anims[14].sprites
    for i, s in ipairs(room) do
        if self.mode ~= "trn" or i == 1 then gfx.draw(s.img, s.x, s.y) end
    end

    if self.mode == "trn" then
        self:draw_trn()
    elseif self.mode ~= "name" then
        if self.mech then
            gfx.mark(true)
            require("core.player").draw(self.mech)
            gfx.mark(false)
        end
        if shown then self:dashboard(shown) end
    end

    if self.mode == "name" then self:draw_name()
    elseif self.menu then self.menu:draw() end

    text.box(self:hint_text() or "", 32, 131, 248, 13, { color = M.YELLOW, valign = "middle" })
    if self.dialog then self.dialog:draw(self.bk) end
end

return M
