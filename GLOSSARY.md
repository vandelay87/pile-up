# pile-up

An isometric, wave-based tower defence game where every kill leaves a body, and bodies pile up into terrain that shapes how enemies move.

## Language

### The map

**Cell**:
One square of the logical grid that everything in the game sits on.
_Avoid_: Tile (reserved for the drawn isometric diamond)

**Base**:
The central structure being defended. Enemies attack it like any other structure, and the run is lost when it is destroyed.
_Avoid_: Core, HQ

**Rock**:
A cell that is part of the map itself: no enemy can enter it, and nothing can be built or land on it. It never changes.
_Avoid_: Obstacle, blocked cell, wall

**Spawn edge**:
A map edge that enemies enter from during the current wave.

**Basin**:
From v6, a side space off a route, entered through a single mouth, that holds a deposit.
_Avoid_: Pocket (the overflow room beside a chokepoint), expansion

**No-build cell**:
Clear ground that enemies walk on but nothing can be built on. The map marks a margin of them along each spawn edge.
_Avoid_: Buffer zone, safe zone

### Structures

**Structure**:
Anything with HP that enemies attack when it is in their way: a wall, a building or the base.
_Avoid_: Target, obstacle

**Building**:
Anything the player builds: a tower, a pylon, a repair yard, a grinder, a barracks or (from v6) a rig.
_Avoid_: Structure (which also covers walls and the base)

**Repair yard**:
A building that restores HP to the other buildings around it and, from v6, to soldiers. It never repairs itself, walls or the base.
_Avoid_: Healer, medic

