class_name Miners
extends RefCounted

## The miners, each mining the deposit it stands on, and the one pace that sets them all: the
## base, and each rig by its building id. A mining miner takes
## [code]mining.base_rate × income(pace)[/code] minerals a second (a rig [code]rigs.rate[/code] of
## that) in equal shares each tick, split by its deposit's mix (its starting contents), so every
## mineral in it runs out on the same tick. Once nothing is left it is dry and stays dry, and a
## destroyed rig leaves its deposit's remainder for the next.
##
## A rig is running while switched on and powered, and a running rig is a target, dry or not:
## the fields are seeded from every target miner, so enemies head for the nearest by route.

enum Pace { OFF, LOW, MEDIUM, HIGH }

## The base's miner id, as [constant Perches.BASE] names it.
const BASE := Perches.BASE
## No miner: what [method target_of] gives for a cell whose route reaches none.
const NONE := Perches.NONE
## A share of its deposit this small left is float error, not minerals: the miner is dry.
const DRY_SHARE := 1e-9
const NOT_A_RIG := "not a rig"

var pace := Pace.OFF

var _settings: Settings
var _map: MapData
var _buildings: Buildings
# The fields, for target_of().
var _routing: Routing
# The share of each deposit still in it, from 1 down to 0: the base's, then each rig deposit's
# by its index in MapData.deposits.
var _left := PackedFloat64Array()
# Each rig's deposit index and switch, by building id, in build order.
var _rig_deposits: Dictionary[int, int] = {}
var _switches: Dictionary[int, bool] = {}
# Each rig's running state as last reported, to report a change.
var _reported_running: Dictionary[int, bool] = {}
# The target miners the fields were last told of, by id.
var _seeded := PackedInt32Array([BASE])
var _changed := PackedInt32Array()


## Minerals by kind, fractional: what a tick mined, or what is left in a deposit.
class Minerals:
	extends RefCounted

	var gold := 0.0
	var aether := 0.0

	func _init(gold_amount := 0.0, aether_amount := 0.0) -> void:
		gold = gold_amount
		aether = aether_amount


func _init(
	run_settings: Settings, map: MapData, run_buildings: Buildings, run_routing: Routing
) -> void:
	_settings = run_settings
	_map = map
	_buildings = run_buildings
	_routing = run_routing
	_left.append(1.0 if _total(map.base_deposit) > 0 else 0.0)
	for deposit in map.deposits:
		_left.append(1.0 if _total(deposit) > 0 else 0.0)


## Sets the pace, from this tick's mining on; an error once every miner is dry.
func set_pace(new_pace: Pace) -> String:
	if all_dry():
		return "every deposit is dry"
	pace = new_pace
	return ""


## A rig was built: it mines the deposit under it, switched on.
func add_rig(rig: Buildings.Building) -> void:
	_rig_deposits[rig.id] = _map.deposits.find(_map.deposit_at(rig.origin))
	_switches[rig.id] = true
	_reported_running[rig.id] = is_running(rig.id)
	_changed.append(rig.id)


## Switches the rig with id [param id] on or off; an error when it isn't a rig.
func set_switch(id: int, on: bool) -> String:
	_forget_destroyed()
	if not _switches.has(id):
		return NOT_A_RIG
	_switches[id] = on
	return ""


## Step 2: mines each mining miner's share of its deposit, capped at what is left.
func step() -> Minerals:
	_forget_destroyed()
	var mined := Minerals.new()
	if is_mining(BASE):
		_mine(BASE, 0, _map.base_deposit, 1.0, mined)
	var rate: float = _settings.value("rigs", "rate")
	for id in _rig_deposits:
		if is_mining(id):
			var deposit_index := _rig_deposits[id]
			_mine(id, deposit_index + 1, _map.deposits[deposit_index], rate, mined)
	return mined


## Whether the miner mines this tick: the pace is above Off and it isn't dry, and a rig is
## running and not under repair.
func is_mining(id: int) -> bool:
	if pace == Pace.OFF or is_dry(id):
		return false
	return id == BASE or (is_running(id) and not _buildings.under_repair.has(id))


## Whether the rig with id [param id] is switched on and powered. The base always runs.
func is_running(id: int) -> bool:
	if id == BASE:
		return true
	var rig := _buildings.building(id)
	return rig != null and _switches.get(id, false) and rig.powered


## Whether the fields lead enemies to the miner: the base, and every running rig.
func is_target(id: int) -> bool:
	return is_running(id)


## Whether the rig with id [param id] is switched on.
func is_switched_on(id: int) -> bool:
	return _switches.get(id, false)


## Whether nothing is left in the miner's deposit. A dry miner stays dry.
func is_dry(id: int) -> bool:
	return _left[_slot(id)] == 0.0


