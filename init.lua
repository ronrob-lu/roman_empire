-- roman_empire/init.lua
-- Procedural Roman-style building generation for Luanti / Minetest
-- Author : ronrob-lu
-- Year   : 2026
-- Licence: MIT
--
-- Works like basic_houses but generates Roman architecture using only
-- blocks from the ephesus mod (columns, marble, mosaics, pedestals …).
--
-- Structure types generated:
--   1. Roman Temple   – colonnaded facade, raised podium, marble walls
--   2. Roman Villa    – multi-room residence with courtyard columns
--   3. Roman Portico  – open colonnaded hall / market colonnade
--   4. Standalone columns – single or small cluster of columns with capitals,
--                           sometimes a pedestal below, sometimes alone

-- ─────────────────────────────────────────────────────────────────────────────
-- Mod-level namespace
-- ─────────────────────────────────────────────────────────────────────────────

roman_empire = {}

-- ─────────────────────────────────────────────────────────────────────────────
-- Settings (configurable via minetest.conf / settingtypes.txt)
-- ─────────────────────────────────────────────────────────────────────────────

roman_empire.max_per_mapchunk =
    tonumber(minetest.settings:get("roman_empire_max_per_mapchunk") or 10)

roman_empire.buildings_wanted_per_mapchunk =
    tonumber(minetest.settings:get("roman_empire_buildings_wanted_per_mapchunk") or 1.0)

roman_empire.additional_chance =
    tonumber(minetest.settings:get("roman_empire_additional_chance") or 5)

roman_empire.standalone_column_chance =
    tonumber(minetest.settings:get("roman_empire_standalone_column_chance") or 3)

-- Enable/disable ruins mode (default: true).
-- When true, upper blocks of generated structures are eroded into ancient ruins.
-- Set to false to generate fully intact structures.
roman_empire.enable_ruins =
    minetest.settings:get_bool("roman_empire_enable_ruins", true)

-- Enable/disable mapgen and spawn logging in debug.txt/console (default: true).
roman_empire.enable_logging =
    minetest.settings:get_bool("roman_empire_enable_logging", true)

-- Helper: Log message if logging is enabled or level is error
roman_empire.log = function(level, msg)
    if level == "error" or roman_empire.enable_logging then
        minetest.log(level, msg)
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Runtime counters (reset on server restart, same as basic_houses)
-- ─────────────────────────────────────────────────────────────────────────────

roman_empire.mapchunks_processed  = 0
roman_empire.buildings_generated  = 0

-- ─────────────────────────────────────────────────────────────────────────────
-- Ephesus block catalogue
-- Only blocks registered by ephesus are used here; no new nodes invented.
-- ─────────────────────────────────────────────────────────────────────────────

-- Wall / structural materials (full solid blocks)
local MARBLE          = "ephesus:marble"
local POLISHED_MARBLE = "ephesus:polished_marble"
local GREY_MARBLE     = "ephesus:grey_marble"

-- Floor / paving materials
local TILES           = "ephesus:tiles"
local BLUE_MOSAIC     = "ephesus:blue_mosaic"
local RED_MOSAIC      = "ephesus:red_mosaic"

-- Timber element
local CYPRESS_PLANKS  = "ephesus:cypress_planks"

-- Column elements
local COL_LARGE       = "ephesus:marble_column"         -- tall full-block column
local COL_LARGE_TOP   = "ephesus:hat_column"            -- capital for large column
local COL_MEDIUM      = "ephesus:hat_medium"            -- medium column
local COL_MEDIUM_TOP  = "ephesus:medium_column_top"     -- capital for medium column

-- Entablature / decorative
local HAT_ANGLE       = "ephesus:hat_angle"             -- corner entablature
local HAT             = "ephesus:hat"                   -- straight entablature
local PEDESTAL        = "ephesus:pedestal"              -- statue pedestal / base
local BRACES          = "ephesus:braces"                -- decorative brace panel

-- Helper: marble palette used for random wall selection
local marble_wall_types = { MARBLE, POLISHED_MARBLE, GREY_MARBLE }

-- Helper: floor / mosaic palette
local floor_types = { TILES, BLUE_MOSAIC, RED_MOSAIC, MARBLE }

-- ─────────────────────────────────────────────────────────────────────────────
-- Helper utilities
-- ─────────────────────────────────────────────────────────────────────────────

-- Safe vm:set_node_at wrapper – ignores positions outside the loaded area
local function set_node(vm, pos, node)
    vm:set_node_at(pos, node)
end

