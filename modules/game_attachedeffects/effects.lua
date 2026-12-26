--[[
    register(id, name, thingId, thingType, config)
    config = {
        speed, disableWalkAnimation, shader, drawOnUI, opacity
        duration, loop, transform, hideOwner, followOwner, size{width, height}
        offset{x, y, onTop}, dirOffset[dir]{x, y, onTop},
        light { color, intensity}, drawOrder(only for tiles),
        bounce{minHeight, height, speed},
        pulse{minHeight, height, speed},
        fade{start, end, speed}

        onAttach, onDetach
    }
]]
--
AttachedEffectManager.register(1, 'Spoke Lighting', 12, ThingCategoryEffect, {
    speed = 0.5,
    onAttach = function(effect, owner)
        print('onAttach: ', effect:getId(), owner:getName())
    end,
    onDetach = function(effect, oldOwner)
        print('onDetach: ', effect:getId(), oldOwner:getName())
    end
})

-- Use the paperdoll system instead of attachedEffect for this kind of attachment, it’s more consistent.
AttachedEffectManager.register(2, 'Bat Wings', 307, ThingCategoryCreature, {
    speed = 5,
    disableWalkAnimation = true,
    shader = 'Outfit - Rainbow',
    followOwner = true,
    dirOffset = {
        [North] = { 0, -10, true },
        [East] = { 5, -5 },
        [South] = { -5, 0 },
        [West] = { -10, -5, true }
    },
    onAttach = function(effect, owner)
        owner:setBounce(0, 10, 5000)
    end,
    onDetach = function(effect, oldOwner)
        oldOwner:setBounce(0, 0)
    end
})

AttachedEffectManager.register(3, 'Angel Light', 50, ThingCategoryEffect, {
    opacity = 0.5,
    drawOnUI = false
})

AttachedEffectManager.register(4, 'Four Angel Light', 0, 0, {
    onAttach = function(effect, owner)
        local angelLight = g_attachedEffects.getById(3)
        local angelLight1 = angelLight:clone()
        local angelLight2 = angelLight:clone()
        local angelLight3 = angelLight:clone()
        local angelLight4 = angelLight:clone()

        angelLight1:setOffset(-50, 50, true)
        angelLight2:setOffset(50, 50, true)
        angelLight3:setOffset(50, -50, true)
        angelLight4:setOffset(-50, -50, true)

        effect:attachEffect(angelLight1)
        effect:attachEffect(angelLight2)
        effect:attachEffect(angelLight3)
        effect:attachEffect(angelLight4)
    end
})

AttachedEffectManager.register(5, 'Transform', 40, ThingCategoryCreature, {
    transform = true,
    duration = 5000,
    onAttach = function(effect, owner)
        local e = Effect.create()
        e:setId(7)
        owner:getTile():addThing(e)
    end,
    onDetach = function(effect, oldOwner)
        local e = Effect.create()
        e:setId(50)
        oldOwner:getTile():addThing(e)
    end
})

AttachedEffectManager.register(6, 'Lake Monster', 34, ThingCategoryEffect, {
    hideOwner = true,
    duration = 1500,
    -- loop = 1,
    onDetach = function(effect, oldOwner)
        local e = Effect.create()
        e:setId(54)
        oldOwner:getTile():addThing(e)
    end
})

AttachedEffectManager.register(7, 'Pentagram Aura', '/images/game/effects/pentagram', ThingExternalTexture, {
    size = { 128, 128 },
    offset = { 50, 45 }
})

AttachedEffectManager.register(8, 'Ki', '/images/game/effects/ki', ThingExternalTexture, {
    size = { 140, 110 },
    offset = { 60, 75, true },
    pulse = { 0, 50, 3000 },
    --fade = { 0, 100, 1000 },
})

AttachedEffectManager.register(9, 'Thunder', '/images/game/effects/thunder', ThingExternalTexture, {
    loop = 1,
    offset = { 215, 230 }
})

AttachedEffectManager.register(10, 'Dynamic Effect', 0, 0, {
    duration = 500,
    onAttach = function(effect, owner)
        local spriteSize = g_gameConfig.getSpriteSize()
        local length = 3

        local missile = AttachedEffect.create(38, ThingCategoryMissile)
        missile:setDuration(effect:getDuration())
        missile:setDirection(5)
        missile:setOffset(spriteSize * length, 0)
        missile:setBounce(0, 15, 1000)
        missile:move(Position.translated(owner:getPosition(), -length, 0), owner:getPosition())
        effect:attachEffect(missile)

        missile = AttachedEffect.create(38, ThingCategoryMissile)
        missile:setDuration(effect:getDuration())
        missile:setDirection(3)
        missile:setOffset(-(spriteSize * length), 0)
        missile:setBounce(0, 15, 1000)
        missile:move(Position.translated(owner:getPosition(), length, 0), owner:getPosition())

        effect:attachEffect(missile)
    end,
    onDetach = function(effect, oldOwner)
        local e = Effect.create()
        e:setId(50)
        oldOwner:getTile():addThing(e)
    end
})

AttachedEffectManager.register(11, 'Bat', 307, ThingCategoryCreature, {
    speed = 0.5,
    offset = { 0, 0 },
    bounce = { 20, 20, 2000 }
})

-- Fireballs (effect 111) around an owner, drawn here because the server has
-- no sub-tile positions: every frame a ball's pixel offset is recomputed
-- around the creature's own draw point, which already carries the walk
-- offset, so it stays glued to a moving boss. The offset is subtracted at
-- draw time (AttachedEffect::draw), hence the negation. A ball on the lower
-- half is drawn in front of the owner and on the upper half behind it, which
-- is what makes it read as going around rather than across.
--
-- The orbit is squashed because the view is oblique: a true circle in pixels
-- reads as a hoop stood on edge. Distances measured in tiles are not.
--
-- Both effects below are turned on by the server over the attached-effect
-- opcode (attachedeffects.lua); which bosses wear which is decided in
-- data/scripts/boss_skills/attached_effects.lua.
local function placeBall(ball, angle, distance, squash)
    local x = math.cos(angle) * distance
    local y = math.sin(angle) * distance * squash
    ball:setOffset(-math.floor(x + 0.5), -math.floor(y + 0.5))
    ball:setOnTop(y > 0)
end

-- Parked, not worn by anyone: one ball orbiting, plus a ring of pushCount
-- balls pushed pushRadius out in every direction at once and pulled back
-- every pushEveryMs. Each pushed ball is a throwaway attached effect with a
-- duration, so the client detaches it by itself; this only moves it while
-- it lives.
AttachedEffectManager.register(12, 'Orbit_multi_proj', 111, ThingCategoryEffect, {
    speed = 1,
    onAttach = function(effect, owner)
        local radius, squash, lapMs = 24, 0.55, 2000
        local pushEveryMs, pushMs, pushRadius, pushCount = 10000, 3000, 5 * 32, 8
        local started = g_clock.millis()
        local lastPush = 0
        local push = nil

        effect.orbit = cycleEvent(function()
            local now = g_clock.millis()
            local elapsed = now - started
            placeBall(effect, (elapsed % lapMs) / lapMs * 2 * math.pi, radius, squash)

            local pushIndex = math.floor(elapsed / pushEveryMs)
            if pushIndex > lastPush then
                lastPush = pushIndex
                push = { started = now, balls = {} }
                for i = 1, pushCount do
                    local ball = AttachedEffect.create(111, ThingCategoryEffect)
                    ball:setDuration(pushMs)
                    owner:attachEffect(ball)
                    push.balls[i] = ball
                end
            end

            if push then
                local progress = (now - push.started) / pushMs
                if progress >= 1 then
                    push = nil
                else
                    local distance = math.sin(math.pi * progress) * pushRadius
                    for i, ball in ipairs(push.balls) do
                        placeBall(ball, (i - 1) / pushCount * 2 * math.pi, distance, 1)
                    end
                end
            end
        end, 16)
    end,
    onDetach = function(effect, oldOwner)
        removeEvent(effect.orbit)
        effect.orbit = nil
    end
})