## Whether no miner has anything left to mine: the base is dry and no running rig has anything
## left. The pace is then locked.
func all_dry() -> bool:
	if not is_dry(BASE):
		return false
	for id in _rig_deposits:
		if is_running(id) and not is_dry(id):
			return false
	return true


## How many rigs mine this tick.
func mining_rigs() -> int:
	var count := 0
	for id in _rig_deposits:
		if is_mining(id):
			count += 1
	return count


## Every rig standing, by building id, in build order.
func rigs() -> PackedInt32Array:
	_forget_destroyed()
	return PackedInt32Array(_rig_deposits.keys())


## What is left in the miner's deposit, by kind.
func remaining(id: int) -> Minerals:
	var deposit := _deposit_of(id)
	var left := _left[_slot(id)]
	return Minerals.new(left * deposit.gold, left * deposit.aether)


## The gold a second at the current pace across every mining miner, for the HUD.
func gold_rate() -> float:
	var per_second := _minerals_per_tick() * Simulation.TICKS_PER_SECOND
	var rate := 0.0
	if is_mining(BASE):
		rate += per_second * _gold_share(_map.base_deposit)
	var rig_rate: float = _settings.value("rigs", "rate")
	for id in _rig_deposits:
		if is_mining(id):
			rate += per_second * rig_rate * _gold_share(_map.deposits[_rig_deposits[id]])
	return rate


## The cells of every target miner, each with the id of the miner it belongs to.
func target_seeds() -> Dictionary[Vector2i, int]:
	_forget_destroyed()
	var seeds: Dictionary[Vector2i, int] = {}
	for cell in _map.base_cells():
		seeds[cell] = BASE
	for id in _rig_deposits:
		if is_target(id):
			for cell in _buildings.building(id).footprint:
				seeds[cell] = id
	return seeds


## Whether the set of target miners changed since the last call: a rig built, destroyed,
## switched, or losing or gaining power.
func take_seed_change() -> bool:
	_forget_destroyed()
	var targets := PackedInt32Array([BASE])
	for id in _rig_deposits:
		if is_target(id):
			targets.append(id)
	if targets == _seeded:
		return false
	_seeded = targets
	return true


## The miner whose cells the sensible route from [param cell] ends at, or [constant NONE] when
## it reaches none.
func target_of(cell: Vector2i) -> int:
	var parents := _routing.parents(Routing.Route.SENSIBLE)
	var index := _map.index_of(cell)
	for _step in parents.size():
		var next := parents[index]
		if next < 0:
			break
		index = next
	return _routing.seed_at(_map.cell_of(index))


## The miners that were built, switched, powered or unpowered, ran dry or were destroyed since
## the last call.
func take_changed() -> PackedInt32Array:
	_forget_destroyed()
	for id in _rig_deposits:
		var running := is_running(id)
		if running != _reported_running[id]:
			_reported_running[id] = running
			_changed.append(id)
	var changed := _changed
	_changed = PackedInt32Array()
	return changed


## The pace's share of [code]mining.base_rate[/code]: 0 at Off.
func income(of_pace: Pace) -> float:
	match of_pace:
		Pace.LOW:
			return _settings.mining_income_low
		Pace.MEDIUM:
			return _settings.mining_income_medium
		Pace.HIGH:
			return _settings.mining_income_high
	return 0.0


# Mines one tick's share of the deposit in [param slot] for the miner [param id] at
# [param factor] of the base's rate, adding it to [param mined].
func _mine(id: int, slot: int, deposit: MapData.Deposit, factor: float, mined: Minerals) -> void:
	var share := minf(_minerals_per_tick() * factor / _total(deposit), _left[slot])
	_left[slot] -= share
	if _left[slot] <= DRY_SHARE:
		# The last tick takes whatever float error left, so the deposit is mined out exactly.
		share += _left[slot]
		_left[slot] = 0.0
		_changed.append(id)
	mined.gold += share * deposit.gold
	mined.aether += share * deposit.aether


# Drops the rigs whose buildings were destroyed, reporting each.
func _forget_destroyed() -> void:
	for id: int in _rig_deposits.keys():
		if _buildings.building(id) == null:
			_rig_deposits.erase(id)
			_switches.erase(id)
			_reported_running.erase(id)
			_changed.append(id)


func _slot(id: int) -> int:
	if id == BASE:
		return 0
	assert(_rig_deposits.has(id), "unknown miner %d" % id)
	return _rig_deposits[id] + 1


func _deposit_of(id: int) -> MapData.Deposit:
	return _map.base_deposit if id == BASE else _map.deposits[_rig_deposits[id]]


func _minerals_per_tick() -> float:
	return _settings.mining_base_rate * income(pace) / Simulation.TICKS_PER_SECOND


static func _total(deposit: MapData.Deposit) -> int:
	return deposit.gold + deposit.aether


static func _gold_share(deposit: MapData.Deposit) -> float:
	return float(deposit.gold) / _total(deposit)
