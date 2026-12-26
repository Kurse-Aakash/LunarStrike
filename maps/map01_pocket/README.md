# Map 1, Discrete locale: the pocket city

A town in a drained pocket under Europa's ice: an elliptical void about 112 x 88 m and 56 m tall, sealed by an
insulating concrete liner, with the metro crossing it north to south at level 0. Every level is a solid plate of the
same base tile (an equilateral triangle, 6.5 m sides) out to the liner; only whole tiles are used, so a narrow gap is
left where the curved wall cuts the grid. Thirteen levels (−6 to +6, 3.5 m storeys), each a solid plate with no drops to the level below: covered avenues
and alleys, two single-storey plazas on every level, public spiral stairs with landings, multi-storey compounds with private
stairs, three sized air plants (their scrubbers, electrolysers and tanks, like the water works and heat exchangers, laid out in aligned rows under pipe headers), and low storage under the dome where the headroom is under 2.4 m. Neighbouring units
of the same trade in one hexagon share one open floor.

**Level 0, the arrivals floor:** the metro runs north-south in the two tile bands either side of x = 0 (the track
pit west, the passenger platform east). Three gates (north, main, south) open from the platform onto Station Road, the
next band east. The west side of the same track is the freight dock: the stretch of Tube Lane south of Lantern Street,
with three cargo doors in the tube wall, warehouses behind it, goods lifts down to bulk stores on level -1, and a customs
line with a checkpoint at each end. North of the station plaza are lodgings, a money changer and the two hiring halls;
round the plaza food and shops; customs and the freight forwarders sit where the dock meets the town. Named rooms are
labelled on the atlas.

**Units:** no unit (a home, a dorm, a shop, a workshop, a warehouse) is smaller than 3 adjacent tiles (591 sq ft); a
whole hexagon floor is two half-hexagon units. A pocket of 1 or 2 tiles joins the unit next door, or becomes a nook of
the street. Homes and dorms are sized to about 150 sq ft a person.