-- One ball orbiting at radius; after every restMs it keeps turning while its
-- orbit widens to farRadius over outMs and narrows back over inMs, so on the
-- way out and back it sweeps every direction. outMs / lapMs is how many
-- times it goes round on the way out -- three, at these numbers -- which is
-- what keeps it from reading as a dash off to one side.
--
-- farRadius is in tiles, so the squash is eased out as the orbit widens:
-- hoop-shaped close to the body, a true five-tile circle at full reach.
AttachedEffectManager.register(13, 'Orbiting Fireball', 111, ThingCategoryEffect, {
    speed = 1,
    onAttach = function(effect, owner)
        local radius, farRadius, squash, lapMs = 24, 5 * 32, 0.55, 2000
        local restMs, outMs, inMs = 10000, 6000, 6000
        local cycleMs = restMs + outMs + inMs
        local started = g_clock.millis()

        effect.orbit = cycleEvent(function()
            local elapsed = g_clock.millis() - started
            local angle = (elapsed % lapMs) / lapMs * 2 * math.pi

            local phase = elapsed % cycleMs
            local reach = 0
            if phase >= restMs + outMs then
                reach = 1 - (phase - restMs - outMs) / inMs
            elseif phase >= restMs then
                reach = (phase - restMs) / outMs
            end

            local distance = radius + (farRadius - radius) * reach
            placeBall(effect, angle, distance, squash + (1 - squash) * reach)
        end, 16)
    end,
    onDetach = function(effect, oldOwner)
        removeEvent(effect.orbit)
        effect.orbit = nil
    end
})

