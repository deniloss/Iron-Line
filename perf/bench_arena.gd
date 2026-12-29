extends Node3D
## Нагрузочная сцена M5: N юнитов на сторону, танки, пушки, бой и трассеры.
## Параметры — экспорт в инспекторе или CLI после `--`:
##   --units=200 --tanks=6 --guns=4 --seconds=8 --warmup=3 --out=res://perf/results/x.json
## Печатает таблицу, строку PERF_JSON и выходит. Замеры — только для отладки M5.

const UNIT_SCENE: PackedScene = preload("res://scenes/entities/Unit.tscn")
const TANK_SCENE: PackedScene = preload("res://scenes/entities/Tank.tscn")
const GUN_SCENE: PackedScene = preload("res://scenes/entities/FieldGun.tscn")
const STORM_PROFILE: UnitProfile = preload("res://data/units/stormtrooper.tres")
const TANK_PROFILE: UnitProfile = preload("res://data/units/tank.tres")
const GUN_PROFILE: UnitProfile = preload("res://data/units/field_gun.tres")

## Линии сторон стоят на этом z и идут навстречу друг другу.
const LINE_Z: float = 20.0
const COLUMNS: int = 20
const SPACING: float = 2.4
const ADVANCE: float = 14.0
const ORDERS_PER_FRAME: int = 6
## Сколько маршрутов строим для замера стоимости пути (вне окна замера).
const PATH_SAMPLES: int = 40

@export var units_per_side: int = 100
@export var tanks_per_side: int = 4
@export var guns_per_side: int = 2
@export var warmup_seconds: float = 3.0
@export var measure_seconds: float = 8.0

var _pending_units: Array[Unit] = []
var _pending_targets: Array[Vector3] = []
var _probe: PerfProbe
var _tracer_view: TracerView
var _output_path: String = ""
## Отладочные переключатели для разложения стоимости: связки и приказы можно выключить.
var _auto_satchel: bool = true
var _issue_orders: bool = true
## Тени: отключаются, чтобы измерить их вклад в стоимость кадра.
var _shadows: bool = true


func _ready() -> void:
	_apply_cli()
	Engine.max_fps = 0
	var camera: Camera3D = get_node_or_null(^"Camera3D") as Camera3D
	if camera != null:
		camera.look_at(Vector3.ZERO, Vector3.UP)
	_spawn_forces()
	_tracer_view = TracerView.new()
	_tracer_view.name = "TracerView"
	add_child(_tracer_view)

	_probe = PerfProbe.new()
	_probe.name = "PerfProbe"
	add_child(_probe)
	_probe.finished.connect(_on_probe_finished)

	# Навмеш печётся в NavigationBaker._ready на следующем кадре: ждём, чтобы
	# первые приказы не строили путь по пустой карте.
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_measure_path_cost()
	_queue_orders()
	_probe.start(warmup_seconds, measure_seconds, _tracer_view)


func _process(_delta: float) -> void:
	# Приказы раздаются порциями: иначе 200 маршрутов строятся в одном кадре
	# и замер ловит не бой, а пик на старте.
	for _index: int in ORDERS_PER_FRAME:
		if _pending_units.is_empty():
			return
		var unit: Unit = _pending_units.pop_front()
		var target: Vector3 = _pending_targets.pop_front()
		if is_instance_valid(unit) and unit.is_alive():
			unit.order_move(target)


func _apply_cli() -> void:
	for argument: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.split("=", true, 1)
		if parts.size() != 2:
			continue
		var key: String = parts[0].trim_prefix("--")
		var value: String = parts[1]
		match key:
			"units":
				units_per_side = maxi(int(value), 0)
			"tanks":
				tanks_per_side = maxi(int(value), 0)
			"guns":
				guns_per_side = maxi(int(value), 0)
			"seconds":
				measure_seconds = maxf(float(value), 0.5)
			"warmup":
				warmup_seconds = maxf(float(value), 0.0)
			"out":
				_output_path = value
			"satchel":
				_auto_satchel = int(value) != 0
			"orders":
				_issue_orders = int(value) != 0
			"shadows":
				_shadows = int(value) != 0


