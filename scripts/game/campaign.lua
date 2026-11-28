-- The one player game, start to finish (MASTER.DAT's loop at 0x4bc84):
--
--   pilot and HAR (scenes/melee) -> [ VS -> fight -> newsroom ] until the
--   ladder (game/ladder.lua) runs out -> the ending -> SCOREBOARD -> menu.
--
-- A loss asks "Do you wish to continue?": yes puts the score so far on the
-- SCOREBOARD and starts over against the same pilot with a fresh score; no
-- ends the game there. Esc on the VS screen (after "are you sure?") or in a
-- fight ends it too. Kreissack below VETERAN turns you away.

local scenes   = require("core.scenes")
local pilots   = require("game.pilots")
local Ladder   = require("game.ladder")
local gameplay = require("scenes.gameplay")

local M = {}

-- the run: { pilot, har, score, ladder, opponent }
M.run = nil

--- Starts a game as `pilot` in `har`; `p2_cursor` is where player 2's box
--- was on the selection screen (the first opponent).
function M.start(pilot, har, p2_cursor)
    M.run = { pilot = pilot, har = har, score = 0, ladder = Ladder.new(pilot, p2_cursor) }
    M.next_fight()
end

function M.active() return M.run ~= nil end

--- The ladder's next opponent, or the ending.
function M.next_fight()
    local run = M.run
    local opp = run.ladder:next()
    if not opp then M.ending(); return end
    run.opponent = opp
    M.vs()
end

function M.vs()
    local run = M.run
    local opp = run.opponent
    scenes.switch(require("scenes.vs"), {
        p1 = { pilot = run.pilot, har = run.har },
        p2 = { pilot = opp.pilot, har = opp.har },
        arena = opp.arena,
        level = gameplay.choice.difficulty,
        on_go = function() M.fight() end,
        on_quit = function() M.finish() end,
    })
end

function M.fight()
    local run = M.run
    local opp = run.opponent
    local s = gameplay.settings()
    local pilot, skill = run.ladder:opponent(s.level)
    scenes.switch(require("scenes.arena"), {
        arena = opp.arena, rounds = s.rounds, speed = s.speed,
        players = {
            { har = run.har, pilot = pilots[run.pilot + 1], score = run.score },
            { har = opp.har, pilot = pilot, ai = s.level, skill = skill },
        },
        on_done = function(winner, totals, info) M.after_fight(winner, totals, info) end,
        on_quit = function() M.finish() end,
    })
end

function M.after_fight(winner, totals, info)
    local run = M.run
    local opp = run.opponent
    run.score = totals and totals[1] or run.score
    local won = winner == 0
    if won then run.ladder:beat(opp.pilot) end
    info = info or {}
    local health = info.health or { 0, 0 }
    scenes.switch(require("scenes.newsroom"), {
        won = won,
        health = won and health[1] or health[2],
        p1 = { pilot = run.pilot, har = run.har },
        p2 = { pilot = opp.pilot, har = opp.har },
        arena = opp.arena,
        photos = info.photos,
        on_next = function() M.next_fight() end,
        on_continue = function(yes)
            if yes then
                -- the score so far goes on the board; then the same pilot again
                local score = run.score
                run.score = 0
                M.scoreboard(run, score, function() M.vs() end)
            else
                M.finish()
            end
        end,
    })
end

--- The game is won: the ending, then the board.
function M.ending()
    local run = M.run
    scenes.switch(require("scenes.ending"), {
        pilot = run.pilot,
        on_done = function() M.finish() end,
    })
end

-- the SCOREBOARD with a score to enter, then `after`
function M.scoreboard(run, score, after)
    scenes.switch(require("scenes.scoreboard"), {
        pending = score > 0 and { score = score, har = run.har, pilot = run.pilot } or nil,
        on_done = after,
    })
end

--- The game is over: its score to the SCOREBOARD, then the menu.
function M.finish()
    local run = M.run
    M.run = nil
    if not run then scenes.switch(require("scenes.menu")); return end
    M.scoreboard(run, run.score, function() scenes.switch(require("scenes.menu")) end)
end

return M