-- Tainted and Corrupted spawn portals (OTSERV variant_config.lua
-- spawnEffects): the server names them 40 and 41, which are not registered
-- themselves -- attachedeffects.lua's SPAWN_PORTALS plays each as its three
-- parts on the corpse tile: 897/900 opening, 898/901 the loop, 899/902 the
-- explosion the monster steps out of, 96x96 centred on the tile so the
-- blast reaches past it, and 903/904 as it arrives. Drawn by
-- make_spawn_portals.ps1.
for v, variant in ipairs({ 'tainted', 'corrupted' }) do
    local first = 897 + 3 * (v - 1)
    -- All three above everything, or a corpse bigger than its tile (a
    -- demon's 2x2) is drawn over the portal it is lying in.
    AttachedEffectManager.register(first, 'Spawn portal ' .. variant .. ' open', '/images/game/effects/spawn_portal_' .. variant .. '_open', ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(first + 1, 'Spawn portal ' .. variant .. ' loop', '/images/game/effects/spawn_portal_' .. variant .. '_loop', ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(first + 2, 'Spawn portal ' .. variant .. ' explode', '/images/game/effects/spawn_portal_' .. variant .. '_explode', ThingExternalTexture, {
        offset = { 32, 32, true },
        drawOrder = 4
    })
    -- 903/904: the monster arriving, the game's teleport sparkle in the
    -- portal's green, in place of the blue one the server leaves out.
    AttachedEffectManager.register(902 + v, 'Spawn portal ' .. variant .. ' appear', '/images/game/effects/spawn_portal_' .. variant .. '_appear', ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
end

-- Tether beam between Latrivan and Golgordan (attachedeffects.lua, opcode
-- 73, kept alive by the server's once-a-second refresh): one looping
-- segment per tile of the path, drawn under creatures so the brothers and
-- anyone in the beam stand on it. A segment is shaped by where the beam
-- enters the tile and where it leaves, so a stepped path still joins up:
-- id = 50 + 9 * entry + exit, directions 0 N, 1 NE, 2 E, 3 SE, 4 S, 5 SW,
-- 6 W, 7 NW and 8 for "starts/ends here" (OTSERV brothers_link.lua
-- computes the id). Energy flows entry to exit. Textures generated by
-- script, like the shine.
for entry = 0, 8 do
    for exit = 0, 8 do
        if entry ~= exit and not (entry == 8 and exit == 8) then
            AttachedEffectManager.register(50 + 9 * entry + exit, 'Tether Beam ' .. entry .. '>' .. exit,
                '/images/game/effects/tether_beam_' .. entry .. '_' .. exit, ThingExternalTexture, {
                    offset = { 0, 0, false }
                })
        end
    end
end

-- The ball riding the tether (attachedeffects.lua, opcode 73 "ballrun"):
-- one breathing orb that the client glides along the route with
-- AttachedEffect:move, drawn above creatures, unlike the beam.
AttachedEffectManager.register(131, 'Tether Ball', '/images/game/effects/tether_ball', ThingExternalTexture, {
    offset = { 0, 0, true }
})

-- Flamethrower jets from the pillar traps (attachedeffects.lua, opcode 73
-- held effects, OTSERV data/scripts/flamethrowers/flamethrowers.lua): a
-- narrow nozzle on the tile in front of the pillar, rolling body tiles and
-- a ragged tip on the newest tile, each looping without a seam and drawn
-- over whoever stands in the fire; a jet only one tile long is a spout,
-- nozzle and tip in one. id = 132 + 16 * palette + 4 * direction +
-- segment, palettes purple 0 / fire 1, directions n 0 / e 1 / s 2 / w 3,
-- segments nozzle 0 / body 1 / tip 2 / spout 3. Textures generated by
-- script.
for p, palette in ipairs({ 'purple', 'fire' }) do
    for d, dir in ipairs({ 'n', 'e', 's', 'w' }) do
        for s, segment in ipairs({ 'nozzle', 'body', 'tip', 'spout' }) do
            AttachedEffectManager.register(132 + 16 * (p - 1) + 4 * (d - 1) + (s - 1),
                'Flame ' .. palette .. ' ' .. dir .. ' ' .. segment,
                '/images/game/effects/flame_' .. palette .. '_' .. dir .. '_' .. segment, ThingExternalTexture, {
                    offset = { 0, 0, true }
                })
        end
    end
end

-- Blaze: the flamethrower's second look (OTSERV flamethrowers.lua, style
-- "blaze"), same four segments per direction at 164 + 16 * palette + 4 *
-- direction + segment.
for p, palette in ipairs({ 'purple', 'fire' }) do
    for d, dir in ipairs({ 'n', 'e', 's', 'w' }) do
        for s, segment in ipairs({ 'nozzle', 'body', 'tip', 'spout' }) do
            AttachedEffectManager.register(164 + 16 * (p - 1) + 4 * (d - 1) + (s - 1),
                'Blaze ' .. palette .. ' ' .. dir .. ' ' .. segment,
                '/images/game/effects/blaze_' .. palette .. '_' .. dir .. '_' .. segment, ThingExternalTexture, {
                    offset = { 0, 0, true }
                })
        end
    end
end

-- The gliding pair of each look, per palette and direction, that
-- attachedeffects.lua slides along the jet with AttachedEffect:move while
-- it grows ("jetgrow") and back while it retracts ("jetretract"):
--   the TIP, the look's own tip image registered again at 212 + 4 *
--   palette + direction (flame) / 196 + ... (blaze), at the missile's draw
--   order so it paints over the body tiles behind it whatever order the
--   map draws them in;
--   the TAIL, id 8 higher, a body whose first third is clear, drawn one
--   tile BEHIND the anchor in the tile's bottom pass so the bodies come
--   after it and it only shows in the gap between the last lit body and
--   the tip. It cannot sit below the bodies by draw order: the next order
--   down is the ground borders', and a grass border on a neighbouring
--   tile then paints over it. So it stays at the bodies' order and is
--   submitted before them instead: the map draws tiles in coordinate
--   order, so attachedeffects.lua attaches it to the tile behind the
--   anchor for a jet flowing east or south (drawn before the anchor) and
--   to the anchor itself for west or north (the tile behind is drawn
--   after), and the offset here puts the image one tile behind in the
--   latter case.
for p, palette in ipairs({ 'purple', 'fire' }) do
    for d, dir in ipairs({ 'n', 'e', 's', 'w' }) do
        local tailOffset = ({ n = { 0, -32, false }, e = { 0, 0, false }, s = { 0, 0, false }, w = { -32, 0, false } })[dir]
        for _, look in ipairs({ { first = 212, name = 'flame' }, { first = 196, name = 'blaze' } }) do
            AttachedEffectManager.register(look.first + 4 * (p - 1) + (d - 1), look.name .. ' ' .. palette .. ' ' .. dir .. ' gliding tip',
                '/images/game/effects/' .. look.name .. '_' .. palette .. '_' .. dir .. '_tip', ThingExternalTexture, {
                    offset = { 0, 0, true },
                    drawOrder = 4 -- DrawOrder::FIFTH, above all, like a missile
                })
            AttachedEffectManager.register(look.first + 8 + 4 * (p - 1) + (d - 1), look.name .. ' ' .. palette .. ' ' .. dir .. ' gliding tail',
                '/images/game/effects/' .. look.name .. '_' .. palette .. '_' .. dir .. '_tail', ThingExternalTexture, {
                    offset = tailOffset
                })
        end
    end
end

-- The Shackled Demon's chains (OTSERV data/scripts/shackled_demon/,
-- opcode 73 held/timed effects on the demon's TILE, not on the creature,
-- so the bloodlust pulse that scales the creature leaves them alone): a
-- 64x64 image over the 2x2 demon sprite, offset 32,32 so it covers the
-- same square the sprite is drawn in from the tile's point. 228 loops
-- while it is chained, 229 is the one-shot break sent with a duration so
-- it runs out by itself. Drawn by make_shackles.js.
AttachedEffectManager.register(228, 'Shackles', '/images/game/effects/shackles', ThingExternalTexture, {
    offset = { 32, 32, true }
})
AttachedEffectManager.register(229, 'Shackles break', '/images/game/effects/shackles_break', ThingExternalTexture, {
    offset = { 32, 32, true }
})
-- The Impaled Demon's wall chains: spikes in its back chained to rings in
-- the wall three tiles behind. 160x160 on the tile, drawn in the tile's
-- bottom pass (onTop false), before the creature, so the chains rise from
-- the back rather than over the face; offset 80,128 puts the sprite's
-- square in the bottom 64 rows, 48 px in from each side so the freed
-- chains can whip sideways without touching the edge, and the rings 84 px
-- above the spikes. 230 loops, 231 is the one-shot break (16 frames,
-- 1.6 s). Drawn by make_wallchains.js.
AttachedEffectManager.register(230, 'Wall chains', '/images/game/effects/wallchains', ThingExternalTexture, {
    offset = { 80, 128, false }
})
AttachedEffectManager.register(231, 'Wall chains break', '/images/game/effects/wallchains_break', ThingExternalTexture, {
    offset = { 80, 128, false }
})

-- Annihilon's Stomp (OTSERV data/spells/scripts/bosses/annihilon_stomp.lua):
-- the ground shattering across the 7x7 circle around him, one 224x224
-- animation cut into 49 tile pieces, because a single image on his tile
-- would be painted over by the ground of every tile drawn after it. Piece
-- (row, col) of the square is 232 + row * 7 + col, laid on its own tile
-- in the bottom pass (over the ground, under items and creatures) by the
-- "area" verb of opcode 73 (attachedeffects.lua), all 49 in one message.
-- Drawn by make_shatter.js; the corner pieces are empty.
for row = 0, 6 do
    for col = 0, 6 do
        AttachedEffectManager.register(232 + row * 7 + col, 'Shatter ' .. row .. ',' .. col, '/images/game/effects/shatter/shatter_' .. row .. '_' .. col, ThingExternalTexture, {
            offset = { 0, 0, false }
        })
    end
end
-- The stone rain's warning: a target on the tile a stone is about to hit,
-- its inner ring closing over the 1.2 s the server holds it, sent timed
-- so it closes as the stone lands. Under creatures. Drawn by
-- make_warning.js.
AttachedEffectManager.register(281, 'Stone warning', '/images/game/effects/stone_warning', ThingExternalTexture, {
    offset = { 0, 0, false }
})
-- The stones themselves, three sizes the server picks from at random:
-- 32x96, the bottom 32 rows on the tile and the 64 above it the air the
-- rock falls through, so offset 0,64; over creatures, since it lands on
-- them. 16 frames at 60 ms: a 300 ms fall, then the impact, the pieces
-- and the dust. The server sends it 300 ms before the damage so the
-- impact frame is the hit. Drawn by make_stone.js.
for variant = 1, 3 do
    AttachedEffectManager.register(281 + variant, 'Falling stone ' .. variant, '/images/game/effects/stone_' .. variant, ThingExternalTexture, {
        offset = { 0, 64, true }
    })
end

-- Effect ids 20-31 were the floor rarity shine: three rarities x four sweep
-- axes of 32x32 glint textures laid on the tile. The shine is a fragment
-- shader worn by the item now (game_shaders ITEM_SHADERS, driven from
-- attachedeffects.lua), so it is masked by the sprite instead of the tile and
-- needs no texture or axis of its own. The ids are free.

-- The viscount statues' eyes, held on the statue's own tile while it is lit
-- (data/scripts/viscounts/viscounts_statues.lua, extended opcode 73). Two
-- textures because the circle uses two sprites: server 9239 faces one way and
-- 9240 the other, and their faces are nowhere near the same place. The glow is
-- baked into a 64x64 canvas -- the size of the statues' own 2x2 sprite -- at
-- the eye pixels, which is why both can use the plain 2x2 tile offset below
-- and nothing has to be worked out per statue at run time.
--
-- TO MOVE THE EYES: tools/effect-generators/make_statue_eyes.ps1 holds a pupil
-- pair per statue and rebuilds both textures. Canvas pixel (x, y) is sprite
-- pixel (x, y): neither statue has a dat displacement, an item is drawn at
-- dest - displacement - 32 (ThingType::draw) and this texture at dest - offset
-- (AttachedEffect::draw), so with offset 32 the two frames coincide. Checked
-- by matching the sprite into an in-game screenshot at the client's 2.25
-- scale: the glow landed within half a pixel of where the canvas said. The
-- sockets were read off the sprite with a gamma lift, not off screenshots.
-- 9240 faces east, so its pair is vertical.
--
-- fade breathes it rather than an animated texture: one still frame and the
-- client does the pulsing, which is why there is no APNG here.
-- light 180 is pure red: Color::from8bit multiplies out to r 255, g 0, b 0.
AttachedEffectManager.register(285, 'Statue eyes A', '/images/game/effects/statue_eyes_a', ThingExternalTexture, {
    offset = { 32, 32, true },
    fade = { 45, 100, 700 },
    light = { color = 180, intensity = 2 }
})
AttachedEffectManager.register(286, 'Statue eyes B', '/images/game/effects/statue_eyes_b', ThingExternalTexture, {
    offset = { 32, 32, true },
    fade = { 45, 100, 700 },
    light = { color = 180, intensity = 2 }
})

-- Lord Morvane's throws (OTSERV data/scripts/boss_skills/morvane_throws.lua;
-- opcode 73 "axes" and "spear" and opcode 71 "lunge" in attachedeffects.lua;
-- textures by tools/effect-generators/make_morvane.ps1).
-- 287: the warning under every tile a throw is about to cross, a looping
-- pulse the server holds for the length of the warning. Under creatures.
AttachedEffectManager.register(287, 'Blade warning', '/images/game/effects/blade_warning', ThingExternalTexture, {
    offset = { 0, 0, false }
})
-- 288/289: the two axes, spinning opposite ways so they can be told apart
-- as they cross; 299/300 their shadows, one id each because they sit on
-- the same tile. All four ride the throw tile and are moved by offset
-- every frame: the axes above everything, like a missile, the shadows at
-- the borders' order so they lie on the ground under whoever they pass.
AttachedEffectManager.register(288, 'Throwing axe', '/images/game/effects/axe_cw', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
AttachedEffectManager.register(289, 'Throwing axe, widdershins', '/images/game/effects/axe_ccw', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
for n = 1, 2 do
    AttachedEffectManager.register(298 + n, 'Throwing axe shadow ' .. n, '/images/game/effects/axe_shadow', ThingExternalTexture, {
        offset = { 0, 0, false },
        drawOrder = 1
    })
end
-- 290-293: the spear in flight, one per direction N/E/S/W, glided by
-- AttachedEffect:move; 294-297: stuck in the wall, the same order; 298:
-- lying on the floor where there was no wall. All 64x64 with the tile as
-- the middle square (offset 16,16), so the stuck head can reach 6 px into
-- the wall tile: a wall drawn after this tile covers it, one drawn before
-- is painted over at its face, and either way the head is in the wall.
for d, dir in ipairs({ 'n', 'e', 's', 'w' }) do
    AttachedEffectManager.register(289 + d, 'Spear flying ' .. dir, '/images/game/effects/spear_fly_' .. dir, ThingExternalTexture, {
        offset = { 16, 16, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(293 + d, 'Spear stuck ' .. dir, '/images/game/effects/spear_stuck_' .. dir, ThingExternalTexture, {
        offset = { 16, 16, true }
    })
end
AttachedEffectManager.register(298, 'Spear dropped', '/images/game/effects/spear_drop', ThingExternalTexture, {
    offset = { 16, 16, true }
})
-- 301-324: a throwing dagger in flight at r * 15 degrees clockwise from
-- east, r = id - 301, above everything; 325-348 the same dagger lying
-- where it landed, under creatures. The fan flies at any angle, so
-- attachedeffects.lua picks the nearest rotation.
for r = 0, 23 do
    AttachedEffectManager.register(301 + r, 'Throwing dagger ' .. (r * 15), '/images/game/effects/dagger_' .. r, ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(325 + r, 'Landed dagger ' .. (r * 15), '/images/game/effects/dagger_' .. r .. '_land', ThingExternalTexture, {
        offset = { 0, 0, false }
    })
end
-- 349-352 / 353-356: the spear flying and stuck along the diagonals, in
-- the server's order south-west, south-east, north-west, north-east
-- (directions 4-7), the same 64x64 layout as the cardinals at 290-297.
for d, dir in ipairs({ 'sw', 'se', 'nw', 'ne' }) do
    AttachedEffectManager.register(348 + d, 'Spear flying ' .. dir, '/images/game/effects/spear_fly_' .. dir, ThingExternalTexture, {
        offset = { 16, 16, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(352 + d, 'Spear stuck ' .. dir, '/images/game/effects/spear_stuck_' .. dir, ThingExternalTexture, {
        offset = { 16, 16, true }
    })
end
-- 357-380: the dagger stuck head-first in the wall its lane ran into, one
-- per rotation like 301-324, on a 64x64 canvas with the tile as its
-- middle square so the tip can reach 6 px into the wall tile; quivers,
-- then rests. Held on the last floor tile of the lane.
for r = 0, 23 do
    AttachedEffectManager.register(357 + r, 'Stuck dagger ' .. (r * 15), '/images/game/effects/dagger_' .. r .. '_stuck', ThingExternalTexture, {
        offset = { 16, 16, true }
    })
end
-- 381/382: the wound, worn by whoever a dagger (small) or the spear (big)
-- hits, put on with opcode 71 "attach" by OTSERV morvane_throws.lua and
-- taken off by its own duration; a second hit inside that is one mark.
-- The splat sits at 12,12 of the canvas, about mid-torso with the
-- outfit's displacement. Drawn by make_morvane.ps1.
AttachedEffectManager.register(381, 'Dagger wound', '/images/game/effects/wound_small', ThingExternalTexture, {
    offset = { 0, 0, true },
    followOwner = true,
    duration = 550
})
AttachedEffectManager.register(382, 'Spear wound', '/images/game/effects/wound_big', ThingExternalTexture, {
    offset = { 0, 0, true },
    followOwner = true,
    duration = 550
})
-- 383-390: the cleave that ends a Dagger Burst, one per direction in the
-- server's own order (0-3 the cardinals N/E/S/W, 4-7 the slants
-- SW/SE/NW/NE), so the message is SLASH_EFFECT + direction. 96x96 with
-- Morvane's own tile as the middle square (offset 32,32), which is what
-- lets one arc reach across all three tiles it cuts; at the missile's
-- draw order, so it paints over the creatures standing in it rather than
-- being covered by the ground of the tiles drawn after his. Laid with the
-- plain "on" verb for its own length and gone when that runs out.
for d, dir in ipairs({ 'n', 'e', 's', 'w', 'sw', 'se', 'nw', 'ne' }) do
    AttachedEffectManager.register(382 + d, 'Morvane cleave ' .. dir, '/images/game/effects/slash_' .. dir, ThingExternalTexture, {
        offset = { 32, 32, true },
        drawOrder = 4
    })
end

-- Annihilon's Chained Spike (OTSERV data/scripts/boss_skills/annihilon_hook.lua;
-- opcode 73 "chain" in attachedeffects.lua; textures by
-- tools/effect-generators/make_madareth.ps1). The lane's red warning tiles
-- are 287 above -- one warning tile serves both bosses, since it says the
-- same thing for both: something is about to cross here.
-- 403-450: the spike in flight and stuck in whoever it caught, ONE PER 7.5
-- DEGREES around the circle, so the id is 403 + rotation. A lane is laid
-- through the player it was thrown at rather than snapped to one of eight
-- rays (see the "chain" verb in attachedeffects.lua), so the spike has to
-- lie along whatever angle that came out at; 48 of them leaves it at most
-- 3.75 degrees off the line it is flying, which is about a pixel across its
-- own length. 64x64 with the tile as the middle square, like the spear at
-- 290-297: the barbs reach past the tile's edge, which is what puts them in
-- the creature standing on the next tile rather than short of it. Glided by
-- AttachedEffect:move, at the missile's draw order so it paints over what
-- it is dragging.
for r = 0, 47 do
    AttachedEffectManager.register(403 + r, 'Madareth spike ' .. (r * 7.5), '/images/game/effects/hook_' .. r, ThingExternalTexture, {
        offset = { 16, 16, true },
        drawOrder = 4
    })
end
-- The links themselves are NOT registered here: the chain between his body
-- and each spike is drawn by the 'Map - Hook Chain' map shader, over the
-- finished map. It was 24 rotated textures laid one per tile step, and the
-- reason that had to go is written up in shaders/fragment/hook_chain.frag --
-- in short, an attached effect is drawn in its own tile's pass, so the part
-- of a link that hung over into a neighbouring tile was painted over by that
-- tile's creatures and top items, and the run came out in pieces.

-- Hellgorak's soul sigil (OTSERV data/creaturescripts/scripts/bosses/
-- hellgorak_room.lua; textures by tools/effect-generators/make_hellgorak.ps1).
-- 451: the tile his ward calls for a soul on, held with the plain "on" verb
-- of opcode 73 at remainingMs 0 and refreshed on the room's own clock, so a
-- sigil the server stops talking about drops off by itself. Under creatures,
-- because the whole mechanic is a player standing in it.
--
-- This replaced a pulsed CONST_ME_MAGIC_RED, and the reason is the reason the
-- texture looks the way it does: a handful of sparks in the middle of a tile
-- cannot be seen across a room and is hidden completely by whoever is standing
-- on it. Everything bright here is at the tile's EDGE -- the ring, the corner
-- ticks -- which is the part a body does not cover. The light is what finds it
-- from the far side of the ward; 206 is (255, 204, 102) through
-- Color::from8bit, the same warm gold as the texture.
AttachedEffectManager.register(451, 'Soul sigil', '/images/game/effects/soul_sigil', ThingExternalTexture, {
    offset = { 0, 0, false },
    light = { color = 206, intensity = 3 }
})

-- The elemental spell animations (OTSERV data/scripts/elemental_fx/
-- elemental_fx.lua, the ElementalFx library and its GOD command /fx;
-- textures by tools/effect-generators/make_elements.ps1): six elements x
-- twelve kinds of thing a spell can look like, at 500 + 60 * element +
-- kind offset, so a server script picks an element by adding its 60.
-- Element order and the kind offsets live in three places -- the
-- generator (ELEMENT_ORDER, the file names), this loop and
-- elemental_fx.lua (ELEMENTS, KIND) -- and must stay the same.
--
-- Which side of the creature a texture is drawn on is what sizes it: aura
-- and the eruption's cracks are under creatures and 32x32, since an
-- attached effect is drawn in its own tile's pass and the ground of every
-- tile drawn after paints over the overhang (Annihilon's shatter is cut
-- into 49 pieces for that reason); everything over creatures is drawn at
-- the missile's order (4) and can be as big as it likes. The offset is
-- where the TILE's top-left corner sits in the texture.
--
--   +0..15  missile   64x64, tile the middle square, r * 22.5 degrees
--                     clockwise from east; glided by the "glide" verb
--   +16     impact    64x64, tile the middle square
--   +17     nova      160x160, caster's tile the middle square
--   +18     aura      32x32, worn by the creature, under it
--   +19/20  eruption  cracks 32x32 under, column 64x96 over (tile the
--                     bottom 32 rows)
--   +21..23 slice     64x64, tile the middle square: \, / and both
--   +24..27 wave      N/E/S/W; north is 160x192 with the caster's tile
--                     the bottom middle square, the others are quarter
--                     turns of it, so the tile moves with the turn
--   +28..35 beam      body per direction, 32x32 on the tile, in the
--                     server's order N E S W SW SE NW NE
--   +36..43 beamhead  64x64 tile the middle square, the same order
--   +44     vortex    64x64, tile the middle square
--   +45     fall      64x96, tile the bottom 32 rows
--   +46     orbit     96x96 worn by the creature, over it, tile the
--                     middle square
--   +47     pillar    64x128, tile the bottom 32 rows
local ELEMENT_FX_FIRST = 500
local ELEMENT_FX_STRIDE = 60
local ELEMENT_FX_ORDER = { 'earth', 'ice', 'energy', 'fire', 'death', 'physical' }
local ELEMENT_FX_DIRS = { 'n', 'e', 's', 'w', 'sw', 'se', 'nw', 'ne' }
-- caster tile's top-left in each wave texture: north is drawn, the rest
-- are quarter turns of it (see Make-Wave), which carry the tile with them
local ELEMENT_FX_WAVE_OFFSET = { n = { 64, 160 }, e = { 0, 64 }, s = { 64, 0 }, w = { 160, 64 } }
for e, element in ipairs(ELEMENT_FX_ORDER) do
    local base = ELEMENT_FX_FIRST + (e - 1) * ELEMENT_FX_STRIDE
    local path = '/images/game/effects/elements/' .. element .. '_'
    local label = element:sub(1, 1):upper() .. element:sub(2) .. ' '
    for r = 0, 15 do
        AttachedEffectManager.register(base + r, label .. 'missile ' .. (r * 22.5), path .. 'missile_' .. r, ThingExternalTexture, {
            offset = { 16, 16, true },
            drawOrder = 4
        })
    end
    AttachedEffectManager.register(base + 16, label .. 'impact', path .. 'impact', ThingExternalTexture, {
        offset = { 16, 16, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(base + 17, label .. 'nova', path .. 'nova', ThingExternalTexture, {
        offset = { 64, 64, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(base + 18, label .. 'aura', path .. 'aura', ThingExternalTexture, {
        offset = { 0, 0, false },
        followOwner = true
    })
    AttachedEffectManager.register(base + 19, label .. 'eruption cracks', path .. 'erupt_ground', ThingExternalTexture, {
        offset = { 0, 0, false }
    })
    AttachedEffectManager.register(base + 20, label .. 'eruption column', path .. 'erupt_column', ThingExternalTexture, {
        offset = { 16, 64, true },
        drawOrder = 4
    })
    for v = 1, 3 do
        AttachedEffectManager.register(base + 20 + v, label .. 'slice ' .. v, path .. 'slice_' .. v, ThingExternalTexture, {
            offset = { 16, 16, true },
            drawOrder = 4
        })
    end
    for d = 1, 4 do
        local dir = ELEMENT_FX_DIRS[d]
        AttachedEffectManager.register(base + 23 + d, label .. 'wave ' .. dir, path .. 'wave_' .. dir, ThingExternalTexture, {
            offset = { ELEMENT_FX_WAVE_OFFSET[dir][1], ELEMENT_FX_WAVE_OFFSET[dir][2], true },
            drawOrder = 4
        })
    end
    for d, dir in ipairs(ELEMENT_FX_DIRS) do
        AttachedEffectManager.register(base + 27 + d, label .. 'beam ' .. dir, path .. 'beam_' .. dir, ThingExternalTexture, {
            offset = { 0, 0, true },
            drawOrder = 4
        })
        AttachedEffectManager.register(base + 35 + d, label .. 'beam head ' .. dir, path .. 'beamhead_' .. dir, ThingExternalTexture, {
            offset = { 16, 16, true },
            drawOrder = 4
        })
    end
    AttachedEffectManager.register(base + 44, label .. 'vortex', path .. 'vortex', ThingExternalTexture, {
        offset = { 16, 16, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(base + 45, label .. 'fall', path .. 'fall', ThingExternalTexture, {
        offset = { 16, 64, true },
        drawOrder = 4
    })
    AttachedEffectManager.register(base + 46, label .. 'orbit', path .. 'orbit', ThingExternalTexture, {
        offset = { 32, 32, true },
        followOwner = true
    })
    AttachedEffectManager.register(base + 47, label .. 'pillar', path .. 'pillar', ThingExternalTexture, {
        offset = { 16, 96, true },
        drawOrder = 4
    })
end

-- King Thorgrim Deepcrown (OTSERV data/scripts/boss_skills/deepcrown_skills.lua).
-- 452: the lit fuse of the blasting kegs he no longer throws, the yellow spark
-- (dat effect 4); kept for a server from before the throne.
AttachedEffectManager.register(452, 'Keg fuse', 4, ThingCategoryEffect, {
    speed = 0.6,
    offset = { 0, 0, true }
})
-- 462: the ward he wears while his Royal Guard lives or he sits his throne,
-- the yellow rings (dat effect 8), attached and detached over opcode 71.
AttachedEffectManager.register(462, 'Deepcrown ward', 8, ThingCategoryEffect, {
    speed = 0.7,
    offset = { 0, 0, true }
})
-- 466-471: his kegs and beer, drawn by make_deepcrown_kegs.ps1.
-- 466/467: a keg rolling west/east, glided over opcode 73 "glide", 64x64
-- with the tile as the middle square. In the tile's own turn, not drawOrder 4 like a
-- missile, so it rolls behind the pillars south of its row.
for i, side in ipairs({ 'west', 'east' }) do
    AttachedEffectManager.register(465 + i, 'Deepcrown keg rolling ' .. side, '/images/game/effects/deepcrown_keg_roll_' .. side, ThingExternalTexture, {
        offset = { 16, 16, true }
    })
end
-- 468: a keg dropping onto the tile and breaking, 64x128 with the tile as
-- the bottom middle square, over creatures since it lands on them.
AttachedEffectManager.register(468, 'Deepcrown keg falling', '/images/game/effects/deepcrown_keg_fall', ThingExternalTexture, {
    offset = { 16, 96, true }
})
-- 469: a rolling keg bursting, the glide's landing.
AttachedEffectManager.register(469, 'Deepcrown keg burst', '/images/game/effects/deepcrown_keg_burst', ThingExternalTexture, {
    offset = { 16, 16, true },
    drawOrder = 4
})
-- 1000-1255: a tile of the beer a falling keg leaves, under creatures,
-- held for its 15 s. The server sends 1000 + the mask of the tile's wet
-- neighbours (N 1, NE 2, E 4, SE 8, S 16, SW 32, W 64, NW 128), so touching
-- pools run into one splat. Drawn with the floor borders (drawOrder 1), so
-- it lies under every item, creature and rolling keg on the floor; a tile
-- draws it right after its own floor and carpet, and a piece never reaches
-- past its tile, so it also lies on the hall's red carpet.
for mask = 0, 255 do
    AttachedEffectManager.register(1000 + mask, 'Deepcrown beer ' .. mask,
        '/images/game/effects/deepcrown_beer_' .. mask, ThingExternalTexture, {
        offset = { 0, 0, false },
        drawOrder = 1
    })
end

-- Grakmor the Spiritcaller's fireball (OTSERV data/scripts/boss_skills/
-- grakmor_skills.lua; textures by tools/effect-generators/make_grakmor.ps1).
-- 480-495: the ball flying at rotation r * 22.5 degrees clockwise from east,
-- glided over opcode 73 "glide", 160x160 with the tile as the middle square
-- (GLIDE_ORIGINS in attachedeffects.lua carries that 64), over creatures.
for r = 0, 15 do
    AttachedEffectManager.register(480 + r, 'Grakmor fireball ' .. (r * 22.5),
        '/images/game/effects/grakmor_fireball_' .. r, ThingExternalTexture, {
        offset = { 64, 64, true },
        drawOrder = 4
    })
end
-- 496: his channel, embers spiralling into him, held on his tile with the
-- plain "on" verb of opcode 73 for the 2 s he is rooted, over creatures.
AttachedEffectManager.register(496, 'Grakmor channel', '/images/game/effects/grakmor_channel', ThingExternalTexture, {
    offset = { 16, 16, true },
    drawOrder = 4
})
-- 497: one tile of the smouldering wave, two embers rising, held
-- by the plain "on" verb for its 490 ms on every tile the wave reaches.
AttachedEffectManager.register(497, 'Grakmor spark', '/images/game/effects/grakmor_spark', ThingExternalTexture, {
    offset = { 0, 0, true }
})

-- Azerus's two orbs (OTSERV data/scripts/boss_skills/azerus_skills.lua;
-- textures by tools/effect-generators/make_azerus.ps1, cut from items 15574
-- and 18912): 860 the Corrupted Orb, 861 the Holy Orb, each glided over
-- opcode 73 "glide", 32x32 on the tile itself (GLIDE_ORIGINS in
-- attachedeffects.lua carries that 0), over creatures.
AttachedEffectManager.register(860, 'Azerus death orb', '/images/game/effects/azerus_death_orb', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
AttachedEffectManager.register(861, 'Azerus holy orb', '/images/game/effects/azerus_holy_orb', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
-- 862 the Corrupted Clone rising out of its portal and 863 burning back into
-- it (96x96, the clone's tile the middle square), 864 the orbs meeting
-- (64x64, the meeting tile the middle square), each played once on the
-- plain "on" verb. 865/866 the explosion that leaves 864, the game's own
-- explosion in violet and gold, played tile by tile by the "shock" verb
-- (attachedeffects.lua).
AttachedEffectManager.register(862, 'Azerus clone appear', '/images/game/effects/azerus_clone_appear', ThingExternalTexture, {
    offset = { 32, 32, true },
    drawOrder = 4
})
AttachedEffectManager.register(863, 'Azerus clone vanish', '/images/game/effects/azerus_clone_vanish', ThingExternalTexture, {
    offset = { 32, 32, true },
    drawOrder = 4
})
AttachedEffectManager.register(864, 'Azerus clash', '/images/game/effects/azerus_clash', ThingExternalTexture, {
    offset = { 16, 24, true },
    drawOrder = 4
})
AttachedEffectManager.register(865, 'Azerus wave violet', '/images/game/effects/azerus_wave_violet', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
AttachedEffectManager.register(866, 'Azerus wave gold', '/images/game/effects/azerus_wave_gold', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
-- His teleport (OTSERV azerus_skills.lua TELEPORT), 96x96 with his tile the
-- middle square, 10 frames at 50 ms, played once on the plain "on" verb while
-- the server hides him: 923 + facing * 8 + travel direction (facing 0 north
-- to 3 west, direction 0 north clockwise to 7 north-west) dissolves him off
-- the tile he leaves, 955 + travel direction gathers him on the one he
-- reaches, ending as him facing south.
for facing = 0, 3 do
    for dir = 0, 7 do
        AttachedEffectManager.register(923 + facing * 8 + dir, 'Azerus teleport leave ' .. facing .. ' ' .. dir,
            '/images/game/effects/azerus_tp_leave_' .. facing .. '_' .. dir, ThingExternalTexture, {
            offset = { 32, 32, true },
            drawOrder = 4
        })
    end
end
for dir = 0, 7 do
    AttachedEffectManager.register(955 + dir, 'Azerus teleport arrive ' .. dir,
        '/images/game/effects/azerus_tp_arrive_' .. dir, ThingExternalTexture, {
        offset = { 32, 32, true },
        drawOrder = 4
    })
end
-- His clock and his bolts (OTSERV azerus_skills.lua CLOCK, BOLT, PHANTOMS;
-- textures by make_azerus.ps1,
-- AzerusClockFx in azerus_clock_fx.cs). Directions are 0 north clockwise to
-- 7 north-west.
-- 1256 + direction: a warning pointer, the boss warning tile (287) with
-- chevrons pointing the way the arm on it will sweep, held under creatures on
-- the plain "on" verb until the arms appear.
for dir = 0, 7 do
    AttachedEffectManager.register(1256 + dir, 'Azerus clock pointer ' .. dir,
        '/images/game/effects/azerus_clock_pointer_' .. dir, ThingExternalTexture, {
        offset = { 0, 0, false }
    })
end
-- 1264/1265: a tile of the holy and the death arm, the game's yellow energy
-- in gold and in violet, played on every arm tile each step.
AttachedEffectManager.register(1264, 'Azerus arm holy', '/images/game/effects/azerus_arm_holy', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
AttachedEffectManager.register(1265, 'Azerus arm death', '/images/game/effects/azerus_arm_death', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
-- 1266: the game's teleport effect in gold, on players he moves.
AttachedEffectManager.register(1266, 'Azerus gold teleport', '/images/game/effects/azerus_gold_teleport', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
-- 1267 + direction: the death missile in violet, glided (opcode 73 "glide")
-- in place of the stock missile for his death bolt and the Profane Eye's.
for dir = 0, 7 do
    AttachedEffectManager.register(1267 + dir, 'Azerus death shot ' .. dir,
        '/images/game/effects/azerus_death_shot_' .. dir, ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
end

-- Madareth's Blood Rain (OTSERV data/spells/scripts/bosses/madareth_bloodlust.lua;
-- textures by tools/effect-generators/make_blood_rain.ps1), all three on the
-- plain "on" verb of opcode 73.
-- 463: the warning on a marked tile, 1.5 s, under creatures.
AttachedEffectManager.register(463, 'Blood rain warning', '/images/game/effects/blood_warning', ThingExternalTexture, {
    offset = { 0, 0, false }
})
-- 464: the blood falling onto it. 32x96 like the falling stones (offset 0,64),
-- over creatures since it lands on them; the server sends it 300 ms early so
-- the first splash is the hit.
AttachedEffectManager.register(464, 'Blood rain', '/images/game/effects/blood_rain', ThingExternalTexture, {
    offset = { 0, 64, true }
})
-- 465: the pool it leaves, looping for the pool's whole life, under creatures.
-- The server re-sends "on" every second with the time left, so a player who
-- walks up late still sees it, and "off" when Madareth drinks it.
AttachedEffectManager.register(465, 'Blood pool', '/images/game/effects/blood_pool', ThingExternalTexture, {
    offset = { 0, 0, false }
})

-- The Epic Boss Rift's two bosses (OTSERV data/scripts/boss_skills/
-- azrakhul_skills.lua and varzug_skills.lua; textures by
-- tools/effect-generators/make_rift_bosses.ps1, whose header lists every id).
-- All of them ride verbs that already exist: the brand and the skull fly by
-- "glide" and land with their impact, everything else is the plain "on" verb
-- of opcode 73, held for the length the server sends.
-- 870/890: in flight, 64x64 with the tile as the middle square, at the
-- missile's draw order. 871/891: the landing and a husk's burst, the same.
AttachedEffectManager.register(870, 'Rift brand', '/images/game/effects/rift_brand', ThingExternalTexture, {
    offset = { 16, 16, true },
    drawOrder = 4
})
AttachedEffectManager.register(871, 'Rift brand impact', '/images/game/effects/rift_brand_impact', ThingExternalTexture, {
    offset = { 16, 16, true },
    drawOrder = 4
})
-- 872: a corruption pool, under creatures: the mechanic is standing in it.
AttachedEffectManager.register(872, 'Rift corruption pool', '/images/game/effects/rift_pool', ThingExternalTexture, {
    offset = { 0, 0, false }
})
-- 873-876: Rending Claws on one tile, N/E/S/W, so the message is 873 + the
-- server's direction.
for d, dir in ipairs({ 'n', 'e', 's', 'w' }) do
    AttachedEffectManager.register(872 + d, 'Rift claws ' .. dir, '/images/game/effects/rift_claw_' .. dir, ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
end
-- 877: a fissure opening, under creatures; 878: the fire running it, over.
AttachedEffectManager.register(877, 'Rift fissure', '/images/game/effects/rift_crack', ThingExternalTexture, {
    offset = { 0, 0, false }
})
AttachedEffectManager.register(878, 'Rift fissure flame', '/images/game/effects/rift_flame', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
AttachedEffectManager.register(890, 'Rift wailing skull', '/images/game/effects/rift_skull', ThingExternalTexture, {
    offset = { 16, 16, true },
    drawOrder = 4
})
AttachedEffectManager.register(891, 'Rift skull burst', '/images/game/effects/rift_burst', ThingExternalTexture, {
    offset = { 16, 16, true },
    drawOrder = 4
})
-- 892: a bone shard running "\" (north-west/south-east), 893 "/".
AttachedEffectManager.register(892, 'Rift bone shard back','/images/game/effects/rift_shard_back', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
AttachedEffectManager.register(893, 'Rift bone shard forward', '/images/game/effects/rift_shard_fwd', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
-- 894: one tile of Soul Siphon's beam, re-held every step as it follows.
AttachedEffectManager.register(894, 'Rift soul siphon', '/images/game/effects/rift_siphon', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})
-- 895: a Grave Rising safe patch, under creatures, bright at the rim so it
-- still reads with a body on it (Hellgorak's sigil rule, see 451).
AttachedEffectManager.register(895, 'Rift grave rune', '/images/game/effects/rift_rune', ThingExternalTexture, {
    offset = { 0, 0, false },
    light = { color = 30, intensity = 2 }
})
-- 896: the dead clawing up where a husk rises.
AttachedEffectManager.register(896, 'Rift risen dead', '/images/game/effects/rift_rise', ThingExternalTexture, {
    offset = { 0, 0, true },
    drawOrder = 4
})

-- 910-921: the pickaxe swinging onto a mining node (OTSERV data/mining/mining.lua),
-- 910 + 2 * tier + side, tier 0 copper .. 5 rune, side 0 when the player stands
-- west of the node (or straight north/south), 1 east. 64x56, laid on the node's
-- tile, which is x 16-47, rows 24-55.
for t, tier in ipairs({ 'copper', 'iron', 'gold', 'mithril', 'adamant', 'rune' }) do
    for s, side in ipairs({ 'west', 'east' }) do
        AttachedEffectManager.register(910 + 2 * (t - 1) + (s - 1), 'Mining swing ' .. tier .. ' ' .. side,
            '/images/game/effects/mining/swing_' .. tier .. '_' .. side, ThingExternalTexture, {
                offset = { 16, 24, true },
                drawOrder = 4
            })
    end
end
-- 922: a firework on the player's tile when mining gives something besides the
-- ore. 64x64, the tile is the bottom-right square.
AttachedEffectManager.register(922, 'Mining find firework', '/images/game/effects/mining/find_firework', ThingExternalTexture, {
    offset = { 32, 32, true },
    drawOrder = 4
})

-- 971-977: sparkles over a corpse holding a drop the player ticked Sparkle on
-- (Colors page), in that drop's loot color: OTSERV data/loot_colors/
-- loot_colors.lua (LootColors.SPARKLE_EFFECTS) turns one on with opcode 73
-- and off once the corpse is opened, emptied or left. The client's own blue
-- sparkle (effect 13) recolored, one burst and a pause, 32x32 on the tile.
for id, name in pairs({
    [971] = 'rare', [972] = 'epic', [973] = 'legendary',
    [974] = 'very_rare', [975] = 'material', [976] = 'value_green', [977] = 'value_yellow',
}) do
    AttachedEffectManager.register(id, 'Loot sparkle ' .. name, '/images/game/effects/loot_sparkle/' .. name, ThingExternalTexture, {
        offset = { 0, 0, true },
        drawOrder = 4
    })
end

-- 1300-1307: the border of a shrine eruption's area (OTSERV data/shrines/shrine_eruption.lua), held
-- on each border tile over opcode 73 while the eruption runs: a molten line on the tile's outer
-- side, N E S W and the four corners. Drawn under creatures, like the tether beam.
for offset, side in ipairs({ 'n', 'e', 's', 'w', 'nw', 'ne', 'se', 'sw' }) do
    AttachedEffectManager.register(1299 + offset, 'Shrine outline ' .. side,
        '/images/game/effects/shrine_outline/' .. side, ThingExternalTexture, {
            offset = { 0, 0, false }
        })
end

-- The Ice Brute's fists (Kuro, 17 Dec 2026): the parts of
-- their sprites that move while they stand, split off their outfits (2172, 2173)
-- and worn as effects the server attaches by monster name (OTSERV
-- boss_skills/attached_effects.lua). 930-932 in Kuro's notes were taken by
-- Azerus' teleport, so these are 963-965.
-- The Elder Mummy's sand (963) is gone since his new one-tile look (25 Dec 2026).
-- Ice Brute's fist glow: the same 32x32 pulse worn twice, one per fist.
-- Replaces the old "Ice Brute fist" registrations in
-- modules/game_attachedeffects/effects.lua (client only, no exe rebuild).
--
-- Why the glow slid off his hands (seen in the in-game GIF of Dec 20): the
-- client only turns attached effects that are creature or missile sprites
-- (Thing::setAttachedEffectDirection). An image effect like this glow never
-- changes direction, so it kept the north-facing fist spots whichever way
-- he faced. And a fixed offset cannot follow his fists, which move 2-5 px on
-- each walk frame.
--
-- Fix: while the glow is on a brute, a small timer reads his facing and walk
-- frame and moves each glow onto that frame's fist. Only setDirOffset is
-- used, which every client build of this module already has.

local ICE_BRUTE_FIST_IDS = { 964, 965 } -- the ids the server sends for "Ice Brute"
local TICK_MS = 25

-- Centre of each fist in the 64x64 body sprite: FISTS[dir][frame + 1] = { fist 1, fist 2 }.
-- Frame 0 is standing, 1 and 2 are the two walk frames.
-- Facing west only one fist shows; glow 2 sits under the body there so the
-- visible fist is not lit twice.
local FISTS = {
    [North] = { { { 55, 40 }, { 17, 37 } }, { { 53, 42 }, { 17, 37 } }, { { 57, 36 }, { 18, 38 } } },
    [East]  = { { { 41, 24 }, { 42, 49 } }, { { 43, 24 }, { 40, 52 } }, { { 40, 23 }, { 44, 47 } } },
    [South] = { { { 24, 41 }, { 49, 42 } }, { { 24, 43 }, { 52, 40 } }, { { 23, 40 }, { 47, 44 } } },
    [West]  = { { { 40, 55 }, { 40, 55 } }, { { 42, 53 }, { 42, 53 } }, { { 36, 57 }, { 36, 57 } } },
}
local ALL_DIRS = { North, East, South, West, NorthEast, SouthEast, SouthWest, NorthWest }

-- The sprite column he is drawn with: diagonals use east/west (Creature::setDirection).
local function facing(dir)
    if dir == NorthEast or dir == SouthEast then return East end
    if dir == NorthWest or dir == SouthWest then return West end
    if dir == North or dir == East or dir == South or dir == West then return dir end
    return South
end

-- The walk frame the client is drawing. An 8.60 outfit with 3 frames walks
-- on 2 of them, each held for half a step: frame 1 for the first half of a
-- step, frame 2 for the second, back to standing between steps
-- (Creature::updateWalkAnimation).
local function walkFrame(owner)
    if not owner:isWalking() then return 0 end
    local progress = owner:getStepProgress()
    if progress >= 1 then return 0 end
    return progress < 0.5 and 1 or 2
end

-- The body is drawn shifted up-left by its outfit's displacement; the glow
-- is not, so it gets the same shift. 0,0 for the current import.
local function displacement(owner)
    local outfit = owner:getOutfit()
    local thing = outfit and g_things.getThingType(outfit.type, ThingCategoryCreature)
    if not thing then return 0, 0 end
    return thing:getDisplacementX(), thing:getDisplacementY()
end

local function place(effect, hand, dir, frame, dx, dy)
    local fist = FISTS[dir][frame + 1][hand]
    -- a 32x32 image at  dest - offset  has its centre on the fist when
    -- offset = 48 - fist + displacement
    local x, y = 48 - fist[1] + dx, 48 - fist[2] + dy
    local onTop = not (dir == West and hand == 2)
    for _, d in ipairs(ALL_DIRS) do
        effect:setDirOffset(d, x, y, onTop)
    end
end

local followers = {}

local function stopFollowing(effect)
    local event = followers[effect]
    if event then
        removeEvent(event)
        followers[effect] = nil
    end
end

local function startFollowing(effect, owner, hand)
    stopFollowing(effect)
    local dx, dy = displacement(owner)
    local id = effect:getId()
    local lastKey
    local function update()
        if owner:isRemoved() then
            -- Out of sight: take it off, so the server's next repeat puts it on
            -- again with a new timer. Left on, it would stay frozen on one spot.
            stopFollowing(effect)
            owner:detachEffectById(id)
            return
        end
        if not owner:getAttachedEffectById(id) then
            stopFollowing(effect)
            return
        end
        local dir, frame = facing(owner:getDirection()), walkFrame(owner)
        local key = dir * 4 + frame
        if key ~= lastKey then
            lastKey = key
            place(effect, hand, dir, frame, dx, dy)
        end
    end
    update()
    followers[effect] = cycleEvent(update, TICK_MS)
end

for hand = 1, 2 do
    AttachedEffectManager.register(ICE_BRUTE_FIST_IDS[hand], 'Ice Brute fist ' .. hand,
        '/images/game/effects/ice_brute_glow', ThingExternalTexture, {
            offset = { 0, 0, true },
            followOwner = true,
            onAttach = function(effect, owner)
                startFollowing(effect, owner, hand)
            end,
            onDetach = function(effect, oldOwner)
                stopFollowing(effect)
            end
        })
end

-- Sanguine Reaper: breathes while he stands, plays his normal walk while he moves.
--
-- An 8.60 outfit has one standing frame, so the breathing is a second outfit
-- (12 frames, Animate Always) worn as an attached effect that hides his body:
--   966  what the server attaches by monster name. It draws nothing, it only
--        watches whether he walks.
--   967  the breathing. 966 puts it on when he stops and takes it off when he walks.

local BODY_LOOKTYPE = 2217 -- looktype of "BLOOD REAPER BOSS.obd" (ID_A)
local IDLE_LOOKTYPE = 2218 -- looktype of "BLOOD REAPER BOSS breathing idle.obd" (ID_B)

local WATCH_ID, IDLE_ID = 966, 967
local BREATH_MS = 3000    -- one full breath
local IDLE_AFTER_MS = 300 -- stands this long before breathing, so it doesn't flicker between steps
local TICK_MS = 50

-- Diagonals use the east/west sprite.
local function facing(dir)
    if dir == NorthEast or dir == SouthEast then return East end
    if dir == NorthWest or dir == SouthWest then return West end
    return dir
end

local watchers = {} -- creature id -> cycleEvent

local function setBreathing(owner, on)
    local worn = owner:getAttachedEffectById(IDLE_ID)
    if on and not worn then
        local effect = g_attachedEffects.getById(IDLE_ID)
        if effect then
            owner:attachEffect(effect)
            effect:setDirection(facing(owner:getDirection()))
        end
    elseif not on and worn then
        owner:detachEffectById(IDLE_ID)
    end
end

local function stopWatching(id)
    if watchers[id] then
        removeEvent(watchers[id])
        watchers[id] = nil
    end
end

local function startWatching(owner)
    local id = owner:getId()
    stopWatching(id)
    local stoodMs = 0
    watchers[id] = cycleEvent(function()
        if owner:isRemoved() or not owner:getAttachedEffectById(WATCH_ID) then
            -- Gone from the screen: take both off, the server's next repeat starts it again.
            stopWatching(id)
            setBreathing(owner, false)
            owner:detachEffectById(WATCH_ID)
            return
        end
        stoodMs = owner:isWalking() and 0 or stoodMs + TICK_MS
        -- The looktype check keeps it off him while he is invisible or transformed.
        setBreathing(owner, stoodMs >= IDLE_AFTER_MS and owner:getOutfit().type == BODY_LOOKTYPE)
    end, TICK_MS)
end

if BODY_LOOKTYPE > 0 and IDLE_LOOKTYPE > 0 then
    AttachedEffectManager.register(IDLE_ID, 'Sanguine Reaper breathing', IDLE_LOOKTYPE, ThingCategoryCreature, {
        speed = 1000 / BREATH_MS, -- an Animate Always outfit loops once a second at speed 1
        hideOwner = true,
        followOwner = true
    })
    AttachedEffectManager.register(WATCH_ID, 'Sanguine Reaper idle watcher', 0, 0, {
        onAttach = function(effect, owner) startWatching(owner) end,
        onDetach = function(effect, oldOwner)
            stopWatching(oldOwner:getId())
            setBreathing(oldOwner, false)
        end
    })
end
