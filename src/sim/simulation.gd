class_name Simulation
extends RefCounted

signal command_rejected(reason: String)
signal pile_changed(cells: Array[Vector2i])
signal fields_changed
signal gold_changed(gold: int)
signal base_hp_changed(hp: float)
signal kills_changed(kills: int)
## The open waves' enemies left and their total size, sent only during a wave.
signal enemies_left_changed(left: int, size: int)
## The pace changed, or [param locked] did: the pace is locked once every miner is dry.
signal pace_changed(pace: Miners.Pace, locked: bool)
## A miner changed: built, switched, powered or unpowered, ran dry, or destroyed.
signal miner_changed(id: int)
signal building_placed(id: int)
signal building_destroyed(id: int)
signal power_changed
signal shots_fired(shots: Array[Buildings.Shot])
signal soldiers_added(ids: PackedInt32Array)
signal soldiers_died(deaths: SoldierDeaths)
signal training_changed(barracks_id: int)
signal blasts(went_off: Array[Blasts.Blast])
## Each perched enemy that died this tick and leaves a body, for its short fall to the ground.
signal perched_bodies(drops: Array[Perches.Drop])
signal phase_changed(phase: Waves.Phase)
## The alert reached its warning: the next wave's edges are picked.
signal wave_coming(edges: PackedStringArray)
## A wave started, with its size and its special enemies as [method Waves.special_counts]
## gives them.
signal wave_started(edges: PackedStringArray, size: int, specials: Dictionary)
## The last open wave's last enemy died: the quiet begins.
signal wave_ended
## The miners the coming or open wave's edges lead to, one for each that leads to any: set when
## its edges are picked and whenever the fields swap in, and empty once it is over.
signal wave_targets(miner_ids: PackedInt32Array)
signal game_over
signal restart_requested

enum Step {
	DRAIN_COMMANDS,
	LAND_BODIES_AND_UPDATE_FIELDS,
	MINE_AND_SPAWN,
	REBUILD_SPATIAL_HASH,
	MOVE_ENEMIES,
	MOVE_UNITS,
	BUILDINGS_ACT,
	UNITS_FIRE,
	REPAIR_BUILDINGS,
	REMOVE_DEAD,
	CHECK_WAVE_END,
}

const TICKS_PER_SECOND := 60
const SPEEDS: Array[int] = [1, 2, 4]
const DECAY_REBUILD_TICKS := Routing.REBUILD_TICKS
## The settings, as [group, key], whose change recomputes the power grid.
const POWER_AREA_SETTINGS := [
	["run", "base_power_area"],
	["towers", "power_area"],
	["grinders", "power_area"],
	["pylons", "power_area"],
	["repair_yards", "power_area"],
	["barracks", "power_area"],
]

var settings: Settings
var map: MapData
var ids := Ids.new()
var occupancy: Occupancy
var piles: Piles
var routing: Routing
var enemies: Enemies
var waves: Waves
var buildings: Buildings
var run_state: RunState
var miners: Miners
var threat: Threat
var structures: Structures
var power_grid: PowerGrid
var repair_yards: RepairYards
var overflow: Overflow
var perches: Perches
var jumps: Jumps
var unit_paths: UnitPaths
var soldiers: Soldiers
var soldier_attacks: SoldierAttacks
var barracks: Barracks
var bloater_blasts: Blasts
var step_observer := Callable()
var tick_count := 0
var paused := false
var speed := 1
var tick_cost := TickCost.new()
## The deaths the last removal step took, read-only.
var deaths := Deaths.new()
## The soldiers the last removal step took, read-only.
var soldier_deaths := SoldierDeaths.new()
## The miners the coming or open wave is heading for, as last sent by [signal wave_targets].
var heading_for := PackedInt32Array()

