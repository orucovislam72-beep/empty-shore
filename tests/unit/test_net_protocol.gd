extends GutTest
## Сетевые сообщения этапа 4: размеры, кодирование туда-обратно, защита от испорченных байт.


func test_input_is_compact_and_roundtrips() -> void:
	var b: PackedByteArray = NetProtocol.input(65535, Vector2(0.5, -0.5), 1.25, -0.4, NetProtocol.FLAG_RUN)
	assert_eq(b.size(), 10, "ввод: 10 байт с типом")
	var m: Dictionary = NetProtocol.decode(b)
	assert_eq(int(m["t"]), NetProtocol.Msg.INPUT)
	assert_eq(int(m["seq"]), 65535)
	assert_almost_eq((m["move"] as Vector2).x, 0.5, 0.01)
	assert_almost_eq((m["move"] as Vector2).y, -0.5, 0.01)
	assert_almost_eq(float(m["yaw"]), 1.25, 0.001)
	assert_almost_eq(float(m["pitch"]), -0.4, 0.001)
	assert_eq(int(m["flags"]), NetProtocol.FLAG_RUN)


func test_input_move_is_clamped() -> void:
	var m: Dictionary = NetProtocol.decode(NetProtocol.input(1, Vector2(10.0, 10.0), 0.0, 0.0, 0))
	assert_true((m["move"] as Vector2).length() <= 1.001, "стик не длиннее 1 — скорость не накрутить")


func test_hello_welcome_reject() -> void:
	var h: Dictionary = NetProtocol.decode(NetProtocol.hello("0123456789abcdef"))
	assert_eq(int(h["version"]), NetProtocol.VERSION)
	assert_eq(String(h["guest"]), "0123456789abcdef")
	var w: Dictionary = NetProtocol.decode(NetProtocol.welcome(7, 1337, 99, Vector3(1.5, 2.0, -3.25)))
	assert_eq(int(w["num"]), 7)
	assert_eq(int(w["seed"]), 1337)
	assert_eq(int(w["tick"]), 99)
	assert_eq(w["pos"], Vector3(1.5, 2.0, -3.25))
	var r: Dictionary = NetProtocol.decode(NetProtocol.reject(NetProtocol.Reject.VERSION))
	assert_eq(int(r["reason"]), NetProtocol.Reject.VERSION)


func test_actions_roundtrip() -> void:
	var c: Dictionary = NetProtocol.decode(NetProtocol.action(5, NetProtocol.Act.CRAFT, 0.3, 0.1, 0, "stone_hatchet"))
	assert_eq(int(c["act"]), NetProtocol.Act.CRAFT)
	assert_eq(String(c["text"]), "stone_hatchet")
	var s: Dictionary = NetProtocol.decode(NetProtocol.action(6, NetProtocol.Act.SELECT_SLOT, 0.0, 0.0, 4))
	assert_eq(int(s["arg"]), 4)
	var key: Vector4i = Vector4i(-12, 30, -2, 3)
	var bb: PackedByteArray = NetProtocol.action(7, NetProtocol.Act.BUILD_PLACE, 2.0, 0.2, 0, "", {"type": 1, "mat": 2, "key": key, "rot": 3})
	assert_eq(bb.size(), 18, "постройка: 18 байт")
	var b: Dictionary = NetProtocol.decode(bb)
	assert_eq((b["build"] as Dictionary)["key"], key)
	assert_eq(int((b["build"] as Dictionary)["rot"]), 3)
	var rs: Dictionary = NetProtocol.decode(NetProtocol.action(8, NetProtocol.Act.RESPAWN, 0.0, 0.0, -1))
	assert_eq(int(rs["arg"]), -1)


