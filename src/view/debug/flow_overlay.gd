class_name FlowOverlay
extends Node2D

const ROUTE_COLOURS: Array[Color] = [Color(0.35, 0.85, 1.0), Color(1.0, 0.6, 0.2)]
const HEAT_NEAR := Color(1.0, 0.25, 0.2, 0.45)
const HEAT_FAR := Color(0.2, 0.3, 1.0, 0.45)
const ARROW_LENGTH := 0.35
const ARROW_HEAD := 0.12
## The flow targets' tints: the base's, then each other miner's in turn by its order among the
## seeds.
const BASE_TINT := Color(0.3, 0.55, 1.0, 0.35)
const MINER_TINTS: Array[Color] = [
	Color(1.0, 0.75, 0.2, 0.35),
	Color(0.85, 0.35, 1.0, 0.35),
	Color(0.3, 1.0, 0.5, 0.35),
	Color(1.0, 0.35, 0.3, 0.35),
]

# A cell's target before it is worked out, and while its chain is being walked.
const UNKNOWN := -100
const WALKING := -101

var _routing: Routing
var _map: MapData
var _arrows: Array[bool] = [false, false]
var _heatmaps: Array[bool] = [false, false]
var _targets := false


func setup(routing: Routing, map: MapData) -> void:
	_routing = routing
	_map = map
	queue_redraw()


func show_arrows(shown: bool, route: Routing.Route) -> void:
	_arrows[route] = shown
	queue_redraw()


func show_heatmap(shown: bool, route: Routing.Route) -> void:
	_heatmaps[route] = shown
	queue_redraw()


## Tints each cell by the miner its sensible route ends at, so the nearest-wins split shows.
func show_targets(shown: bool) -> void:
	_targets = shown
	queue_redraw()


func _draw() -> void:
	if _routing == null:
		return
	if _targets:
		_draw_targets()
	for route: Routing.Route in Routing.Route.values():
		if _heatmaps[route]:
			_draw_heatmap(route)
	for route: Routing.Route in Routing.Route.values():
		if _arrows[route]:
			_draw_arrows(route)


func _draw_heatmap(route: Routing.Route) -> void:
	var furthest := 0.0
	for y in _map.height:
		for x in _map.width:
			var value := _routing.value(route, Vector2i(x, y))
			if value != Routing.UNREACHABLE:
				furthest = maxf(furthest, value)
	if furthest == 0.0:
		return
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for y in _map.height:
		for x in _map.width:
			var cell := Vector2i(x, y)
			var value := _routing.value(route, cell)
			if value == Routing.UNREACHABLE:
				continue
			var first := points.size()
			var corner := Vector2(cell)
			var colour := HEAT_NEAR.lerp(HEAT_FAR, value / furthest)
			for offset: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
				points.append(GridTransform.grid_to_world(corner + offset))
				colours.append(colour)
			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, points, colours)


func _draw_targets() -> void:
	var targets := _cell_targets()
	var tints: Dictionary[int, Color] = {Miners.BASE: BASE_TINT}
	for id: int in _routing.seeds.values():
		if not tints.has(id):
			tints[id] = MINER_TINTS[(tints.size() - 1) % MINER_TINTS.size()]
	var points := PackedVector2Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for index in targets.size():
		if not tints.has(targets[index]):
			continue
		var first := points.size()
		var corner := Vector2(_map.cell_of(index))
		for offset: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			points.append(GridTransform.grid_to_world(corner + offset))
			colours.append(tints[targets[index]])
		indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
	if not points.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, points, colours)


# The miner each cell's sensible route ends at, by cell index, or Routing.NO_SEED: each chain of
# parents is walked once, and every cell on it takes its end's miner.
func _cell_targets() -> PackedInt32Array:
	var parents := _routing.parents(Routing.Route.SENSIBLE)
	var targets := PackedInt32Array()
	targets.resize(parents.size())
	targets.fill(UNKNOWN)
	var chain := PackedInt32Array()
	for start in parents.size():
		var index := start
		chain.clear()
		while targets[index] == UNKNOWN and parents[index] >= 0:
			chain.append(index)
			targets[index] = WALKING
			index = parents[index]
		var target := targets[index]
		if target == UNKNOWN or target == WALKING:
			target = _routing.seed_at(_map.cell_of(index))
			targets[index] = target
		for cell in chain:
			targets[cell] = target
	return targets


func _draw_arrows(route: Routing.Route) -> void:
	var segments := PackedVector2Array()
	for y in _map.height:
		for x in _map.width:
			var cell := Vector2i(x, y)
			var direction := _routing.direction(route, cell)
			if direction == Vector2.ZERO:
				continue
			var centre := Vector2(cell) + Vector2(0.5, 0.5)
			var back := centre + direction * (ARROW_LENGTH - ARROW_HEAD)
			var side := direction.orthogonal() * ARROW_HEAD
			var tail := GridTransform.grid_to_world(centre - direction * ARROW_LENGTH)
			var tip := GridTransform.grid_to_world(centre + direction * ARROW_LENGTH)
			var left := GridTransform.grid_to_world(back + side)
			var right := GridTransform.grid_to_world(back - side)
			segments.append_array([tail, tip, tip, left, tip, right])
	draw_multiline(segments, ROUTE_COLOURS[route])