var _command_queue: Array[Commands.Command] = []
var _rejections: Array[String] = []
var _fields_changed := false
var _targets_due := false
var _changed_cells: Array[Vector2i] = []
var _decay_due := false
var _placed: Array[int] = []
var _shots: Array[Buildings.Shot] = []
var _blasts: Array[Blasts.Blast] = []
var _perched_drops: Array[Perches.Drop] = []
var _run_seed: int
var _pending_steps := 0
var _restart_requested := false
var _reported_gold: int
var _reported_base_hp: float
var _reported_kills := 0
var _reported_pace := Miners.Pace.OFF
var _reported_pace_locked := false
var _soldiers_died := false
var _reported_enemies_left := 0
var _reported_wave_size := 0
var _wave_ended := false
var _reported_phase := Waves.Phase.QUIET
var _reported_game_over := false


func _init(run_settings: Settings, run_map: MapData, run_seed: int = 0) -> void:
	settings = run_settings
	map = run_map
	_run_seed = run_seed
	occupancy = Occupancy.new(map.width, map.height)
	piles = Piles.new(settings, map, occupancy, _system_rng("piles"))
	run_state = RunState.new(settings)
	threat = Threat.new(settings)
	power_grid = PowerGrid.new(settings, map)
	buildings = Buildings.new(settings, map, occupancy, piles, run_state, power_grid, ids)
	repair_yards = RepairYards.new(settings, buildings)
	structures = Structures.new(map, occupancy, piles, buildings, run_state)
	routing = Routing.new(settings, map, occupancy, piles, structures)
	miners = Miners.new(settings, map, buildings, routing)
	enemies = (
		Enemies
		. new(
			settings,
			map,
			occupancy,
			piles,
			routing,
			structures,
			_system_rng("enemies"),
			_system_rng("swarm"),
		)
	)
	waves = Waves.new(settings, map, enemies, _system_rng("waves"), _run_seed)
	perches = Perches.new(settings, map, occupancy, structures, buildings, enemies)
	overflow = Overflow.new(
		settings, map, structures, buildings, enemies, routing, perches, _system_rng("overflow")
	)
	jumps = Jumps.new(settings, map, structures, buildings, enemies, routing, perches)
	enemies.jumps = jumps
	bloater_blasts = Blasts.new(settings, map, enemies, buildings, piles, run_state)
	unit_paths = UnitPaths.new(settings, map, occupancy, piles, structures)
	soldiers = Soldiers.new(settings, map, occupancy, piles, structures, ids, unit_paths)
	soldier_attacks = SoldierAttacks.new(settings, routing, enemies, soldiers)
	barracks = Barracks.new(settings, map, buildings, run_state, soldiers, unit_paths)
	_reported_gold = run_state.gold
	_reported_base_hp = run_state.base_hp


func queue_command(command: Commands.Command) -> void:
	_command_queue.append(command)


func reject_command(reason: String) -> void:
	_rejections.append(reason)


func change_setting(group: String, key: String, new_value: Variant) -> void:
	var error := settings.change(group, key, new_value)
	if not error.is_empty():
		reject_command(error)
		return
	if [group, key] in POWER_AREA_SETTINGS:
		power_grid.recompute(buildings)
	var costs_walls := group == "enemies" and key in ["speed", "structure_damage"]
	if (group in ["routing", "piles"] or costs_walls) and routing.rebuild():
		_fields_swapped()
	if [group, key] == ["overflow", "band"]:
		overflow.relabel()
	if group == "piles" or [group, key] == ["soldiers", "wall_climb_slow"]:
		unit_paths.refresh_costs()


## Debug: fills the alert, so the next wave starts this tick. Rejected during a wave and while
## the fields rebuild.
func send_wave() -> void:
	var label := Commands.SendWave.LABEL
	if is_rebuilding_fields():
		reject_command("%s: the fields are still rebuilding" % label)
		return
	var error := waves.send_wave()
	if not error.is_empty():
		reject_command("%s: %s" % [label, error])


## Kills the first [param count] living enemies on the field. They are removed at
## [constant Step.REMOVE_DEAD] like any kill: they count and leave bodies.
func kill_enemies(count: int) -> void:
	if count < 1:
		reject_command("%s: the count must be at least 1" % Commands.KillEnemies.LABEL)
		return
	var killed := 0
	for i in enemies.count:
		if killed == count:
			break
		if enemies.is_alive(i):
			enemies.kill(enemies.ids[i])
			killed += 1