**Neighbourhoods, plazas and stairs:** every level has two plazas (north and south of the middle) and two neighbourhoods
of homes (west and east; on level 0, behind the tube and south of the station), with shops, food and workshops round
and between them. Staff bunks stay inside the businesses' compounds. Public spiral stairs and compound stairs only
stand in hexagons that are built all round on every floor they serve, never at the open edge of the pocket. Inside a
building the partitions need not follow the tiles: each unit has a bathroom that fills a corner of its walls: two of its sides run along walls already there (outer,
party or hallway wall) from the corner itself, with no gap to them, and only the two new walls are built, the door in the
one facing into the unit. Every corner of the triangle grid is 60 or 120 degrees, so in a 60-degree corner the 2.2 m
square stands as close in as it fits and the narrow end between it and the corner is the pipe chase, inside the room,
with the riser in it; in a 120-degree corner the room widens along the second wall. A corner shared with the next unit's
bathroom is chosen first, so the two stand back to back round one riser. Corners blocked by a doorway, a hallway, a
stair's cylinder or a void are passed over (`room`, `corner` and `usable` in `mapdata.json`), tagged by what is in it (the same tags on the sheets and in
`mapdata.json`): **BWS** basin + WC + shower where people sleep or wash (homes, dorms, clinics, bathhouses, brothels);
**BW** basin + WC in the trades (restaurants, shops, bars, card halls, offices, workshops, farms, warehouses); **SINK**, a
utility sink in an open corner that is not a bathroom (scullery, sluice, wash-up, glass wash, cleaner's sink), as the
second corner of a one-trade floor that needs one; and **B**, a hand basin on the outside of the corner wall where the work
needs it (kitchens and food lines, treatment rooms, labs, brothel rooms, farms). Machine floors of the plants have none:
their crews use the shift-bunk floor. `mapdata.json` lists `bathrooms` (with `tier` and `fixtures`), `basins` and `sinks`. Every building (a hexagon,
floor by floor) has two entrances from a street, plaza or alley, and every compound two street doors on its lowest
floor; blocks with no frontage get a covered alley cut to them. `details/dorm_hexagon_detail.png` is a detail view of
a staff dorm hexagon (two 4-bed units) and `details/hostel_hexagon_stair_detail.png` the same hexagon as a floor of a multi-storey hostel with a switchback stair core, with `restaurant_hexagon_detail.png` and `office_hexagon_detail.png` (one trade on a whole hexagon floor; `plan2.py`, `iso2.py`, `sheet2.py` with `restaurant_layout` or `office_layout`), all drawn by the scripts beside them. `stair_cores_by_building_type.png` puts one standard switchback core (on the north spoke, beside the riser) into every building type, and `stair_cores_and_tile_variations.png` shows how it turns to fit the half, 4-tile and 5-tile floors the map makes, the public spiral hexagons, and a section through a mixed stack (`types_sheet.py`, `tiling_sheet.py`). `building_types_by_tile_variation.png` (one page) crosses every use the map builds (homes, staff dorms, restaurants, shops, bars and card halls, brothels, offices, clinics, workshops, farms, utility plants, warehouses) with every floor shape (whole hexagon, half hexagon, 4 tiles, 5 tiles, round a public spiral), furnished by rule round the core, the wet corners and the doors (`matrix.py`, needs shapely). Utility equipment (scrubber skids, electrolyser stacks, tanks, vats, rack rows) is never scattered: it stands in a regular array on one of the hexagon's axes, whole unbroken runs of two or more, with a pipe header over each run of skids. `stair_rules.png` sets out when a unit gets a stair: none on one floor (the public stairs serve it), a private stair on several floors (inside if 4+ tiles, on the avenue if 3; inside one unit it is open, a 1.1 m balustrade round the well and the landing open to the room, and only a stair two flats share is walled in with doors), and the door rule: 0.9 m clear on both sides of every door, checked by `kit.door_check` on every sheet (`python3 plan.py [stair]`, `iso.py [stair]` under Blender, `sheet.py [stair]`).

**Residents' halls:** each neighbourhood of homes stacks round its own residents' stair (HW and HE in the atlas), a
tight spiral at the centre of one hexagon that runs through all 13 levels. On every floor the half of that hexagon beside
the stair is the stair hall, with its own street door, and from it a residents' hallway (1.4 m, homes only) runs in the
interstices of the block: along the seams between hexagon buildings, and through the middle of a hexagon of two homes
along its dividing wall, past a small lobby at its centre (bathrooms there move to the middle tile of each home). Every
home of the block opens onto the hallway or the stair hall, never through another home or a business: 121 homes are on
a hallway, the rest of the block (where streets box the stair hexagon in) open onto the street. The hallway runs
straight on into the stair hall with no wall between them, and wherever it reaches a street or plaza it has a 1.2 m
residents' street door; where that happens on a corner of a facade, its end widens into a small porch so the door sits in
a straight run of wall. Narrow wedges between branches are closed up so its walls run straight. Its bends are single mitres, and wherever a hallway wall would meet another wall of a room at a sharp angle the spike is cut off square (`source/chamfer.py`), so no room corner on the hallway is sharper than about 115 degrees.

**Furnishing by shape (level 0 so far, `SHAPE_LV=0`):** a building is a cluster of triangle tiles joined edge to edge,
whatever hexagons they fall in, and its walls lie on lattice lines that run straight across hexagon edges; so each trade
floor on level 0 is laid out from its whole shape by rules, not from a per-hexagon template. In order: a counter a step
inside the street door; racks in the sharp 60-degree corners; the trade's wall kit (workbenches, shelves, the kitchen line
or the bar on the walls farthest from the street, clinic beds head to the wall); then its floor kit (machines, gondolas,
tables, desks, vats, crates, server racks) in rows along the longest wall's lattice direction, with the trade's aisle.
Nothing goes within reach of a door, in front of the bathroom door, at a stair's landing or across an open edge to a
same-trade neighbour, and every item is checked so the doors, the bathroom door and the landing stay joined by a walkway
at least 0.9 m wide. `mapdata.json` `shapes` lists each floor's shape (`3a`, `5b`, ... by tile count), its tiles and
hexagons and what went in. On a merged floor (level 0) a building that has grown into other hexagons is never taken as a compound floor, so it stays
one trade floor (before, one became a 16-tile owner's flat). A cramped floor (a stair's cylinder in it, doors on every wall) that
takes fewer than three items is laid out again with a three-quarter-size kit and tighter clearances. Bathrooms keep clear of every doorway and of a stair's cylinder, and never cut a floor in two; where
a corner leaves no room for 2.2 m they shrink, to 1.6 m at the least.

**Doors and signs:** every doorway up to 1.6 m wide (`doors` in `mapdata.json`, 1,369 of them: unit and bathroom doors,
shop doors, residents' hallway and street doors) gets a hinged leaf 2.1 m high under a lintel, shut at the start. In the
game F (the interact key) opens the door you are looking at, away from you, and shuts it again (`pocket_door.gd`, an
AnimatableBody3D on the hinge, so a shut door blocks the way); in the browser viewer it is E. `signs` holds the boards:
a name over each business's street doors (its compound's trade, or a made-up owner and trade), "Homes West/East ·
residents" over the residents' street doors, plaza names and street names hung across the way, each stair's number,
the floors it serves and the floor you are on beside its landing, and WC plates on the bathroom doors (Label3D boards in
the game, one text atlas in the viewer). Turn either off with the `doors` and `signs` exports on the scene.

