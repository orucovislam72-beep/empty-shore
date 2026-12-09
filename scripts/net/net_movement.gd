class_name NetMovement
extends RefCounted
## Движение по вводу без физики: одна и та же функция на сервере (авторитетно) и на клиенте (предсказание).
## Скорости — data/balance/player.json. Высота — по рельефу; постройки и деревья не учитываются (этап 4,
## см. docs/NETWORK.md → «Известные упрощения»).

var walk_speed: float = 4.0
var run_speed: float = 6.5
var crouch_speed: float = 2.0
var eye_height: float = 1.65
var terrain: TerrainMath
## Половина стороны мира минус запас: дальше игрока не пускает.
var limit: float = 634.0


func configure(cfg: Dictionary, p_terrain: TerrainMath, half: float, margin: float = 6.0) -> void:
	walk_speed = JsonData.get_float(cfg, "walk_speed", walk_speed)
	run_speed = JsonData.get_float(cfg, "run_speed", run_speed)
	crouch_speed = JsonData.get_float(cfg, "crouch_speed", crouch_speed)
	eye_height = JsonData.get_float(cfg, "eye_height", eye_height)
	terrain = p_terrain
	limit = maxf(half - margin, 1.0)


func speed_for(flags: int) -> float:
	if flags & NetProtocol.FLAG_CROUCH:
		return crouch_speed
	if flags & NetProtocol.FLAG_RUN:
		return run_speed
	return walk_speed


## Новая позиция ног после dt секунд ввода move (стик: x — вправо, y — назад, как Input.get_vector).
func step(pos: Vector3, move: Vector2, yaw: float, flags: int, dt: float) -> Vector3:
	var m: Vector2 = move.limit_length(1.0)
	var wish: Vector3 = Basis(Vector3.UP, yaw) * Vector3(m.x, 0.0, m.y)
	wish.y = 0.0
	var p: Vector3 = pos + wish * speed_for(flags) * dt
	p.x = clampf(p.x, -limit, limit)
	p.z = clampf(p.z, -limit, limit)
	p.y = terrain.height_at(p.x, p.z) if terrain != null else pos.y
	return p


## Луч взгляда из позиции ног и углов (как камера персонажа: −Z повёрнутый по yaw и pitch).
func look_dir(yaw: float, pitch: float) -> Vector3:
	return (Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)) * Vector3.FORWARD


func eye_of(feet: Vector3) -> Vector3:
	return feet + Vector3(0.0, eye_height, 0.0)
