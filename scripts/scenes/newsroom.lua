-- The newsroom (NEWSROOM.BK), after every one player fight, as the original
-- and OpenOMF's game/scenes/newsroom.c: the anchor, a photo from the fight
-- (the winner's victory pose, then the final blow) and two screens of the
-- story in a box at the bottom.
--
-- The story is picked by who won and the winner's health (MASTER.DAT's
-- newsroom at 0x58f30 splits at 75 / 50 / 20 %), one of three for each
-- (ENGLISH.DAT 87 + 2 x story, then its second screen). Its ~1 .. ~11 are
-- filled in: the pilots, their HARs, the arena, and his / her pronouns.
--
-- Punch, kick, Enter or Esc turn the page. After a win: args.on_next().
-- After a loss: "Do you wish to continue?", args.on_continue(true/false).
--
-- args: { won, health (the winner's %), p1 = { pilot, har }, p2 = {...},
--         arena, photos = { pose, blow }, champion, on_next, on_continue }

local Stage  = require("core.stage")
local scenes = require("core.scenes")
local res    = require("game.res")
local pilots = require("game.pilots")
local ui     = require("ui.menu")
local text   = require("ui.text")
local dialog = require("ui.dialog")

local M = {}

local NEWS_TEXT = 0xCF
local NEWS_BASE, NEWCHAMPION, PRONOUN, HAR_NAME, ARENA_NAME = 87, 79, 81, 31, 56

local function clean(id) return (res.text(id):gsub("%s+$", "")) end

--- The story for this result: 0, 2, 4 .. 46 (ENGLISH.DAT 87 + n).
function M.story(won, health, roll)
    local band
    if health >= 75 then band = 0 elseif health >= 50 then band = 1 elseif health >= 20 then band = 2 else band = 3 end
    return (won and 0 or 24) + band * 6 + (roll or math.random(0, 2)) * 2
end

--- The story's text with its ~n filled in.
function M.fill(s, f)
    local function sex(p) return pilots[p + 1] and pilots[p + 1].female and 1 or 0 end
    local function pron(base, p) return clean(PRONOUN + base + sex(p)) end
    local subs = {
        ["1"] = clean(20 + f.p1.pilot), ["2"] = clean(20 + f.p2.pilot),
        ["3"] = clean(HAR_NAME + f.p1.har), ["4"] = clean(HAR_NAME + f.p2.har),
        ["5"] = clean(ARENA_NAME + (f.arena or 0)),
        ["6"] = pron(0, f.p1.pilot), ["7"] = pron(2, f.p1.pilot), ["8"] = pron(4, f.p1.pilot),
        ["9"] = pron(0, f.p2.pilot), ["10"] = pron(2, f.p2.pilot), ["11"] = pron(4, f.p2.pilot),
    }
    s = s:gsub("~(%d%d?)", function(n) return subs[n] or ("~" .. n) end)
    -- a capital after each sentence (two spaces) and at the start
    s = s:gsub("^(%s*)(%a)", function(a, c) return a .. c:upper() end)
    s = s:gsub("(  +)(%a)", function(a, c) return a .. c:upper() end)
    return s
end

function M:enter(args)
    self.args = args
    self.bk = res.bk("NEWSROOM.BK")
    self.stage = Stage.new(self.bk, {
        startup = function(id) if id == 5 or id == 6 then return true, true end end,
    })
    if not audio.music_playing() then audio.music("MENU.PSM", true) end
    -- the pilots' colours, for anything of theirs on screen
    local alt = omf.altpals()
    alt = alt and alt[0]
    pilots.load_colors(alt, 0, pilots[args.p1.pilot + 1])
    pilots.load_colors(alt, 1, pilots[args.p2.pilot + 1])
    -- the story is told from the winner's side
    self.subs = args.won and { p1 = args.p1, p2 = args.p2, arena = args.arena }
        or { p1 = args.p2, p2 = args.p1, arena = args.arena }
    self.story_id = M.story(args.won, args.health or 0)
    self.screen = 0
    self.dialog = nil
end

function M:leave() self.stage = nil end

function M:screens() return self.args.champion and 3 or 2 end

function M:current_text()
    if self.args.champion and self.screen >= 2 then return M.fill(clean(NEWCHAMPION), self.subs) end
    return M.fill(clean(NEWS_BASE + self.story_id + math.min(self.screen, 1)), self.subs)
end

local TURN = { "return", "space", "escape", "pad_a", "pad_b", "pad_start", "right ctrl", "right shift",
               "left ctrl", "left shift" }

function M:update(dt)
    local a = self.args
    if self.dialog then
        local c = self.dialog:update()
        if c then
            self.dialog = nil
            a.on_continue(c == "YES")
            return
        end
    elseif input.pressed(table.unpack(TURN)) then
        self.screen = self.screen + 1
        if self.screen >= self:screens() then
            self.screen = self:screens() - 1
            if a.won then a.on_next(); return end
            self.dialog = dialog.new(clean(213), { "YES", "NO" })   -- Do you wish to continue?
        end
    end
    self.stage:update(dt)
end

function M:draw()
    ui.pulse(self.stage.tick // 3)
    self.stage:draw()
    -- the photo: the winner's pose, then the final blow
    local photos = self.args.photos or {}
    local photo = self.screen == 0 and (photos.pose or photos.blow) or (photos.blow or photos.pose)
    if photo then gfx.draw(photo, 165, 15) end
    if self.args.champion and self.screen >= 2 then
        local o = self.bk.anims[4] and self.bk.anims[4].sprites[2]   -- NEW CHAMPION
        if o then gfx.draw(o.img, o.x, o.y) end
    end
    -- the text box: the scene darkened under it, a border, the story
    local remap = self.bk.remaps[0] and self.bk.remaps[0][4]
    if remap then gfx.remap_rect(20, 131, 280, 55, remap) end
    gfx.rect(20, 131, 280, 55, ui.COLOR_BORDER)
    text.box(self:current_text(), 21, 132, 278, 53, { font = 0, color = NEWS_TEXT, valign = "middle" })
    if self.dialog then self.dialog:draw(self.bk) end
end

return M