**Looking up (`LOOKUP=1`, the default):** storeys are 3.5 m, too low for a mezzanine inside one, so the city opens up
by taking slab away over part of a space and keeping a gallery round it (`atria`, `mezzanines`, `street_slots` in
`mapdata.json`). Atrium plazas: wherever a hexagon is a whole plaza on three or more floors in a row (at most four storeys)
the inner hexagon of each upper floor is cut away: a void 5.6 m across inside a 2.8 m gallery ring with a glass balustrade
and steel top rail, a bridge across it on every second floor along a lattice line, and lit panels under the top (8
atriums, in the plaza columns above and below the station). Mezzanine businesses: a multi-storey trade whose floor and the
floor above are both trades loses the two tiles of the upper floor farthest from its stair landing (never a tile with a
door, the bathroom or the stair), so the floor below rises 7 m there under a gallery (6). Street slots: along the West
and East avenues the level 1 street is cut down the middle, 2.4 m wide, over the level 0 street, leaving 1.6 m walkways
along the shopfronts and a footbridge at every hexagon row (13 lengths). Furniture, staff and bathrooms keep off every
void, and the Godot test casts rays down each one to check it is open to the floor below.

**Stair cylinders:** every spiral stair (public, residents' and compounds' private ones) stands in its own cylinder wall,
floor to ceiling on every floor it serves, open only over its landing, where the stair meets the floor (it replaces the
railings round the well). Where a stack's landing meets a street or plaza at its corner it stands open to it, with no wall.

**Homes as three-hexagon stacks (for now):** Homes West and Homes East are each three hexagons packed round one shared
corner (`STACK=1`, `TRI=1`, the defaults). The residents' stair climbs on that corner, in a small landing cut from the six
tiles that meet there; each hexagon is split along its diameter through the corner into two flats, so all six flats of a
floor open onto the landing, the two bathrooms of a hexagon back to back near its centre. A hexagon holds its flats on a floor where it
is whole, under full headroom, with no plaza or avenue across it; side streets across it are built over (36 tiles). The stair
climbs inside its own cylinder (see above); the landing round it is 3.4 m to its corners, so there is a 1.2 m way round
the cylinder to every flat door. The stair climbs every floor on which all six tiles round its corner stand: West -4 to +4 (44 flats), East -6 to +6 (74
flats), 118 in all. Where one of the three is a street or plaza at the corner (East, level 0: the Station Plaza) the
landing opens straight onto it; otherwise a short hallway runs out along one hexagon's diameter to a residents' street
door. Every other unit is trade, work or staff dorms. `TRI=0` gives the single-hexagon stacks, `STACK=0` the earlier
neighbourhoods.

**Fewer streets (level 0 so far):** only the avenues stay open-air on level 0: Tube Lane and the dock, Station Road and
the two outer avenues, with the plazas and a street link to every public stair and station exit (`STREETS_LV` in the
build). The side streets and the alley rooms are built over. A building left without a street of its own is merged into
the building beside it that has one, repeatedly, so a deep block merges inward from its street fronts into a few larger
buildings, each entered from the street; no passages or alley rooms are needed. `mapdata.json` lists `merged`;
`details/level0_streets_before_after.png` compares the floor before and after. (Indoor passages in the seams are still in
the build, off by default: `PASS_LV=0`.) `mapdata.json` lists
`home_stairs`, `halls`, `hallways` (seam segments), `hallway_floor` (the floor polygons as built), `hallway_doors`
(to a home or the street), `hall_lobbies` and `hall_homes`; the slicer draws them.

**Explore it:** open `pocket_explore.tscn` (the project's main scene) and press F5. You start on the station
platform beside the rails by the north gate, looking south. The corner readout gives your level and grid square; match it against
`map01_pocket_atlas.pdf` (a page per level, a compound directory and the air budget). R reloads. The FPS
controls are in [`../../fps/README.md`](../../fps/README.md).

| File | What it is |
|---|---|
| `map01_pocket.glb` | The level: the architecture only, with no furniture and no NPC markers. Meshes ending `-col` import as solid static bodies; the stairs' treads are drawn only, and you walk up invisible ramps (`-colonly`). |
| `pocket_city_explorer.html` | The same level in a web browser: open it (online, for its three.js libraries) and walk it with WASD and the mouse; F flies. Built by `source/web/` (compressed copy of the level embedded). |
| `pocket_explore.gd` / `.tscn` | Loads the level, lights the streets (no-shadow omni lights from `lights.json`), places the player. |
| `mapdata.json` | Everything else the build knows: streets, plazas, stairs, compounds, alleys, staff posts, patrols, beats, the air budget. |
| `lights.json` | Light positions (Godot coordinates). |
| `map01_pocket_atlas.pdf` | The labelled atlas. |
| `source/` | The Blender build (`build_pocket3.py`), the plan renders and the atlas script. |
| `test_pocket.gd` | Self-test: colliders, the spawn, walking the platform, the freight dock and its cargo doors, climbing a public and a private stair. |

Notes:
- **Stairs:** spiral stairs climb anticlockwise (seen from above), three-quarters of a turn per storey, with a
  flat landing flush with every floor they serve (a fifth to a quarter of the circle, turned to face the most usable
  floor); the rest of the opening is railed. Keep to the outer half of a compound's private stair.
- **Coordinates:** Blender's (x, y, z) is Godot's (x, z, −y). North on the plans is Godot's −Z.

Self-test: `godot --headless --path . -s res://maps/map01_pocket/test_pocket.gd`