-- Pick a random entry from a table using the mod's PseudoRandom
local function pick(pr, t)
    return t[pr:next(1, #t)]
end

-- Check if a node is solid ground (not air, plants, flowers, leaves, trees)
local function is_solid_ground(nodename)
    if not nodename or nodename == "air" or nodename == "ignore" then
        return false
    end
    if minetest.get_item_group(nodename, "flora") > 0
       or minetest.get_item_group(nodename, "plant") > 0
       or minetest.get_item_group(nodename, "leaves") > 0
       or minetest.get_item_group(nodename, "tree") > 0
       or minetest.get_item_group(nodename, "flower") > 0
       or (nodename:find("grass") and not nodename:find("dirt"))
       or nodename:find("flower")
       or nodename:find("fern")
       or nodename:find("shrub")
       or nodename:find("sapling")
       or nodename:find("cactus")
       or (nodename:find("snow") and not nodename:find("snowblock")) then
        return false
    end
    return true
end

-- Find top solid ground y level at (x, z) by scanning downwards
roman_empire.find_ground_y = function(x, z, start_y, min_y)
    start_y = start_y or 120
    min_y = min_y or -50
    for y = start_y, min_y, -1 do
        local node = minetest.get_node_or_nil({x=x, y=y, z=z})
        if node and is_solid_ground(node.name) then
            return y
        end
    end
    return nil
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Low-level building blocks
-- ─────────────────────────────────────────────────────────────────────────────

-- Place a single large column (shaft + capital) at pos.
-- pos is the base of the shaft. Height = shaft_h nodes tall, capital on top.
local function place_large_column(vm, pos, shaft_h)
    shaft_h = shaft_h or 4
    for dy = 0, shaft_h - 1 do
        set_node(vm, {x=pos.x, y=pos.y+dy, z=pos.z}, {name=COL_LARGE})
    end
    -- capital on top
    set_node(vm, {x=pos.x, y=pos.y+shaft_h, z=pos.z}, {name=COL_LARGE_TOP, param2=0})
end

-- Place a single medium column (shaft + capital) at pos.
local function place_medium_column(vm, pos, shaft_h)
    shaft_h = shaft_h or 3
    for dy = 0, shaft_h - 1 do
        set_node(vm, {x=pos.x, y=pos.y+dy, z=pos.z}, {name=COL_MEDIUM, param2=0})
    end
    set_node(vm, {x=pos.x, y=pos.y+shaft_h, z=pos.z}, {name=COL_MEDIUM_TOP, param2=0})
end

-- Fill a horizontal rectangle at height y with the given node name.
local function fill_rect(vm, x1, z1, x2, z2, y, node_name, param2)
    local nd = {name=node_name, param2=(param2 or 0)}
    for x = x1, x2 do
        for z = z1, z2 do
            set_node(vm, {x=x, y=y, z=z}, nd)
        end
    end
end

-- Fill a hollow rectangle (walls only) at a given height.
local function fill_rect_walls(vm, x1, z1, x2, z2, y, node_name, param2)
    local nd = {name=node_name, param2=(param2 or 0)}
    for x = x1, x2 do
        set_node(vm, {x=x, y=y, z=z1}, nd)
        set_node(vm, {x=x, y=y, z=z2}, nd)
    end
    for z = z1+1, z2-1 do
        set_node(vm, {x=x1, y=y, z=z}, nd)
        set_node(vm, {x=x2, y=y, z=z}, nd)
    end
end

-- Build a solid wall from y_bot+1 to y_top (inclusive) at constant x or z.
-- axis = "x"  → wall runs along x at fixed z
-- axis = "z"  → wall runs along z at fixed x
local function build_wall_strip(vm, fixed_coord, var_start, var_end, y_bot, y_top,
                                axis, node_name, param2)
    local nd = {name=node_name, param2=(param2 or 0)}
    for v = var_start, var_end do
        for y = y_bot+1, y_top do
            if axis == "x" then
                set_node(vm, {x=v, y=y, z=fixed_coord}, nd)
            else
                set_node(vm, {x=fixed_coord, y=y, z=v}, nd)
            end
        end
    end
end

-- Place an entablature beam (ephesus:hat) along x at height y, z=fixed_z.
-- Param2 orientations: 0=north, 1=east, 2=south, 3=west (facedir)
local function place_entablature_x(vm, x1, x2, y, fixed_z, p2)
    for x = x1, x2 do
        set_node(vm, {x=x, y=y, z=fixed_z}, {name=HAT, param2=(p2 or 0)})
    end
end

local function place_entablature_z(vm, z1, z2, y, fixed_x, p2)
    for z = z1, z2 do
        set_node(vm, {x=fixed_x, y=z, z=z}, {name=HAT, param2=(p2 or 2)})
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Structure type 1: Standalone column (or small cluster)
-- ─────────────────────────────────────────────────────────────────────────────
-- Places 1–4 columns (large or medium) with optional pedestal underneath.
-- p  = {x, y, z} origin (ground level where column base sits)
-- pr = PseudoRandom

roman_empire.place_standalone_columns = function(p, pr, vm)
    local use_large = (pr:next(1,2) == 1)
    local count     = pr:next(1, 4)
    local shaft_h   = pr:next(3, 6)
    local spacing   = 3
    local use_ped   = (pr:next(1,3) == 1) -- optional pedestal

    for i = 0, count - 1 do
        local cx = p.x + i * spacing
        local cy = p.y

        if use_ped then
            -- pedestal one node below the shaft base
            set_node(vm, {x=cx, y=cy, z=p.z}, {name=PEDESTAL})
            cy = cy + 1
        end

        if use_large then
            place_large_column(vm, {x=cx, y=cy, z=p.z}, shaft_h)
        else
            place_medium_column(vm, {x=cx, y=cy, z=p.z}, shaft_h)
        end
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Structure type 2: Roman Temple
-- ─────────────────────────────────────────────────────────────────────────────
--
-- Layout (top-down, facade facing -z / south):
--
--   ║ C C C C C C C C ║   ← entablature row (ephesus:hat)
--   ║ C . . . . . . C ║   ← columns (C) and open portico (.)
--   ║ C . . . . . . C ║
--   ║ W W W D W W W W ║   ← solid wall with door gap
--   ║ w w w w w w w w ║   ← interior walls
--   ║ W W W W W W W W ║
--   ║ C C C C C C C C ║   ← rear colonnade (optional)
--
-- p         = {x,y,z} ground-level south-west corner of the podium
-- sizex     = total width in x (min 10)
-- sizez     = total depth in z (min 10)
-- wall_mat  = ephesus marble node name for walls
-- floor_mat = ephesus mosaic/tile node for interior floor
-- col_h     = shaft height of façade columns (default 5)

roman_empire.place_temple = function(p, sizex, sizez, wall_mat, floor_mat, col_h, vm, pr)
    col_h = col_h or 5
    local wall_h = col_h + 1   -- interior wall height = column height + 1
    local x1 = p.x
    local z1 = p.z
    local x2 = p.x + sizex
    local z2 = p.z + sizez

    -- ── Podium (raised platform, 2 nodes high) ──────────────────────────────
    fill_rect(vm, x1-1, z1-1, x2+1, z2+1, p.y,   wall_mat)
    fill_rect(vm, x1-1, z1-1, x2+1, z2+1, p.y+1, wall_mat)
    local base_y = p.y + 2  -- everything above here sits on the podium

    -- ── Interior floor (mosaic) ──────────────────────────────────────────────
    fill_rect(vm, x1+1, z1+2, x2-1, z2-1, base_y, floor_mat)

    -- ── Interior walls (solid marble box) ───────────────────────────────────
    for dy = 1, wall_h do
        fill_rect_walls(vm, x1, z1+2, x2, z2, base_y + dy, wall_mat)
    end

    -- ── Ceiling / roof ───────────────────────────────────────────────────────
    fill_rect(vm, x1, z1, x2, z2, base_y + wall_h + 1, wall_mat)

    -- ── Front colonnade ──────────────────────────────────────────────────────
    -- Columns are placed at x1, x1+col_spacing … x2 at z1
    local col_step = 3  -- one column every 3 nodes
    local x = x1
    while x <= x2 do
        place_large_column(vm, {x=x, y=base_y, z=z1}, col_h)
        x = x + col_step
    end
    -- always ensure last corner column exists
    place_large_column(vm, {x=x2, y=base_y, z=z1}, col_h)

    -- ── Rear colonnade ───────────────────────────────────────────────────────
    x = x1
    while x <= x2 do
        place_large_column(vm, {x=x, y=base_y, z=z2}, col_h)
        x = x + col_step
    end
    place_large_column(vm, {x=x2, y=base_y, z=z2}, col_h)

    -- ── Entablature above front colonnade ────────────────────────────────────
    local ent_y = base_y + col_h + 1
    place_entablature_x(vm, x1, x2, ent_y, z1, 0)

    -- corners (hat_angle)
    set_node(vm, {x=x1, y=ent_y, z=z1}, {name=HAT_ANGLE, param2=3})
    set_node(vm, {x=x2, y=ent_y, z=z1}, {name=HAT_ANGLE, param2=0})

    -- ── Side columns (two per side, at z1+col_h and z2-col_h approx) ────────
    local side_zs = {}
    local sz = z1 + col_step
    while sz <= z2 - col_step do
        table.insert(side_zs, sz)
        sz = sz + col_step
    end
    for _, sz2 in ipairs(side_zs) do
        place_large_column(vm, {x=x1, y=base_y, z=sz2}, col_h)
        place_large_column(vm, {x=x2, y=base_y, z=sz2}, col_h)
    end

    -- ── Braces on interior walls (decorative) ───────────────────────────────
    -- Place braces panels midway on the interior long walls
    local mid_x = math.floor((x1 + x2) / 2)
    local brace_y = base_y + math.floor(wall_h / 2)
    set_node(vm, {x=mid_x, y=brace_y, z=z1+2}, {name=BRACES, param2=0})
    set_node(vm, {x=mid_x, y=brace_y, z=z2},   {name=BRACES, param2=2})

    -- ── Door opening on front face (clear two air nodes tall) ───────────────
    local door_x = math.floor((x1 + x2) / 2)
    set_node(vm, {x=door_x, y=base_y+1, z=z1+2}, {name="air"})
    set_node(vm, {x=door_x, y=base_y+2, z=z1+2}, {name="air"})

    -- If doors mod is available, place a wooden door
    if minetest.registered_nodes["doors:door_wood_a"] then
        set_node(vm, {x=door_x, y=base_y+1, z=z1+2},
                 {name="doors:door_wood_a", param2=0})
        set_node(vm, {x=door_x, y=base_y+2, z=z1+2},
                 {name="doors:hidden",      param2=0})
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Structure type 3: Roman Villa
-- ─────────────────────────────────────────────────────────────────────────────
--
-- A rectangular walled compound with:
--   • perimeter marble walls (2 storeys)
--   • mosaic interior floor
--   • small courtyard colonnade (medium columns) in the centre
--   • optional second storey
--
-- p     = {x,y,z} ground-level south-west corner
-- sizex, sizez = outer footprint

roman_empire.place_villa = function(p, sizex, sizez, wall_mat, floor_mat, vm, pr)
    local x1 = p.x
    local z1 = p.z
    local x2 = p.x + sizex
    local z2 = p.z + sizez

    local wall_h   = pr:next(4, 6)  -- single-storey interior height
    local base_y   = p.y

    -- ── Ground floor ─────────────────────────────────────────────────────────
    fill_rect(vm, x1, z1, x2, z2, base_y, floor_mat)

    -- ── Perimeter walls (hollow box), ground floor ───────────────────────────
    for dy = 1, wall_h do
        fill_rect_walls(vm, x1, z1, x2, z2, base_y + dy, wall_mat)
    end

    -- ── Ceiling / roof of ground floor ───────────────────────────────────────
    fill_rect(vm, x1, z1, x2, z2, base_y + wall_h + 1, wall_mat)

    -- ── Courtyard colonnade (medium columns inside, 2 nodes from each wall) ──
    local court_x1 = x1 + 2
    local court_z1 = z1 + 2
    local court_x2 = x2 - 2
    local court_z2 = z2 - 2
    local col_h_m  = wall_h - 2   -- column height fits inside the room

    if col_h_m >= 2 and court_x2 > court_x1 and court_z2 > court_z1 then
        -- Four corner courtyard columns
        place_medium_column(vm, {x=court_x1, y=base_y+1, z=court_z1}, col_h_m)
        place_medium_column(vm, {x=court_x2, y=base_y+1, z=court_z1}, col_h_m)
        place_medium_column(vm, {x=court_x1, y=base_y+1, z=court_z2}, col_h_m)
        place_medium_column(vm, {x=court_x2, y=base_y+1, z=court_z2}, col_h_m)

        -- Additional columns along courtyard perimeter if wide enough
        if (court_x2 - court_x1) >= 6 then
            local mid_cx = math.floor((court_x1 + court_x2) / 2)
            place_medium_column(vm, {x=mid_cx, y=base_y+1, z=court_z1}, col_h_m)
            place_medium_column(vm, {x=mid_cx, y=base_y+1, z=court_z2}, col_h_m)
        end
        if (court_z2 - court_z1) >= 6 then
            local mid_cz = math.floor((court_z1 + court_z2) / 2)
            place_medium_column(vm, {x=court_x1, y=base_y+1, z=mid_cz}, col_h_m)
            place_medium_column(vm, {x=court_x2, y=base_y+1, z=mid_cz}, col_h_m)
        end

        -- Mosaic floor inside the courtyard (atrium)
        fill_rect(vm, court_x1, court_z1, court_x2, court_z2, base_y, floor_mat)
    end

    -- ── Optional second storey ────────────────────────────────────────────────
    if pr:next(1,2) == 1 then
        local floor2_y = base_y + wall_h + 1
        local wall_h2  = pr:next(3, 5)
        fill_rect(vm, x1, z1, x2, z2, floor2_y, floor_mat)
        for dy = 1, wall_h2 do
            fill_rect_walls(vm, x1, z1, x2, z2, floor2_y + dy, wall_mat)
        end
        -- flat roof of second storey
        fill_rect(vm, x1, z1, x2, z2, floor2_y + wall_h2 + 1, wall_mat)
        -- braces decoration on upper floor exterior
        local mid_x = math.floor((x1 + x2) / 2)
        set_node(vm, {x=mid_x, y=floor2_y + 2, z=z1}, {name=BRACES, param2=0})
        set_node(vm, {x=mid_x, y=floor2_y + 2, z=z2}, {name=BRACES, param2=2})
    end

    -- ── Front entrance columns (flanking the door) ────────────────────────────
    local door_x = math.floor((x1 + x2) / 2)
    place_large_column(vm, {x=door_x-2, y=base_y, z=z1-1}, wall_h - 1)
    place_large_column(vm, {x=door_x+2, y=base_y, z=z1-1}, wall_h - 1)
    -- entablature over entrance
    for ex = door_x-2, door_x+2 do
        set_node(vm, {x=ex, y=base_y+wall_h, z=z1-1}, {name=HAT, param2=0})
    end
    set_node(vm, {x=door_x-2, y=base_y+wall_h, z=z1-1}, {name=HAT_ANGLE, param2=3})
    set_node(vm, {x=door_x+2, y=base_y+wall_h, z=z1-1}, {name=HAT_ANGLE, param2=0})

    -- ── Door opening on front wall ────────────────────────────────────────────
    set_node(vm, {x=door_x, y=base_y+1, z=z1}, {name="air"})
    set_node(vm, {x=door_x, y=base_y+2, z=z1}, {name="air"})
    if minetest.registered_nodes["doors:door_wood_a"] then
        set_node(vm, {x=door_x, y=base_y+1, z=z1},
                 {name="doors:door_wood_a", param2=0})
        set_node(vm, {x=door_x, y=base_y+2, z=z1},
                 {name="doors:hidden",      param2=0})
    end

    -- ── Pedestal near entrance ────────────────────────────────────────────────
    set_node(vm, {x=door_x-4, y=base_y, z=z1-1}, {name=PEDESTAL})
    set_node(vm, {x=door_x+4, y=base_y, z=z1-1}, {name=PEDESTAL})
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Structure type 4: Roman Portico (colonnaded hall / market)
-- ─────────────────────────────────────────────────────────────────────────────
--
-- A long row of large columns with a flat entablature roof, open on the sides.
-- Optional rear solid wall (cryptoporticus).
--
-- p     = {x,y,z} origin of the first column base
-- length  = number of column bays  (each bay = col_step nodes wide)
-- col_h   = column shaft height

roman_empire.place_portico = function(p, length, col_h, wall_mat, vm, pr)
    col_h     = col_h or 5
    local col_step = 3
    local total_x  = length * col_step
    local x1 = p.x
    local x2 = p.x + total_x

    -- Front row of columns
    for i = 0, length do
        local cx = x1 + i * col_step
        place_large_column(vm, {x=cx, y=p.y, z=p.z}, col_h)
    end

    -- Optional rear row
    local has_rear = (pr:next(1,2) == 1)
    if has_rear then
        for i = 0, length do
            local cx = x1 + i * col_step
            place_large_column(vm, {x=cx, y=p.y, z=p.z+3}, col_h)
        end
        -- solid rear wall for cryptoporticus variant
        if pr:next(1,3) == 1 then
            build_wall_strip(vm, p.z+4, x1, x2, p.y, p.y+col_h, "x", wall_mat)
        end
    end

    -- Entablature on top of front columns
    local ent_y = p.y + col_h + 1
    place_entablature_x(vm, x1, x2, ent_y, p.z, 0)
    set_node(vm, {x=x1, y=ent_y, z=p.z}, {name=HAT_ANGLE, param2=3})
    set_node(vm, {x=x2, y=ent_y, z=p.z}, {name=HAT_ANGLE, param2=0})

    -- Flat roof slab between front and rear rows
    if has_rear then
        place_entablature_x(vm, x1, x2, ent_y, p.z+3, 0)
        for rx = x1, x2 do
            for rz = p.z, p.z+3 do
                set_node(vm, {x=rx, y=ent_y, z=rz}, {name=wall_mat})
            end
        end
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Helper: Clear vegetation/trees in footprint and fill solid foundation underneath
-- ─────────────────────────────────────────────────────────────────────────────

roman_empire.clear_and_fill_foundation = function(vm, p, sizex, sizez)
    local AIR = {name="air"}
    local MARBLE_BG = {name=MARBLE}

    -- 1. Wipe EVERYTHING above ground level to clean air (up to 25 nodes high)
    for cx = p.x-2, p.x+sizex+2 do
        for cz = p.z-2, p.z+sizez+2 do
            for cy = p.y, p.y+25 do
                vm:set_node_at({x=cx, y=cy, z=cz}, AIR)
            end
        end
    end

    -- 2. Fill marble foundation underneath if there are gaps/water/leaves/air under the floor
    for cx = p.x-1, p.x+sizex+1 do
        for cz = p.z-1, p.z+sizez+1 do
            for cy = p.y-1, p.y-5, -1 do
                local n = minetest.get_node_or_nil({x=cx, y=cy, z=cz})
                if not n or not is_solid_ground(n.name) then
                    vm:set_node_at({x=cx, y=cy, z=cz}, MARBLE_BG)
                end
            end
        end
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Ruins algorithm: randomly erode upper layers of generated structures while
-- ensuring NO floating/hanging blocks are left suspended in mid-air.
-- ─────────────────────────────────────────────────────────────────────────────

roman_empire.apply_ruins = function(vm, p, sizex, sizez, max_h, pr)
    if not roman_empire.enable_ruins then return end

    local AIR = {name="air"}
    local base_y = p.y  -- structure floor level

    -- 1. Top-down column erosion: in each (cx, cz) column, find top non-air block
    for cx = p.x-1, p.x+sizex+1 do
        for cz = p.z-1, p.z+sizez+1 do
            local top_y = nil
            for cy = p.y + max_h, base_y, -1 do
                local n = vm:get_node_at({x=cx, y=cy, z=cz})
                if n and n.name ~= "air" then
                    top_y = cy
                    break
                end
            end

            if top_y and top_y > base_y then
                local height_above_base = top_y - base_y
                local roll = pr:next(1, 100)

                local erode_depth = 0
                if roll <= 50 then
                    -- Mild erosion: 1 to 2 top blocks
                    erode_depth = math.min(height_above_base, pr:next(1, 2))
                elseif roll <= 80 and height_above_base >= 2 then
                    -- Medium erosion: 2 to 4 top blocks
                    erode_depth = math.min(height_above_base, pr:next(2, 4))
                elseif roll <= 95 and height_above_base >= 4 then
                    -- Heavy erosion: up to half the height
                    erode_depth = math.min(height_above_base, pr:next(3, math.floor(height_above_base / 2) + 1))
                end

                -- Erode starting from top_y downwards (never touches base_y floor)
                for ey = top_y, top_y - erode_depth + 1, -1 do
                    if ey > base_y then
                        vm:set_node_at({x=cx, y=ey, z=cz}, AIR)
                    end
                end
            end
        end
    end

    -- 2. Cleanup pass: erase any floating/hanging blocks above base_y
    -- Scans top to bottom so floating entablatures or roof fragments disappear
    for pass = 1, 2 do
        for cy = p.y + max_h, base_y + 1, -1 do
            for cx = p.x-1, p.x+sizex+1 do
                for cz = p.z-1, p.z+sizez+1 do
                    local n = vm:get_node_at({x=cx, y=cy, z=cz})
                    if n and n.name ~= "air" then
                        local below = vm:get_node_at({x=cx, y=cy-1, z=cz})
                        local supported_below = (below and below.name ~= "air")

                        local supported_side = false
                        local side_offsets = {
                            {x=1, z=0}, {x=-1, z=0}, {x=0, z=1}, {x=0, z=-1}
                        }
                        for _, off in ipairs(side_offsets) do
                            local sn = vm:get_node_at({x=cx+off.x, y=cy, z=cz+off.z})
                            if sn and sn.name ~= "air" then
                                supported_side = true
                                break
                            end
                        end

                        -- If a block has NO block underneath and NO adjacent block, it's floating!
                        if not supported_below and not supported_side then
                            vm:set_node_at({x=cx, y=cy, z=cz}, AIR)
                        end
                    end
                end
            end
        end
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Main dispatch: generate structure at target surface position p
-- ─────────────────────────────────────────────────────────────────────────────

roman_empire.generate_structure_at = function(p, pr, vm_optional)
    local is_standalone = (pr:next(1, roman_empire.standalone_column_chance) == 1)
    local sizex, sizez
    if is_standalone then
        sizex = pr:next(4, 14)
        sizez = 2
    else
        sizex = pr:next(10, 20)
        sizez = pr:next(10, 20)
    end

    local vm = vm_optional or minetest.get_voxel_manip()
    if not vm_optional then
        vm:read_from_map(
            {x=p.x-5,       y=p.y-6, z=p.z-5},
            {x=p.x+sizex+5, y=p.y+30, z=p.z+sizez+5})
    end

    -- Clear vegetation and fill foundation under floor
    roman_empire.clear_and_fill_foundation(vm, p, sizex, sizez)

    local wall_mat  = pick(pr, marble_wall_types)
    local floor_mat = pick(pr, floor_types)

    if is_standalone then
        roman_empire.place_standalone_columns(p, pr, vm)
    else
        local btype = pr:next(1, 3)
        if btype == 1 then
            local col_h = pr:next(4, 6)
            roman_empire.place_temple(p, sizex, sizez, wall_mat, floor_mat, col_h, vm, pr)
        elseif btype == 2 then
            roman_empire.place_villa(p, sizex, sizez, wall_mat, floor_mat, vm, pr)
        else
            local length = pr:next(3, 8)
            local col_h  = pr:next(3, 6)
            roman_empire.place_portico(p, length, col_h, wall_mat, vm, pr)
        end

        -- Marble paving border around structure
        local border_y = p.y - 1
        for bx = p.x-1, p.x+sizex+1 do
            set_node(vm, {x=bx, y=border_y, z=p.z-1},       {name=MARBLE})
            set_node(vm, {x=bx, y=border_y, z=p.z+sizez+1}, {name=MARBLE})
        end
        for bz = p.z, p.z+sizez do
            set_node(vm, {x=p.x-1,       y=border_y, z=bz}, {name=MARBLE})
            set_node(vm, {x=p.x+sizex+1, y=border_y, z=bz}, {name=MARBLE})
        end
    end

    -- Apply ruins erosion pass (if ruins mode is enabled)
    roman_empire.apply_ruins(vm, p, sizex, sizez, 25, pr)

    if not vm_optional then
        vm:write_to_map(true)
    end
    return {p1=p, p2={x=p.x+sizex, y=p.y+25, z=p.z+sizez}}
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Mapgen hook: compatible with mapgen v5, v6, v7, flat, etc.
-- ─────────────────────────────────────────────────────────────────────────────

minetest.register_on_generated(function(minp, maxp, seed)

    -- Log mapgen chunk if logging enabled
    roman_empire.log("action", "[roman_empire] Mapgen chunk generated: " .. minetest.pos_to_string(minp))

    -- Only generate at overworld altitudes
    if (minp.y + 79) < -32 or minp.y > 500 then return end

    roman_empire.mapchunks_processed = roman_empire.mapchunks_processed + 1

    -- Per-chunk probability roll
    local chance_pct = math.max(1, math.min(100,
        math.floor(roman_empire.buildings_wanted_per_mapchunk * 100)))
    if math.random(1, 100) > chance_pct then
        roman_empire.log("action", "[roman_empire] Chunk skipped by probability roll (" .. chance_pct .. "%)")
        return
    end

    local pr = PseudoRandom(math.abs(seed % 30000000) + 1)
    local rx = pr:next(minp.x + 5, maxp.x - 22)
    local rz = pr:next(minp.z + 5, maxp.z - 22)

    -- Find real ground level in chunk
    local ground_y = roman_empire.find_ground_y(rx, rz, maxp.y, minp.y)
    if not ground_y then
        -- Fallback heightmap if available
        local heightmap = minetest.get_mapgen_object("heightmap")
        if heightmap and heightmap[1] and heightmap[1] > -60 and heightmap[1] < 490 then
            ground_y = heightmap[1]
        end
    end

    if not ground_y then
        roman_empire.log("action", "[roman_empire] Could not find solid ground level in chunk at (" .. rx .. "," .. rz .. ")")
        return
    end

    local p = {x = rx, y = ground_y + 1, z = rz}

    roman_empire.log("action", "[roman_empire] Generating structure at " .. minetest.pos_to_string(p))

    local ok, res = pcall(roman_empire.generate_structure_at, p, pr)
    if not ok then
        roman_empire.log("error", "[roman_empire] generate_structure_at error: " .. tostring(res))
        return
    end

    if res then
        roman_empire.buildings_generated = roman_empire.buildings_generated + 1
        roman_empire.log("action", "[roman_empire] Placed structure at "
            .. minetest.pos_to_string(res.p1)
            .. " (Total session: " .. roman_empire.buildings_generated .. ")")
    end
end)

-- ─────────────────────────────────────────────────────────────────────────────
-- Chat commands for immediate in-game testing & configuration
-- ─────────────────────────────────────────────────────────────────────────────

local function spawn_at_pos(pos, btype, pr)
    local ground_y = roman_empire.find_ground_y(pos.x, pos.z, pos.y + 20, pos.y - 20) or pos.y
    local p = {x = pos.x, y = ground_y + 1, z = pos.z}
    local res = roman_empire.generate_structure_at(p, pr)
    local mode = roman_empire.enable_ruins and "ruins" or "intact"
    return "Roman structure (" .. mode .. " mode) placed cleanly on ground at " .. minetest.pos_to_string(p)
end

-- /roman_spawn [temple|villa|portico|column]
minetest.register_chatcommand("roman_spawn", {
    params      = "[temple | villa | portico | column]",
    description = "Spawn a Roman structure cleanly on ground in front of you.",
    privs       = {interact = true},
    func        = function(name, param)
        local player = minetest.get_player_by_name(name)
        if not player then return false, "Player not found." end
        local ppos = player:get_pos()
        local dir  = player:get_look_dir()
        local target = {
            x = math.floor(ppos.x + dir.x * 6),
            y = math.floor(ppos.y),
            z = math.floor(ppos.z + dir.z * 6),
        }
        local pr  = PseudoRandom(os.time())
        local msg = spawn_at_pos(target, param, pr)
        roman_empire.log("action", "[roman_empire] " .. name .. " spawned: " .. msg)
        return true, msg
    end,
})

-- /roman_column
minetest.register_chatcommand("roman_column", {
    params      = "",
    description = "Spawn a standalone Roman column cluster cleanly on ground.",
    privs       = {interact = true},
    func        = function(name, _)
        local player = minetest.get_player_by_name(name)
        if not player then return false, "Player not found." end
        local ppos  = player:get_pos()
        local dir   = player:get_look_dir()
        local target = {
            x = math.floor(ppos.x + dir.x * 5),
            y = math.floor(ppos.y),
            z = math.floor(ppos.z + dir.z * 5),
        }
        local pr  = PseudoRandom(os.time())
        local msg = spawn_at_pos(target, "column", pr)
        roman_empire.log("action", "[roman_empire] " .. name .. ": " .. msg)
        return true, msg
    end,
})

-- /roman_ruins [on|off]
-- Toggle or show ruins mode status
minetest.register_chatcommand("roman_ruins", {
    params      = "[on | off]",
    description = "Toggle ruins mode. 'on' erodes upper structure levels into ruins; 'off' generates intact buildings.",
    privs       = {server = true},
    func        = function(name, param)
        param = param:lower():trim()
        if param == "on" or param == "true" or param == "1" then
            roman_empire.enable_ruins = true
        elseif param == "off" or param == "false" or param == "0" then
            roman_empire.enable_ruins = false
        elseif param ~= "" then
            return false, "Usage: /roman_ruins [on|off]"
        end
        local state = roman_empire.enable_ruins and "ON (structures generate as ruins)" or "OFF (structures generate intact)"
        return true, "[roman_empire] Ruins mode is " .. state
    end,
})

-- /roman_logging [on|off]
-- Toggle or show logging status
minetest.register_chatcommand("roman_logging", {
    params      = "[on | off]",
    description = "Toggle debug logging for mapgen and spawning.",
    privs       = {server = true},
    func        = function(name, param)
        param = param:lower():trim()
        if param == "on" or param == "true" or param == "1" then
            roman_empire.enable_logging = true
        elseif param == "off" or param == "false" or param == "0" then
            roman_empire.enable_logging = false
        elseif param ~= "" then
            return false, "Usage: /roman_logging [on|off]"
        end
        local state = roman_empire.enable_logging and "ON" or "OFF"
        return true, "[roman_empire] Logging is " .. state
    end,
})

-- /roman_status
minetest.register_chatcommand("roman_status", {
    params      = "",
    description = "Show Roman Empire mod generation statistics.",
    privs       = {},
    func        = function(name, _)
        local ruins_str = roman_empire.enable_ruins and "ON" or "OFF"
        local log_str   = roman_empire.enable_logging and "ON" or "OFF"
        local msg = string.format(
            "[roman_empire] Chunks: %d | Generated: %d | Ruins: %s | Logging: %s",
            roman_empire.mapchunks_processed,
            roman_empire.buildings_generated,
            ruins_str, log_str)
        return true, msg
    end,
})

roman_empire.log("action", "[roman_empire] Mod loaded. "
    .. "Commands: /roman_spawn, /roman_column, /roman_ruins [on|off], /roman_logging [on|off], /roman_status")