**Grinder**:
A building that hurts every enemy touching it, including those tumbling over it.
_Avoid_: Trap (enemies press against it, they don't step on it), spike wall (a wall is a pile)

**Repair**:
Restoring HP to a damaged building or, from v6, a soldier. Until v6 only buildings were repaired.
_Avoid_: Heal

**Drone**:
A repair yard's machine that flies out to one damaged building or (from v6) soldier, repairs it to full and flies back.

**Assignment**:
A building or (from v6) soldier the player has chosen for a repair yard's drone to repair first whenever it is damaged. Without one, the drone picks for itself.
_Avoid_: Target, priority

**Repair threshold**:
A repair yard's setting: its drone only picks a building whose HP has fallen below this share of its max HP, then repairs it to full. It applies to the yard's assignment too.
_Avoid_: Heal threshold, trigger

**Under repair**:
A building with a drone repairing it. It stops working until the drone lifts off, as if unpowered, except a pylon, which keeps powering.
_Avoid_: Offline, disabled

### Power

**Power grid**:
The power areas of the base and of every powered building. Building is only allowed on the power grid.
_Avoid_: Build zone, power zone, paint

**Power area**:
The square of cells that the base or one building powers around itself. A pylon's power area is much larger than a tower's.
_Avoid_: Radius, range (range belongs to towers' fire)

**Powered**:
A building that has a cell in the power area of the base or of another powered building. A building cut off from the base is **unpowered** and stops working.

**Pylon**:
A building whose only job is to extend the power grid, much further than other buildings do.

### Bodies

**Body**:
What one killed enemy or dead soldier adds to the world; the single unit a pile is made of. "Corpse" is an accepted synonym in player-facing text.

**Pile**:
The stack of bodies on one cell, described by its level from 1 to 5.
_Avoid_: Mound, stack, height

**Level**:
The number of bodies in a pile, which sets how much it slows enemies.

**Wall**:
A pile at level 5. It is a state of a pile, not a separate object.
_Avoid_: Barricade

**Decay**:
A pile losing a level at the end of a wave, decided by a roll.
_Avoid_: Shrink

### Enemies

**Sensible route**:
The default route enemies follow, where piles and walls cost what they really cost.

**Direct route**:
The alternative route where piles are cheap and walls are worth breaking; an enemy that rolls into it commits until it is past the obstacle.
_Avoid_: Reckless, personality

**Barrier**:
A connected stretch of walls and buildings, touching side to side or corner to corner. Piles below a wall, rock and the base are never part of one.
_Avoid_: Run (a run is one game), wall line, cluster

**Crush**:
A dense, stalled crowd of living enemies pressed against a barrier, one per barrier. The base never has one: enemies there have arrived. "Mob" and "swarm" are informal words for enemies, not for a crush.
_Avoid_: Pile up, jam, clump (piles are bodies; a crush is alive)

**Pressure**:
How close a crush is to overflowing, shown as a gauge above it. It rises while the crush stays stalled, faster the bigger the crush, and drops as its enemies overflow.
_Avoid_: Density meter, stress

**Overflow**:
Enemies from a crush at breaking point tumbling over the wall or building in their way, into the nearest free cell towards their destination or onto a building.
_Avoid_: Spill-over, climb, breach

**Tumble**:
One enemy's fall over the wall or building in front of it during an overflow, from leaving the crush to landing on a free cell beyond or on top of a building. It falls faster than walking and can be shot on the way. "Tumble" still fits when the far side is lower or a pile.
_Avoid_: Climb, climber, jump

**Perched**:
An enemy standing on top of a building or the base, where a tumble or a jump landed it. It attacks what it stands on until it dies or that is destroyed.
_Avoid_: Mounted, climber, on the roof

**Overflow tier**:
How hard a crush is overflowing, read from its pressure: a **trickle** (one enemy now and then), a **stream** (a steady line) or a **surge** (the front ranks pouring over together).
_Avoid_: Stage, phase

**Bloater**:
A second type of enemy that blows up when it dies, or by itself after a short fuse once it reaches a structure or a soldier in its way. Its blast kills enemies, damages buildings and soldiers, and erases piles and walls, and it leaves no body.
_Avoid_: Bomber, kamikaze, creeper, exploding enemy

**Jumper**:
A type of enemy that always takes the direct route and jumps over walls, over or onto buildings, and onto the base, without needing a crush. A barrier too thick for one jump stops it.
_Avoid_: Climber (a climb is never a tumble or a jump)

**Jump**:
A jumper's leap over the walls or buildings in its way, or onto a building or the base, crossing only a few cells and followed by a cooldown. It is never part of an overflow.
_Avoid_: Tumble, climb, hop

**Brute**:
A type of enemy that always takes the direct route and breaks walls, buildings and the base much faster than other enemies. It never tumbles: it goes through a defence, never over it.
_Avoid_: Tank, breaker

### Units

**Unit**:
Anything the player trains and gives orders to. Each one is selected and ordered on its own or as part of a selection. A repair yard's drone is not a unit.
_Avoid_: Troop, minion

**Soldier**:
The one kind of unit in v4: it shoots enemies in range like a tower, and only moves when ordered. Enemies attack it when it is in their way, as they do a structure, but it is not one.
_Avoid_: Fire squad (nothing groups soldiers except the player's selection), marine, trooper

**Order**:
An instruction the player gives to the selected units, such as move or stop. Units can be given orders at any time, including while paused.
_Avoid_: Command (reserved for the simulation's input)

**Barracks**:
The building that trains soldiers. Each one adds to the player's capacity.
_Avoid_: Armoury, garrison (soldiers don't go inside it)

**Capacity**:
How many units the player can have at once: the sum of what every barracks they own adds. Each soldier takes up one, including soldiers still waiting to be trained.
_Avoid_: Supply, population, soldier cap

**Rally point**:
The place a barracks sends each soldier it trains. Without one, a new soldier stands beside the barracks.
_Avoid_: Waypoint, spawn point

**Formation**:
The shape that soldiers given a Move order take where they arrive: a cluster around the point, or a line across their direction of travel. One setting covers the whole army.
_Avoid_: Stance, squad (nothing groups soldiers except the player's selection)

**Elevation**:
The level of the cell a soldier stands on: 0 on the ground, up to 5 on a wall. The higher a soldier's elevation, the further it fires.
_Avoid_: High ground (every level counts, not only the top), height

**Knock-off**:
A soldier standing on a wall being thrown off it when a tumble or a jump passes over its cell, onto the ground on the side the tumble or jump lands, among the enemies that came over. It keeps its spot and makes its way back if it survives.
_Avoid_: Knock-back, fall, dismount

**Recover**:
Until v6, a soldier returning to full HP at the end of a wave, when nothing else restored it. Retired from v6: a soldier is repaired by a drone instead.
_Avoid_: Heal

**Control group**:
A selection of units the player has saved under a number key, to select again with one key.
_Avoid_: Squad, team

### Flow of play

**Run**:
One game, from the first wave until the base extracts or is destroyed. A restart begins a new run.
_Avoid_: Game, match, session

**Tuning session**:
One launch of the game from the editor, across however many runs it spans. Its settings are saved to its own file in `data/settings/tuning-sessions/` whenever they change.
_Avoid_: Playtest (a playtest is the human playing, not the file)

**Wave**:
One spawned group of enemies. From v6 the base's mining draws them, and a higher pace draws more; until v6 a wave ran from pressing "next wave" until the last of them died.
_Avoid_: Round, level, surge (an overflow tier), raid, swarm

**Pace**:
How hard the base mines, set by the player in a few steps from Off to High. A higher pace mines more and draws more enemies.
_Avoid_: Mining speed, intensity, drill setting

**Threat**:
From v6, how dangerous the waves have become, in place of the wave number. Time and minerals mined raise it, mining most; it never falls, so easing off slows it but never stops it.
_Avoid_: Threat level (a level belongs to a pile), difficulty, wave number

**Alert**:
From v6, how stirred up the enemies are by the mining. It fills faster at a higher pace, a wave comes when it is full, and it stays empty until that wave is over.
_Avoid_: Noise, attention, wave timer, countdown

**Burst**:
A group of a wave's enemies spawned together on one stretch of the spawn edge. Late waves' bursts come so fast they run together into one flood.
_Avoid_: Clump (a clump suggests a crush), pack, spawn group

**Scattered enemy**:
An enemy spawned alone, on its own cell anywhere along a spawn edge: either one of a wave's enemies between its bursts or, from v6, one of the steady trickle that keeps coming whatever the pace, Off included.
_Avoid_: Straggler (a straggler is left behind, not spawned apart)

**Build phase**:
Until v6, the time between waves, which lasted until the player pressed "next wave". From v6 it is retired in favour of the quiet.
_Avoid_: Intermission

**Quiet**:
From v6, the time between a wave's end and the next wave, while the alert refills. Scattered enemies keep coming through it, and at Off it lasts until the pace is raised.
_Avoid_: Build phase, intermission, lull

**Enemies left**:
The enemies in the current wave not yet killed, including those not yet spawned. Until v6, between waves it also gave the next wave's size and how many of them are each special type: bloaters, jumpers and brutes; from v6 it shows only during a wave.

**Wave tail**:
The end of a wave, once Enemies left falls to a set count, which grows with the wave number (from v6, with threat).
_Avoid_: Endgame, stragglers

**Quota**:
From v6, how much Aether must be mined before the base can extract.
_Avoid_: Goal, target

**Extraction**:
From v6, how a run is won: once the quota is met, the player chooses to leave, the drill stops, and the base must survive a countdown under siege. Once started it can't be called off.
_Avoid_: Escape, evacuation, liftoff

**Yield**:
From v6, what a run banks when the base extracts: every mineral mined. A run that ends with the base destroyed banks nothing.
_Avoid_: Score, haul

**Debrief**:
From v6, the screen at the end of a run, won or lost, showing the outcome, the yield and the run's stats.
_Avoid_: Game-over screen, scorecard, summary

### Economy

**Mineral**:
Anything the drill mines. From v6, gold is the mineral the player spends; a deposit can hold others.
_Avoid_: Resource, ore

**Gold**:
The currency: the mineral the player spends on buildings and soldiers. From v6 it comes only from mining.
_Avoid_: Money, credits, minerals (gold is one mineral)

**Aether**:
From v6, an alien mineral the player can't spend. Mining enough of it meets the quota.
_Avoid_: Fuel, escape mineral

**Deposit**:
A finite store of minerals in the ground, with its own mix of them. A miner mines the deposit it sits on until it runs dry.
_Avoid_: Vein (a rich vein is something else), field, node

**Rich vein**:
From v6, a windfall of gold a miner sometimes strikes while mining, on top of its deposit, far more often at a high pace.
_Avoid_: Jackpot, bonus, strike

**Miner**:
Anything that mines a deposit: from v6 the base, and a rig.
_Avoid_: Drill (flavour only: the base is a drill), extractor

**Rig**:
From v6, a building that mines the deposit it is built on, one to a deposit. It powers an area around itself as large as the base's and has an on/off switch. While it is switched on and powered it is **running**: it mines, and enemies may head for it as they do for the base. It stays standing once its deposit is dry.
_Avoid_: Outpost, drill, extractor, expansion

**Target miner**:
From v6, a miner enemies head for: the base, always, and every running rig, dry or not. Each enemy heads for whichever is nearest by route, and a wave's edges each lead to one.
_Avoid_: Objective, goal (a structure is never a "target")

**Bounty**:
Until v6, the gold one kill pays before any combo. From v6 kills pay nothing.

**Combo**:
A building's or soldier's own multiplier on the bounty of its kills, set by how many kills it made in an unbroken run. It breaks back to nothing when it goes too long without a kill. Each building and each soldier has its own; there is no combo for the whole defence. Dropped from v6 along with bounty.
_Avoid_: Streak, chain, global combo
