extends GutTest
## Настоящее соединение ENet через 127.0.0.1: NetEndpoint сервера и клиента, ServerWorld и NetClient.

const PORT: int = 28561


func test_client_joins_server_over_enet() -> void:
	var tcfg: Dictionary = JsonData.load_dict("res://tests/data/small_map.json")
	var terrain: TerrainMath = TerrainMath.from_config(tcfg)
	var master: SurvivalSession = SurvivalSession.create(terrain, ResourceField.new(), -4.0)
	var net_cfg: Dictionary = JsonData.load_dict(NetProtocol.CONFIG_PATH)
	var move_cfg: Dictionary = JsonData.load_dict(PlayerController.CONFIG_PATH)
	var world: ServerWorld = ServerWorld.new(master, net_cfg, move_cfg)
	var server: NetEndpoint = NetEndpoint.new()
	assert_eq(server.host(PORT, 4), OK)
	server.packet.connect(world.handle_packet)
	var ep: NetEndpoint = NetEndpoint.new()
	var client: NetClient = NetClient.new()
	client.configure(net_cfg, move_cfg, terrain, 128.0)
	ep.packet.connect(func(_p: int, b: PackedByteArray) -> void: client.handle_packet(b, float(Time.get_ticks_msec())))
	ep.connected.connect(func() -> void: client.begin("0000000000000abc"))
	assert_eq(ep.join("127.0.0.1", PORT), OK)
	var frames: int = 0
	while frames < 600 and client.snaps < 10:
		frames += 1
		server.poll()
		ep.poll()
		if client.online:
			client.send_input(Vector2(0.0, -1.0), 0.0, 0.0, 0)
		for e: Array in client.outbox:
			ep.send(1, e[0], e[1])
		client.outbox.clear()
		world.tick()
		for e: Array in world.outbox:
			server.send(int(e[0]), e[1], bool(e[2]))
		world.outbox.clear()
		await get_tree().process_frame
	assert_true(client.online, "клиент принят сервером")
	assert_gte(client.snaps, 10, "снимки приходят")
	assert_eq(world.player_count(), 1)
	assert_gt(ep.wire_in, 0, "ENet считает байты")
	assert_lt(client.last_error, 1.0, "предсказание близко к серверу")
	ep.close()
	server.close()
