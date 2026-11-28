class_name TargetRings
extends Node2D

## A pulsing red ring round each miner the coming or open wave is heading for, from the
## simulation's wave_targets, with "enemies heading here" over it.

const COLOUR := Color(1.0, 0.25, 0.2)
const LABEL := "enemies heading here"
const FONT_SIZE := 14
const PULSE_SECONDS := 1.2
# Cells beyond the miner's footprint's half-diagonal the ring is drawn at, at its widest.
const REACH := 1.0
const WIDTH := 3.0

var _simulation: Simulation
var _targets := PackedInt32Array()


func setup(simulation: Simulation) -> void:
	_simulation = simulation
	_targets = PackedInt32Array()
	simulation.wave_targets.connect(_show_targets)
	queue_redraw()


func _show_targets(miner_ids: PackedInt32Array) -> void:
	_targets = miner_ids
	queue_redraw()


func _process(_delta: float) -> void:
	if not _targets.is_empty():
		queue_redraw()


func _draw() -> void:
	if _simulation == null:
		return
	var phase := fmod(Time.get_ticks_msec() / 1000.0, PULSE_SECONDS) / PULSE_SECONDS
	var pulse := 0.5 + 0.5 * sin(phase * TAU)
	var font := ThemeDB.fallback_font
	for id in _targets:
		var area := _simulation.perches.area_of(id)
		if not area.has_area():
			continue
		var centre := Vector2(area.position) + Vector2(area.size) / 2.0
		var radius := Vector2(area.size).length() / 2.0 + REACH * (0.6 + 0.4 * pulse)
		var colour := Color(COLOUR, 0.45 + 0.5 * pulse)
		draw_polyline(GridTransform.circle(centre, radius), colour, WIDTH, true)
		var top := GridTransform.grid_to_world(centre - Vector2(radius, radius) * 0.75)
		var width := font.get_string_size(LABEL, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		var at := top - Vector2(width / 2.0, 0)
		draw_string_outline(
			font, at, LABEL, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color.BLACK
		)
		draw_string(font, at, LABEL, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, COLOUR)