func decay_piles() -> void:
	_decay_due = true


## Whether the fields are rebuilding on the worker threads, or will at this tick's step 1 for a
## decay.
func is_rebuilding_fields() -> bool:
	return _decay_due or routing.is_rebuilding()


func build(kind: StringName, origin: Vector2i) -> void:
	var error := buildings.build_error(kind, origin)
	if not error.is_empty():
		reject_command("%s: %s" % [Commands.Build.label_for(kind), error])
		return
	var placed := buildings.build(kind, origin)
	_placed.append(placed.id)
	_changed_cells.append_array(placed.footprint)
	# Soldiers' paths and regions see the building at once, so orders in the same drain do.
	unit_paths.update(placed.footprint)
	soldiers.push_out_of(Rect2i(placed.origin, Buildings.footprint_size(placed.kind)))
	if placed.kind == Buildings.REPAIR_YARD:
		repair_yards.add(placed)
	elif placed.kind == Buildings.BARRACKS:
		barracks.add(placed)
	elif placed.kind == Buildings.RIG:
		miners.add_rig(placed)


func assign(yard_id: int, building_id: int) -> void:
	var error := repair_yards.assign(yard_id, building_id)
	if not error.is_empty():
		reject_command("%s: %s" % [Commands.Assign.LABEL, error])


func clear_assignment(yard_id: int) -> void:
	var error := repair_yards.clear(yard_id)
	if not error.is_empty():
		reject_command("%s: %s" % [Commands.ClearAssignment.LABEL, error])


func set_repair_threshold(yard_id: int, percent: int) -> void:
	var error := repair_yards.set_threshold(yard_id, percent)
	if not error.is_empty():
		reject_command("%s: %s" % [Commands.SetRepairThreshold.LABEL, error])


func add_gold(amount: int) -> void:
	run_state.add_gold(amount)


func request_restart() -> void:
	_restart_requested = true


## A fresh run with the pending restart settings. A changed map path loads that map; if it
## won't load, the run keeps this one.
func next_run(new_seed: int) -> Simulation:
	var next_settings := settings.for_next_run()
	var next_map := map
	if next_settings.map_path != settings.map_path:
		var loaded := MapData.load_file(next_settings.map_path)
		if loaded.map == null:
			push_error(loaded.error)
		else:
			next_map = loaded.map
	return Simulation.new(next_settings, next_map, new_seed)


func set_paused(value: bool) -> void:
	paused = value
	_pending_steps = 0


func set_speed(value: int) -> void:
	if value not in SPEEDS:
		reject_command("speed: expected one of %s, got %d" % [SPEEDS, value])
		return
	speed = value


func step_one_tick() -> void:
	if paused:
		_pending_steps += 1


func run_frame() -> void:
	if paused:
		_apply_queued_commands()
		_emit_signals()
	var was_paused := paused
	var ticks := _pending_steps if was_paused else speed
	_pending_steps = 0
	for n in ticks:
		var started := Time.get_ticks_usec()
		tick()
		tick_cost.record((Time.get_ticks_usec() - started) / 1000.0, Time.get_ticks_msec())
		if paused and not was_paused:
			break


func tick() -> void:
	_drain_commands()
	if run_state.is_game_over:
		tick_count += 1
		_emit_signals()
		return
	_land_bodies_and_update_fields()
	_mine_and_spawn()
	_rebuild_spatial_hash()
	_move_enemies()
	_move_units()
	_buildings_act()
	_units_fire()
	_repair_buildings()
	_remove_dead()
	_check_wave_end()
	tick_count += 1
	_emit_signals()


