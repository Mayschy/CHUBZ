extends Node
## First scene of the game. The engine splash (assets/brand/splash.png) is black, so
## the boot reel appears at once and the main menu loads in the background.
## Tests, the benchmark and auto host/join skip the reel and open the menu as before.

const QUICK := ["--verify-return", "--visual-test", "--bench", "--bench-client", "--host", "--join"]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var quick := DisplayServer.get_name() == "headless" or QUICK.any(func(flag): return flag in args)
	if quick:
		get_tree().change_scene_to_file.call_deferred(Navigation.MENU)
	else:
		Navigation.open(Navigation.MENU, true)
