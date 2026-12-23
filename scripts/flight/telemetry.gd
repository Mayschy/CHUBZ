extends RefCounted
## Frame snapshot shared by flight displays. Only RocketBody and Launch write it.
## SI units, absolute planet position for radial and interpolated rotation for pose.

var electric:RefCounted
var nitrogen := -1.0      # R-4 blocks, 0..1; -1 without any
var velocity: Vector3
var speed: float
var radial: Vector3
var up: Vector3
var pose: Basis
var basis: Basis
var spin: float
var altitude_asl: float
var altitude_agl: float
var air_top: float

var active_engines: int
var fuel: float
var capacity: float
var mass: float
var thrust: float
var throttle: float
var load_g: float
var delta_v: float
var stabilization: bool
var orbit: Dictionary

var has_shield: bool
var shield_left: float
var warning: String
var chute_state: String
var status: String
var heat: float
var heat_load: float
var flux: float
var inflation: float

var on_ground: bool
var afloat: bool
var broken: bool
var launched: bool
var finished: bool
var success: bool
var landings: int
var duration: float
var ceiling: float
var peak: float

var outside: bool
var exit_state: Array
var holding: bool
var hold_fraction: float
var flash: float
var near_hatch: bool
var map_visible: bool
var menu_open: bool