func _emit_signals() -> void:
	if run_state.gold != _reported_gold:
		_reported_gold = run_state.gold
		gold_changed.emit(_reported_gold)
	if run_state.base_hp != _reported_base_hp:
		_reported_base_hp = run_state.base_hp
		base_hp_changed.emit(_reported_base_hp)
	if run_state.kills != _reported_kills:
		_reported_kills = run_state.kills
		kills_changed.emit(_reported_kills)
	_emit_enemies_left()
	for id in miners.take_changed():
		miner_changed.emit(id)
	var locked := miners.all_dry()
	if miners.pace != _reported_pace or locked != _reported_pace_locked:
		_reported_pace = miners.pace
		_reported_pace_locked = locked
		pace_changed.emit(_reported_pace, _reported_pace_locked)
	var placed := _placed
	_placed = []
	for id in placed:
		building_placed.emit(id)
	for id in buildings.take_destroyed():
		building_destroyed.emit(id)
	var added := soldiers.take_added()
	if not added.is_empty():
		soldiers_added.emit(added)
	if _soldiers_died:
		_soldiers_died = false
		soldiers_died.emit(soldier_deaths)
	for id in barracks.take_changed():
		training_changed.emit(id)
	if power_grid.take_changed():
		power_changed.emit()
	if not piles.changed.is_empty():
		pile_changed.emit(piles.take_changes())
	if not _shots.is_empty():
		var shots := _shots
		_shots = []
		shots_fired.emit(shots)
	if not _blasts.is_empty():
		var went_off := _blasts
		_blasts = []
		blasts.emit(went_off)
	if not _perched_drops.is_empty():
		var drops := _perched_drops
		_perched_drops = []
		perched_bodies.emit(drops)
	if waves.phase != _reported_phase:
		_reported_phase = waves.phase
		phase_changed.emit(_reported_phase)
	if waves.take_coming():
		_targets_due = true
		wave_coming.emit(waves.next_edges)
	for wave in waves.take_started():
		_targets_due = true
		wave_started.emit(wave.edges, wave.size, wave.specials)
	if _wave_ended:
		_wave_ended = false
		_targets_due = true
		wave_ended.emit()
	if _targets_due:
		_targets_due = false
		var targets := _wave_targets()
		if targets != heading_for:
			heading_for = targets
			wave_targets.emit(targets)
	if _fields_changed:
		_fields_changed = false
		fields_changed.emit()
	var rejections := _rejections
	_rejections = []
	for reason in rejections:
		command_rejected.emit(reason)
	if run_state.is_game_over and not _reported_game_over:
		_reported_game_over = true
		game_over.emit()
	if _restart_requested:
		_restart_requested = false
		restart_requested.emit()


# Only during a wave: in the quiet the HUD shows the alert instead.
func _emit_enemies_left() -> void:
	if waves.phase != Waves.Phase.WAVE:
		return
	var left := waves.enemies_left
	var size := waves.open_size
	if left != _reported_enemies_left or size != _reported_wave_size:
		_reported_enemies_left = left
		_reported_wave_size = size
		enemies_left_changed.emit(left, size)


func _drain_commands() -> void:
	_observe(Step.DRAIN_COMMANDS)
	_apply_queued_commands()


# Step 0's drain. While paused it also runs on every frame, as the next tick's step 0 run early:
# nothing else runs between it and that tick, so a replay that drains the same commands at the
# tick's own step 0 ends in the same state.
func _apply_queued_commands() -> void:
	var commands := _command_queue
	_command_queue = []
	for command in commands:
		if run_state.is_game_over and command is Commands.Play:
			var play := command as Commands.Play
			reject_command("%s: the run is over" % play.label())
		else:
			command.apply(self)


func _land_bodies_and_update_fields() -> void:
	_observe(Step.LAND_BODIES_AND_UPDATE_FIELDS)
	piles.land()
	_changed_cells.append_array(piles.take_field_changes())
	_changed_cells.append_array(buildings.take_field_changes())
	# A rebuild swaps in REBUILD_TICKS after it started, with every change since replayed.
	if routing.advance_rebuild():
		_fields_swapped()
	var decayed := _decay_due
	if decayed:
		_decay_due = false
		_changed_cells.clear()
		piles.decay()
		overflow.relabel()
	# A decay and a seed change on one tick are one rebuild, or one follow-up to the rebuild in
	# flight.
	if miners.take_seed_change():
		routing.set_seeds(miners.target_seeds())
	elif decayed:
		routing.start_rebuild()
	if not _changed_cells.is_empty():
		var cells := _changed_cells
		_changed_cells = []
		routing.update(cells)
		overflow.update(cells)
		unit_paths.update(cells)
	if routing.step():
		_fields_swapped()


