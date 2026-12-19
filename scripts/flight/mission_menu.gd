extends CanvasLayer
## Mission record. Until v0.0.21 a tab ("MISSION  SAFE LANDING  [Tab]") came up
## after the first touchdown, a splashdown or a crash and unfolded into a card
## with the result and the ways home. v22 (owner): the plate is gone. The ways
## home live in the pause menu (Esc) and the CONTROLS panel (F4), for the host
## and Solo only; guests follow the host. This node only keeps the outcome for
## the HUD, the net layer and tests; it never shows anything.

signal relaunch_requested

const Telemetry = preload("res://scripts/flight/telemetry.gd")
var telemetry: Telemetry
var outcome: String = ""
## Kept for callers that hide their prompts while the old card was open: never true now.
var open: bool = false


func _ready() -> void:
	layer = 6
	set_meta("keep_outside",true)
	visible = false


func report(text: String) -> void:
	outcome = text


func refresh() -> void:
	pass


## The old Tab toggle; nothing to unfold any more.
func toggle() -> void:
	pass
