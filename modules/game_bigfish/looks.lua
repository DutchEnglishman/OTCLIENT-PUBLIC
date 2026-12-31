-- What each big fish looks like, per client item id (the server's lookItem in bigfish_config.lua).
-- path = our own sheets, <path>_0.png .. <path>_7.png: 48 headings across, 10 tail beats down, one
-- sheet per bend of the body (0-4 calm swim from left to right, 5-7 the fight). Made 29 Dec 2026.
-- cell = size of one picture, length = the fish from mouth to tail, in pixels.
-- depth = how well you see it while it roams, in percent: low = deep and faint. It comes up for the
-- bait and fights just under the surface by itself.
BigFishLooks = {
  [30238] = {path = '/modules/game_bigfish/images/koi', cell = 42, length = 29, depth = 85},
  [30250] = {path = '/modules/game_bigfish/images/pike', cell = 64, length = 50, depth = 42},
}