func test_snapshot_entities_are_9_bytes() -> void:
	var ids: PackedInt32Array = PackedInt32Array([3, 9])
	var ps: PackedVector3Array = PackedVector3Array([Vector3(-600.0, 12.3, 512.5), Vector3(0.05, 0.0, -0.1)])
	var ys: PackedFloat32Array = PackedFloat32Array([0.0, 3.0])
	var one: PackedByteArray = NetProtocol.snapshot(10, 4, Vector3.ONE, Vector3(1, 0.5, 0.25), false, ids.slice(0, 1), ps.slice(0, 1), ys.slice(0, 1))
	var two: PackedByteArray = NetProtocol.snapshot(10, 4, Vector3.ONE, Vector3(1, 0.5, 0.25), false, ids, ps, ys)
	assert_eq(two.size() - one.size(), 9)
	var m: Dictionary = NetProtocol.decode(two)
	assert_eq(int(m["ack"]), 4)
	assert_eq((m["ids"] as PackedInt32Array)[1], 9)
	assert_almost_eq((m["positions"] as PackedVector3Array)[0].x, -600.0, 0.05)
	assert_almost_eq((m["positions"] as PackedVector3Array)[0].z, 512.5, 0.05)
	assert_almost_eq((m["yaws"] as PackedFloat32Array)[1], 3.0, 0.03)
	assert_almost_eq((m["vitals"] as Vector3).y, 0.5, 0.01)


func test_world_messages_roundtrip() -> void:
	var inv: Dictionary = NetProtocol.decode(NetProtocol.inventory([PackedInt32Array([2, 5, 300, -1, 0]), PackedInt32Array([7, 1, 1, 140, 3])], 2))
	assert_eq(int(inv["active"]), 2)
	assert_eq((inv["slots"] as Array).size(), 2)
	assert_eq(((inv["slots"] as Array)[1] as PackedInt32Array)[3], 140)
	var n: Dictionary = NetProtocol.decode(NetProtocol.nodes(PackedInt32Array([70000, 1]), PackedInt32Array([0, 12])))
	assert_eq((n["indices"] as PackedInt32Array)[0], 70000)
	assert_eq((n["remaining"] as PackedInt32Array)[1], 12)
	var p: Dictionary = NetProtocol.decode(NetProtocol.pieces([{"type": 2, "mat": 1, "key": Vector4i(1, -2, 3, 1), "rot": 2, "hp": 250.5}]))
	assert_eq(((p["list"] as Array)[0] as Dictionary)["key"], Vector4i(1, -2, 3, 1))
	assert_almost_eq(float(((p["list"] as Array)[0] as Dictionary)["hp"]), 250.5, 0.1)
	var keys: Array[Vector4i] = [Vector4i(4, 5, 6, 0)]
	var g: Dictionary = NetProtocol.decode(NetProtocol.pieces_gone(keys))
	assert_eq((g["keys"] as Array)[0], Vector4i(4, 5, 6, 0))


func test_garbage_is_rejected_without_crash() -> void:
	assert_true(NetProtocol.decode(PackedByteArray()).is_empty())
	assert_true(NetProtocol.decode(PackedByteArray([200, 1, 2])).is_empty(), "неизвестный тип")
	var full: PackedByteArray = NetProtocol.input(1, Vector2.ZERO, 0.0, 0.0, 0)
	assert_true(NetProtocol.decode(full.slice(0, 5)).is_empty(), "обрезанный ввод")
	var snap: PackedByteArray = NetProtocol.snapshot(1, 1, Vector3.ZERO, Vector3.ONE, false, PackedInt32Array([1]), PackedVector3Array([Vector3.ZERO]), PackedFloat32Array([0.0]))
	assert_true(NetProtocol.decode(snap.slice(0, snap.size() - 2)).is_empty(), "обрезанный снимок")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	for i: int in 300:
		var junk: PackedByteArray = PackedByteArray()
		for j: int in rng.randi_range(1, 40):
			junk.append(rng.randi_range(0, 255))
		NetProtocol.decode(junk)
	pass_test("случайные байты не роняют разбор")


func test_seq_and_guest_id() -> void:
	assert_true(NetProtocol.seq_newer(1, 65535), "номер по кругу")
	assert_false(NetProtocol.seq_newer(65535, 1))
	assert_false(NetProtocol.seq_newer(5, 5))
	assert_true(NetProtocol.is_valid_guest_id("00ff00ff00ff00ff"))
	assert_false(NetProtocol.is_valid_guest_id("player@mail.com"), "только случайный hex, не личные данные")
	assert_false(NetProtocol.is_valid_guest_id("00FF00FF00FF00FF"))
