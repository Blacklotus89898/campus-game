class_name NetChat
extends Node
## Text chat: the host cleans, limits and passes it on. A child of NetSession named "Chat", made in
## NetSession._init on every peer so its RPC paths always exist.

var net: NetSession

func request_chat(text: String, team_only := false) -> void:
	if multiplayer.is_server():
		host_chat(1, text, team_only)
	elif net.is_online():
		_rpc_chat_send.rpc_id(1, text, team_only)
	else:
		var clean := Chat.clean(text)
		if clean != "":
			apply_chat(multiplayer.get_unique_id(), clean, false)

@rpc("any_peer", "reliable")
func _rpc_chat_send(text: String, team_only: bool) -> void:
	if multiplayer.is_server():
		host_chat(multiplayer.get_remote_sender_id(), text, team_only)

# Host: clean, limit, then pass on (team chat only to the sender's team in Strike).
func host_chat(sender: int, text: String, team_only := false, at := NetSession.now()) -> bool:
	if sender != 1 and not net.ready_peers.has(sender):
		return false
	var clean := Chat.clean(text)
	if clean == "" or not net.chat_gate.try_send(sender, at):
		return false
	var team := team_only and net.strike_mode and net.strike.teams.has(sender)
	for id in net.ready_peers:
		if team and net.strike.teams.get(id, -1) != net.strike.teams[sender]:
			continue
		_rpc_chat.rpc_id(id, sender, clean, team)
	if not team or net.strike.teams.get(1, -1) == net.strike.teams[sender]:
		apply_chat(sender, clean, team)
	return true

@rpc("authority", "reliable")
func _rpc_chat(sender: int, text: String, team: bool) -> void:
	apply_chat(sender, text, team)

func apply_chat(sender: int, text: String, team: bool) -> void:
	var who: String = net.names.get(sender, net.local_name if sender == multiplayer.get_unique_id() else "?")
	net.game.add_chat(("[TEAM] " if team else "") + who + ": " + text)
