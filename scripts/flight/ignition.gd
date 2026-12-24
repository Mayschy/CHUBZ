extends Node
## v0.0.40: a launch takes a moment. The engines spool up on the held rocket, smoke rolls over
## the pad, the siren howls, and whoever is still outside can run. Then the clamps let go.
## The host counts; guests see the plumes (engine power travels anyway) and hear the news.

const SECONDS := 3.0
const IDLE := .42             # share of the full plume just before lift-off

var flight
var left := 0.0
var go := Callable()
var deferring := false        # flight._ignite() called now only starts the count
var shake := 0.0              # 0..1, what the cameras do with it is theirs
var shown := false            # smoke and noise on this machine
var again := 0.0
var puff: Node3D


func running() -> bool:
	return left>0.


## Counts down and calls `after`. Launched already, or counting: nothing to wait for.
func begin(after: Callable) -> void:
	if running() or flight.launched: return
	left = SECONDS
	go = after
	flight.jobs.news("spool",[true])


func cancel() -> void:
	if not running(): return
	left = 0.
	go = Callable()
	for row in flight.rocket.stack.entries: row.power = 0.
	flight.jobs.news("spool",[false])


## Every machine.
func show(on: bool) -> void:
	shown = on
	again = 0.
	if is_instance_valid(puff):
		var old := puff
		old.steam.emitting = false
		get_tree().create_timer(4,false).timeout.connect(old.queue_free)
		puff = null
	if on and not flight.launched:
		puff = preload("res://scripts/flight/exhaust.gd").new()
		flight.add_child(puff)
		puff.steam.global_position = flight.rocket.global_position
		puff.steam.emitting = true


func _physics_process(dt: float) -> void:
	if not running(): return
	if flight.rocket.broken or flight.launched:
		cancel()
		return
	left -= dt
	var power := IDLE*smoothstep(0.,SECONDS*.8,SECONDS-left)
	for i in flight.rocket.stack.entries.size():
		var row: Dictionary = flight.rocket.stack.entries[i]
		if row.stage==0 and flight.rocket.stack.parts[i].thrust>0: row.power = power*(.85+.15*sin(left*31.+i))
	if left>0.: return
	left = 0.
	var after := go
	go = Callable()
	after.call()
	flight.jobs.news("spool",[false])
	if not flight.launched:       # nobody at the controls any more
		for row in flight.rocket.stack.entries: row.power = 0.


func _process(dt: float) -> void:
	shake = move_toward(shake,1. if shown else 0.,dt/(SECONDS if shown else 1.2))
	if not shown: return
	if flight.launched:
		shown = false
		show(false)
		return
	again -= dt
	if again<=0.:
		again = 1.15
		if Navigation.sound: Navigation.sound.alarm(true)
