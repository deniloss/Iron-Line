class_name Unit
extends CharacterBody3D
## Юнит-заглушка M1: сторона, выделение и кольцо под ногами.
## Тело, коллизия и кольцо — примитивы, создаются в `_ready`, если их нет в сцене.
## Движение и бой появятся в M1–M2; пока узел работает в `Pausable`.

enum Team { PLAYER, ENEMY }

const GROUP_UNITS: StringName = &"units"
const LAYER_TERRAIN: int = 1
const LAYER_UNITS_PLAYER: int = 2
const LAYER_UNITS_ENEMY: int = 3
const LAYER_COVER_HARD: int = 4
const LAYER_SELECTABLE: int = 6

const BODY_RADIUS: float = 0.4
const BODY_HEIGHT: float = 1.6

@export var team: Team = Team.PLAYER
@export var move_speed: float = 4.0

var is_selected: bool = false

var _ring: MeshInstance3D
var _agent: NavigationAgent3D
var _orders: Array[Vector3] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	add_to_group(GROUP_UNITS)
	_apply_layers()
	_build_primitive_body()

	var body: MeshInstance3D = get_node_or_null(^"Body") as MeshInstance3D
	if body != null:
		body.material_override = _team_material()

	_ring = get_node_or_null(^"SelectionRing") as MeshInstance3D
	if _ring != null:
		_ring.material_override = _ring_material()
		_ring.visible = is_selected

	_agent = get_node_or_null(^"NavigationAgent3D") as NavigationAgent3D
	if _agent == null:
		_agent = NavigationAgent3D.new()
		_agent.name = "NavigationAgent3D"
		add_child(_agent)
	_agent.path_desired_distance = 0.6
	_agent.target_desired_distance = 0.6
	_agent.radius = BODY_RADIUS


func _physics_process(_delta: float) -> void:
	if _orders.is_empty() or _agent == null:
		return

	if _agent.is_navigation_finished():
		_orders.pop_front()
		EventBus.orders_changed.emit(self)
		_advance_order()
		return

	var next_point: Vector3 = _agent.get_next_path_position()
	var direction: Vector3 = next_point - global_position
	direction.y = 0.0
	if direction.length() < 0.05:
		return

	velocity = direction.normalized() * move_speed
	move_and_slide()


## Приказ движения. `queue = true` добавляет точку в очередь, иначе заменяет её.
func order_move(point: Vector3, queue: bool = false) -> void:
	if queue:
		_orders.append(point)
	else:
		_orders.clear()
		_orders.append(point)
	_advance_order()
	EventBus.orders_changed.emit(self)


func clear_orders() -> void:
	_orders.clear()
	velocity = Vector3.ZERO
	EventBus.orders_changed.emit(self)


func get_orders() -> Array[Vector3]:
	var copy: Array[Vector3] = []
	copy.assign(_orders)
	return copy


## Маршрут для отрисовки: текущая позиция и все точки очереди.
func get_route_points() -> Array[Vector3]:
	var points: Array[Vector3] = [global_position]
	points.append_array(_orders)
	return points


func _advance_order() -> void:
	if _orders.is_empty():
		velocity = Vector3.ZERO
		return
	_agent.target_position = _orders[0]


func is_player() -> bool:
	return team == Team.PLAYER


func set_selected(value: bool) -> void:
	if is_selected == value:
		return
	is_selected = value
	if _ring != null:
		_ring.visible = value


func _apply_layers() -> void:
	var unit_layer: int = LAYER_UNITS_PLAYER if team == Team.PLAYER else LAYER_UNITS_ENEMY
	collision_layer = (1 << (unit_layer - 1)) | (1 << (LAYER_SELECTABLE - 1))
	# Юнит упирается в землю, препятствия и других юнитов. Дым (слой 5) и `selectable` (слой 6)
	# физически не блокируют: дым режет только линию видимости, `selectable` нужен для луча выбора.
	collision_mask = (
		(1 << (LAYER_TERRAIN - 1))
		| (1 << (LAYER_UNITS_PLAYER - 1))
		| (1 << (LAYER_UNITS_ENEMY - 1))
		| (1 << (LAYER_COVER_HARD - 1))
	)


func _build_primitive_body() -> void:
	if get_node_or_null(^"Body") == null:
		var body_mesh: CapsuleMesh = CapsuleMesh.new()
		body_mesh.radius = BODY_RADIUS
		body_mesh.height = BODY_HEIGHT
		body_mesh.material = _team_material()
		var body_instance: MeshInstance3D = MeshInstance3D.new()
		body_instance.name = "Body"
		body_instance.mesh = body_mesh
		body_instance.position = Vector3(0.0, BODY_HEIGHT * 0.5, 0.0)
		add_child(body_instance)

	if get_node_or_null(^"CollisionShape3D") == null:
		var capsule: CapsuleShape3D = CapsuleShape3D.new()
		capsule.radius = BODY_RADIUS
		capsule.height = BODY_HEIGHT
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = "CollisionShape3D"
		shape.shape = capsule
		shape.position = Vector3(0.0, BODY_HEIGHT * 0.5, 0.0)
		add_child(shape)

	if get_node_or_null(^"SelectionRing") == null:
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 0.55
		torus.outer_radius = 0.72
		torus.rings = 24
		torus.ring_segments = 6
		torus.material = _ring_material()
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.name = "SelectionRing"
		ring.mesh = torus
		ring.position = Vector3(0.0, 0.05, 0.0)
		ring.visible = false
		add_child(ring)


func _team_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.5, 0.58) if is_player() else Color(0.55, 0.3, 0.28)
	material.roughness = 1.0
	return material


func _ring_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.98, 0.86, 0.45)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.no_depth_test = false
	return material
