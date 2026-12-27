extends Node
## v0.0.26 streamed music. Seamless OGG loops (assets/music) replace the
## procedural score in space, over and inside the polar storm and on snow.
## Elsewhere (hall, lower atmosphere, other biomes) the procedural score plays.
## v0.0.26.1: within 15 km of Polar Cap Station (the blizzard) "blizzard" replaces "winter".
const TRACKS := {
	"forest": "res://assets/music/forest.ogg",
	"embers": "res://assets/music/embers.ogg",
	"vent": "res://assets/music/vent.ogg",
	"liftoff": "res://assets/music/liftoff.ogg",
	"ascent": "res://assets/music/ascent.ogg",
	"deep_major": "res://assets/music/deep_major.ogg",
	"deep_echo": "res://assets/music/deep_echo.ogg",
	"kryos_orbit": "res://assets/music/kryos_orbit.ogg",
	"kryos_ice": "res://assets/music/kryos_ice.ogg",
	"desert": "res://assets/music/desert.ogg",
	"desert_night": "res://assets/music/desert_night.ogg",
	"sandstorm": "res://assets/music/sandstorm.ogg",
	"wreck": "res://assets/music/wreck.ogg",
	"space_calm": "res://assets/music/space_calm.ogg",
	"space_drift": "res://assets/music/space_drift.ogg",
	"storm_orbit": "res://assets/music/storm_orbit.ogg",
	"winter": "res://assets/music/winter.ogg",
	"blizzard": "res://assets/music/blizzard.ogg",
}
## Space rotation: Calm twice, then Drift once, repeat. v0.0.26.2: no silence
## between them, a long crossfade instead (a number of loops for a track,
## seconds for a silence "" if one is ever wanted again).
const DEEP_PLAN := [["deep_major", 1], ["deep_echo", 1]]
const SPACE_PLAN := [["space_calm", 2], ["space_drift", 1]]
## v0.0.26.2: all music 25 % quieter (owner: "30-20 % тише").
const MUSIC_TRIM := .75
const STREAM_GAIN := 2.6*MUSIC_TRIM   # files sit at -20 LUFS
const WORLD := .5            # v0.0.44.6: half as loud in the world; the hall has the procedural score
const FADE_IN := 9.0         # seconds from silence to full: zone changes crossfade
const FADE_OUT := 7.0        # (the old track fades out while the new one fades in)
const FADE_LIFTOFF := 2.0    # both, when the engine starts the launch track
## Space rotation hands over this many seconds before a track's planned end,
## so the crossfade finishes as the last loop does.
const HANDOVER := 8.0
## A new zone must hold this long before the music follows it, so hovering at
## 70 km or skimming the storm edge does not flip tracks back and forth.
const ZONE_HOLD := 2.5

var volume := 22.0             # music setting, per cent
var hurry := false             # the engine just started: no waiting, short fades
var muted := AudioServer.get_driver_name()=="Dummy"
var deck: Dictionary = {}       # track id -> AudioStreamPlayer (created on first use)
var deck_gain: Dictionary = {}  # track id -> 0..1 fade
var launch_count:=0
var zone: String = ""           # "", "space", "storm_orbit", "winter"
var track: String = ""          # the track fading in now ("" = silence)
var pending: String = ""        # zone waiting out ZONE_HOLD
var pending_time: float = 0.0
var plan_step: int = 0
var plan_left: float = 0.0


func play(area: String, dt: float) -> void:
	if area==zone:
		pending = zone
	else:
		if area!=pending:
			pending = area
			pending_time = 0
		pending_time += dt
	if area!=zone and (pending_time>=ZONE_HOLD or area=="ascent" and hurry):
		zone = area
		plan_step = 0
		plan_left = 0
		track = ""
		if area not in ["space","deep"]:
			cue(("liftoff" if launch_count%2==0 else "ascent") if area=="ascent" else area)
			if area=="ascent": launch_count+=1
	if zone in ["space","deep"]:
		plan_left -= dt
		if plan_left<=0:
			var plan := DEEP_PLAN if zone=="deep" else SPACE_PLAN
			var step: Array = plan[plan_step%plan.size()]
			plan_step += 1
			if step[0]=="":
				cue("")
				plan_left = step[1]
			else:
				cue(step[0])
				plan_left = deck[step[0]].stream.get_length()*step[1]-HANDOVER
	for id in deck:
		var target := 1.0 if id==track else 0.0
		var rate := 1.0/(FADE_LIFTOFF if hurry else FADE_IN if target>0 else FADE_OUT)
		deck_gain[id] = move_toward(deck_gain[id],target,rate*dt)
		var player: AudioStreamPlayer = deck[id]
		player.volume_linear = deck_gain[id]*volume*.01*STREAM_GAIN*WORLD
		if deck_gain[id]<=0 and player.playing:
			player.stop()


## Fade to a track from its start (or to silence with ""). A track already
## sounding keeps its place instead of restarting.
func cue(id: String) -> void:
	track = id
	if id=="":
		return
	if not deck.has(id):
		var player := AudioStreamPlayer.new()
		var stream: AudioStream = load(TRACKS[id])
		if stream is AudioStreamOggVorbis:
			stream.loop = true
		player.stream = stream
		player.name = "music_"+id
		add_child(player)
		deck[id] = player
		deck_gain[id] = 0.0
	if not deck[id].playing and not muted:
		deck[id].play()


func set_volume(value: float) -> void:
	volume = value
	for id in deck:
		deck[id].volume_linear = deck_gain[id]*volume*.01*STREAM_GAIN*WORLD
