extends GutTest
## Клиент этапа 4: предсказание движения со сверкой по снимку, интерполяция чужих игроков, пинг.

var c: NetClient


func before_each() -> void:
	c = NetClient.new()
	c.configure(JsonData.load_dict(NetProtocol.CONFIG_PATH), JsonData.load_dict(PlayerController.CONFIG_PATH), null, 640.0)
	c.begin("0123456789abcdef")
	c.handle_packet(NetProtocol.welcome(1, 1337, 0, Vector3.ZERO), 0.0)


func _snap(tick: int, ack: int, pos: Vector3, ids: PackedInt32Array = PackedInt32Array(), ps: PackedVector3Array = PackedVector3Array(), now: float = 0.0) -> void:
	var ys: PackedFloat32Array = PackedFloat32Array()
	ys.resize(ids.size())
	c.handle_packet(NetProtocol.snapshot(tick, ack, pos, Vector3.ONE, false, ids, ps, ys), now)


func test_hello_is_sent_and_welcome_goes_online() -> void:
	assert_eq(int(NetProtocol.decode(c.outbox[0][0])["t"]), NetProtocol.Msg.HELLO)
	assert_true(c.online)


func test_prediction_matches_server_without_error() -> void:
	var server: NetMovement = NetMovement.new()
	server.configure(JsonData.load_dict(PlayerController.CONFIG_PATH), null, 640.0)
	var sp: Vector3 = Vector3.ZERO
	for i: int in 10:
		c.send_input(Vector2(0.0, -1.0), 0.7, 0.0, NetProtocol.FLAG_RUN)
	# Сервер успел применить 6 вводов из 10.
	for i: int in 6:
		var m: Dictionary = NetProtocol.decode(c.outbox[i + 1][0])
		sp = server.step(sp, m["move"], float(m["yaw"]), int(m["flags"]), c.dt)
	var before: Vector3 = c.predicted
	_snap(6, 6, sp)
	assert_eq(c.pending.size(), 4, "неподтверждённые вводы остались для повтора")
	assert_almost_eq(c.last_error, 0.0, 0.001, "предсказание совпало с сервером")
	assert_almost_eq(c.predicted.distance_to(before), 0.0, 0.001)
	assert_almost_eq(before.length(), 6.5 * 0.05 * 10.0, 0.01, "10 вводов бега по 0,05 с")


func test_server_correction_snaps_prediction() -> void:
	for i: int in 4:
		c.send_input(Vector2(1.0, 0.0), 0.0, 0.0, 0)
	_snap(4, 2, Vector3(30.0, 0.0, 0.0))
	assert_gt(c.last_error, 1.5)
	assert_almost_eq(c.predicted.x, 30.0 + 2.0 * 4.0 * 0.05, 0.01, "серверная позиция + повтор двух вводов")


func test_remote_players_are_interpolated() -> void:
	_snap(10, 0, Vector3.ZERO, PackedInt32Array([5]), PackedVector3Array([Vector3(0, 0, 0)]), 1000.0)
	_snap(12, 0, Vector3.ZERO, PackedInt32Array([5]), PackedVector3Array([Vector3(2, 0, 0)]), 1100.0)
	var mid: Vector4 = c.remote_pose(5, 550.0)
	assert_almost_eq(mid.x, 1.0, 0.05, "между тиками 10 (500 мс) и 12 (600 мс)")
	assert_true(is_nan(c.remote_pose(99, 550.0).x), "неизвестного игрока нет")
	_snap(40, 0, Vector3.ZERO, PackedInt32Array(), PackedVector3Array(), 2500.0)
	assert_false(c.remotes.has(5), "пропавший из снимков игрок убран через 1 с")


func test_old_snapshot_is_ignored_and_ping_measured() -> void:
	_snap(10, 0, Vector3(5, 0, 0))
	_snap(9, 0, Vector3(50, 0, 0))
	assert_eq(c.server_pos, Vector3(5, 0, 0), "старый снимок пришёл позже — пропущен")
	c.handle_packet(NetProtocol.pong(1000), 1045.0)
	assert_almost_eq(c.rtt_ms, 45.0, 0.01)
