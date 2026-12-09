class_name NetEndpoint
extends RefCounted
## Транспорт этапа 4: встроенный High-Level Multiplayer Godot (SceneMultiplayer поверх ENetMultiplayerPeer),
## но вместо RPC по путям узлов — сырые байты NetProtocol через send_bytes / peer_packet. Так один процесс
## может держать несколько соединений (боты нагрузочного теста), а размер каждого сообщения под контролем.
## Опрашивается вручную: poll() раз в кадр.

signal packet(peer: int, bytes: PackedByteArray)
signal peer_joined(peer: int)
signal peer_left(peer: int)
signal connected
signal connection_failed
signal disconnected

var mp: SceneMultiplayer = SceneMultiplayer.new()
var enet: ENetMultiplayerPeer
## Полезная нагрузка (байты сообщений NetProtocol) — для замеров трафика.
var payload_out: int = 0
var payload_in: int = 0
## Байты на проводе по статистике ENet (с заголовками ENet/SceneMultiplayer, без UDP/IP).
var wire_out: int = 0
var wire_in: int = 0


func _init() -> void:
	# Корень нужен SceneMultiplayer для опроса; RPC и синхронизаторы узлов здесь не используются.
	mp.root_path = ^"/root"
	# Клиентам не нужны сведения о других соединениях: всё, что они видят, — в снимках сервера.
	mp.server_relay = false
	mp.peer_packet.connect(_on_packet)
	# Методы, не лямбды: лямбда с self дала бы цикл ссылок RefCounted.
	mp.peer_connected.connect(_on_joined)
	mp.peer_disconnected.connect(_on_left)
	mp.connected_to_server.connect(_on_connected)
	mp.connection_failed.connect(_on_failed)
	mp.server_disconnected.connect(_on_disconnected)


func host(port: int, max_clients: int) -> Error:
	close()
	enet = ENetMultiplayerPeer.new()
	var err: Error = enet.create_server(port, max_clients)
	if err != OK:
		enet = null
		return err
	mp.multiplayer_peer = enet
	return OK


func join(address: String, port: int) -> Error:
	close()
	enet = ENetMultiplayerPeer.new()
	var err: Error = enet.create_client(address, port)
	if err != OK:
		enet = null
		return err
	mp.multiplayer_peer = enet
	return OK


func is_open() -> bool:
	return enet != null


func poll() -> void:
	if enet == null:
		return
	mp.poll()
	if enet != null and enet.host != null:
		wire_out += int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
		wire_in += int(enet.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))


## peer: 1 — сервер (у клиента), 0 — все. reliable=false — ненадёжно-упорядоченно (снимки, ввод).
func send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	if enet == null:
		return
	var mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
	if mp.send_bytes(bytes, peer, mode, 0) == OK:
		payload_out += bytes.size()


func kick(peer: int) -> void:
	if enet != null:
		enet.disconnect_peer(peer)


func close() -> void:
	if enet == null:
		return
	mp.multiplayer_peer = null
	enet.close()
	enet = null


func _on_packet(id: int, bytes: PackedByteArray) -> void:
	payload_in += bytes.size()
	packet.emit(id, bytes)


func _on_joined(id: int) -> void:
	peer_joined.emit(id)


func _on_left(id: int) -> void:
	peer_left.emit(id)


func _on_connected() -> void:
	connected.emit()


func _on_failed() -> void:
	connection_failed.emit()


func _on_disconnected() -> void:
	disconnected.emit()