func _spawn_forces() -> void:
	var player: Node3D = Node3D.new()
	player.name = "PlayerForces"
	add_child(player)
	var enemy: Node3D = Node3D.new()
	enemy.name = "EnemyForces"
	add_child(enemy)
	_spawn_side(Unit.Team.PLAYER, 1.0, player)
	_spawn_side(Unit.Team.ENEMY, -1.0, enemy)
	if not _shadows:
		var sun: DirectionalLight3D = get_node_or_null(^"Sun") as DirectionalLight3D
		if sun != null:
			sun.shadow_enabled = false
		for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _spawn_side(team: Unit.Team, side: float, root: Node3D) -> void:
	var columns: int = mini(COLUMNS, maxi(units_per_side, 1))
	var rows: int = int(ceil(float(units_per_side) / float(columns)))
	for index: int in units_per_side:
		var column: int = index % columns
		var row: int = index / columns
		var x: float = (float(column) - float(columns - 1) * 0.5) * SPACING
		var z: float = side * (LINE_Z + float(row) * SPACING)
		var unit: Unit = UNIT_SCENE.instantiate() as Unit
		unit.profile = STORM_PROFILE
		unit.team = team
		unit.position = Vector3(x, 0.0, z)
		unit.rotation.y = 0.0 if team == Unit.Team.PLAYER else PI
		unit.auto_use_satchel = _auto_satchel
		root.add_child(unit)
		if _issue_orders:
			_pending_units.append(unit)
			_pending_targets.append(Vector3(x, 0.0, side * (LINE_Z - ADVANCE)))

	var back_z: float = LINE_Z + float(rows) * SPACING + 5.0
	for index: int in tanks_per_side:
		var x: float = (float(index) - float(tanks_per_side - 1) * 0.5) * 6.0
		var tank: Unit = TANK_SCENE.instantiate() as Unit
		tank.profile = TANK_PROFILE
		tank.team = team
		tank.position = Vector3(x, 0.0, side * back_z)
		tank.rotation.y = 0.0 if team == Unit.Team.PLAYER else PI
		root.add_child(tank)
		_pending_units.append(tank)
		_pending_targets.append(Vector3(x, 0.0, side * (LINE_Z - ADVANCE * 0.8)))

	for index: int in guns_per_side:
		var x: float = (float(index) - float(guns_per_side - 1) * 0.5) * 8.0
		var gun: Unit = GUN_SCENE.instantiate() as Unit
		gun.profile = GUN_PROFILE
		gun.team = team
		gun.position = Vector3(x, 0.0, side * (back_z + 6.0))
		gun.rotation.y = 0.0 if team == Unit.Team.PLAYER else PI
		root.add_child(gun)


func _queue_orders() -> void:
	# Приказы уже в очереди: _process раздаст их порциями.
	pass


## Стоимость одного маршрута: важно для M5, потому что путь строится на каждый приказ.
func _measure_path_cost() -> void:
	var world: World3D = get_world_3d()
	var stopwatch: int = Time.get_ticks_usec()
	for index: int in PATH_SAMPLES:
		var from_point: Vector3 = Vector3(float(index % 10) * 4.0 - 18.0, 0.0, 30.0)
		var to_point: Vector3 = Vector3(float(index % 7) * 5.0 - 15.0, 0.0, -30.0)
		NavPath.build_route(world, from_point, to_point, 1.6, 0.4)
	var total_ms: float = float(Time.get_ticks_usec() - stopwatch) / 1000.0
	print(
		"PATH_COST samples=%d total_ms=%0.2f per_route_ms=%0.3f" % [
			PATH_SAMPLES, total_ms, total_ms / float(PATH_SAMPLES)
		]
	)


func _on_probe_finished(report: Dictionary) -> void:
	if not _output_path.is_empty():
		var directory: String = _output_path.get_base_dir()
		if not directory.is_empty():
			DirAccess.make_dir_recursive_absolute(directory)
		var file: FileAccess = FileAccess.open(_output_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "\t"))
			file.close()
			print("PERF_SAVED %s" % _output_path)
	get_tree().quit(0)
