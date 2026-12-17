extends Node
## Test helper for check_net.gd. Lives at /root/NetProbe in every process:
## the host sends commands, a client runs them and replies with a result.

var replies: Dictionary = {}


@rpc("authority", "reliable")
func run(command: String, args: Array) -> void:
	var result = get_tree().call("client_command", command, args)
	rpc_id(1, "reply", command, result)


@rpc("any_peer", "reliable")
func reply(command: String, result) -> void:
	replies["%d:%s" % [multiplayer.get_remote_sender_id(), command]] = result
