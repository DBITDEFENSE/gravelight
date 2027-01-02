# The Hollow Theater (T-639 on)

The owner's order of 1 January 2027 (his blueprint and brief): a large abandoned theatre
inside the existing map, reached on foot through two tunnels, no loading, no teleport, nothing of the old map removed.
His name for it: **The Hollow Theater**. Kino der Toten is broad mood only; plan, models and story are ours.

**Why it is under the ground.** The town's theatre stood over the old salt workings. One winter night in 1926, in the
middle of a performance, the ground gave way and the whole house went down into the hollow, upright. The town filled
in the street and did not speak of it. The front doors open onto packed earth; through the broken dome a shaft of
light and snow comes down. So the district needs no new surface.

Frame: node at world (-40, 0, 0); below, x is from the house's axis (world x = x - 40), y and z are world, north is -Z.

| Room | zone | x | z | floor y | ceiling y |
|---|---|---|---|---|---|
| Lobby | HOLLOW_HOUSE | -12..12 | -62..-50 | -13.6 | -8.2 |
| Grand foyer | HOLLOW_HOUSE | -18..18 | -50..-26 | -13.6 | -4.2 |
| Foyer stair | | flight x -2.5..2.5, z -41..-34 to -11.4; landing x -4.5..4.5, z -34..-31; side flights to x 9.5 | | upper gallery -9.2, z -34..-26 | |
| Auditorium | HOLLOW_STAGE | -18..18 | -26..14 | -13.6 (z -24) to -14.8 (z 8), flat to 14 | -3.6, dome |
| Balcony | HOLLOW_HOUSE | -18..18 | -26..-13 (curved front) | -9.2 | |
| Projection booth | HOLLOW_HOUSE | -5..5 | -26..-20.5 | -9.2 | -6.2 |
| West gallery | HOLLOW_WEST | -26..-18 | -34..14 | -13.6 | -6.2 |
| Gallery stair | | -26..-23 | bottom z -13, top -20.5, landing to -26 | to -9.2 | door x -18, z -23 to the balcony |
| East stair hall | HOLLOW_EAST | 18..30 | -34..-18 | -13.6 | -5.6; landing x 18..21 at -9.2, door x 18, z -23 |
| Dressing rooms | HOLLOW_EAST | 18..30 | -18..4 | -13.6 | -10.2 |
| Power room | HOLLOW_EAST | 18..30 | 4..20 | -13.6 | -8.8 |
| Workshop | HOLLOW_WEST | -30..-18 | 14..30 | -13.6 | -8.6 |
| Main stage | HOLLOW_STAGE | -18..18 | 14..30 | -13.6 | -3.6 |
| Catacombs | HOLLOW_UNDER | -16..16 | 14..36 | -18 | -14.1 |
| Stage stair | | 9..12 | 29 (stage) to 21.5 (under) | | |
| Stage trap (a drop) | | -1.2..1.2 | 18..20.4 | | |
| Primary tunnel | HOLLOW_UNDER | 16..38 | 24.5..27.5, then x 34.5..38, z 16.5..27.5 | -18 to -10 | 3.2 |
| Secondary tunnel | HOLLOW_UNDER | -20..-17 | 30..47 | -18 to -10 | 3.2 |

Primary: the Tally Room's west wall (world -2, -10, 18). Secondary: the Twin Galleries' west drift (world -58.5, -10, 47).

Loops: (1) foyer, auditorium aisles, cross aisle; (2) foyer stair, balcony, gallery stair, west gallery, foyer;
(3) west gallery, workshop, stage, auditorium; (4) east stair hall, dressing rooms, power room, stage, auditorium,
foyer; (5) stage stair, catacombs, stage (and the trap as a one-way way out of trouble); (6) primary tunnel,
catacombs, secondary tunnel, Twin Galleries, Well Drift, Tally Room.

Seats: three blocks by two (x -3.2..3.2 and 5.2..13.6 either side; z -21..-10 and -5.5..6), aisles 2 m, cross aisle
4.5 m. The south-east block lies crushed under the fallen dome: open floor for training. The rows can be clambered
over (collision 0.42 m high with sloped edges), so no block is a safe island.