func _fields_swapped() -> void:
	_fields_changed = true
	_targets_due = true


# The miner each edge of the coming wave, or of the open waves, leads to from its middle spawn
# cell, each named once, in edge order.
func _wave_targets() -> PackedInt32Array:
	var edges := waves.next_edges.duplicate()
	for wave in waves.open_waves():
		for edge in wave.edges:
			if edge not in edges:
				edges.append(edge)
	var targets := PackedInt32Array()
	for edge in edges:
		var cells := map.spawn_cells(edge)
		if cells.is_empty():
			continue
		var target := miners.target_of(cells[cells.size() / 2])
		if target != Miners.NONE and not targets.has(target):
			targets.append(target)
	return targets


func _mine_and_spawn() -> void:
	_observe(Step.MINE_AND_SPAWN)
	var mined := miners.step()
	run_state.credit(mined)
	threat.add_minerals(mined.gold + mined.aether)
	threat.step()
	waves.step(miners.pace, threat, miners.all_dry(), miners.mining_rigs())
	barracks.step()


func _rebuild_spatial_hash() -> void:
	_observe(Step.REBUILD_SPATIAL_HASH)
	enemies.rebuild_spatial_hash()


func _move_enemies() -> void:
	_observe(Step.MOVE_ENEMIES)
	enemies.move(waves.tail_mask(), overflow.band_mask)
	overflow.step()
	jumps.step()
	# Buildings.pending_destroyed is the live list, so it holds what perched attacks destroy too.
	perches.step(buildings.pending_destroyed())


func _move_units() -> void:
	_observe(Step.MOVE_UNITS)
	soldiers.need_restarted()
	unit_paths.step()
	var knock_offs := overflow.take_knock_offs()
	knock_offs.append_array(jumps.take_knock_offs())
	soldiers.step(enemies, knock_offs)
	soldier_attacks.step()


func _buildings_act() -> void:
	_observe(Step.BUILDINGS_ACT)
	# Enemies hold still through steps 6 and 7, so their field values are shared by every pick.
	enemies.begin_targeting()
	_shots = buildings.act(enemies, perches)


func _units_fire() -> void:
	_observe(Step.UNITS_FIRE)
	soldiers.fire(enemies, _shots)
	enemies.end_targeting()


func _repair_buildings() -> void:
	_observe(Step.REPAIR_BUILDINGS)
	repair_yards.step()
	buildings.under_repair = repair_yards.under_repair()


func _remove_dead() -> void:
	_observe(Step.REMOVE_DEAD)
	deaths = enemies.remove_dead()
	_blasts.append_array(bloater_blasts.resolve(deaths, soldiers))
	perches.release_destroyed(buildings.pending_destroyed())
	# A perched enemy's body drops off its building; a tumbler's or a jumper's falls back.
	_perched_drops.append_array(perches.drop_cells(deaths))
	overflow.fall_back(deaths)
	jumps.fall_back(deaths)
	piles.queue_bodies(deaths)
	soldier_deaths = soldiers.remove_dead(deaths)
	_soldiers_died = not soldier_deaths.is_empty()
	if _soldiers_died:
		soldier_attacks.end_on(soldier_deaths.ids)
		piles.queue_bodies(soldier_deaths.bodies())
	for id in buildings.pending_destroyed():
		barracks.remove(id)
	run_state.record_kills(deaths)
	waves.record_kills(deaths)


func _check_wave_end() -> void:
	_observe(Step.CHECK_WAVE_END)
	if not run_state.is_game_over and waves.check_end():
		_wave_ended = true
		decay_piles()
		soldiers.recover_all()


func _system_rng(system: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _system_seed(system)
	return rng


func _system_seed(system: String) -> int:
	return hash([_run_seed, system])


func _observe(step: Step) -> void:
	if step_observer.is_valid():
		step_observer.call(step)
