extends Node3D
## Арена S1 «Отряды»: поле 120×120 м с препятствиями, 6 отрядов на сторону
## (4 пехотных + лёгкий танк + полевая пушка), бой и простой ИИ по отрядным приказам.
## Окружение, юниты и узлы Squad лежат в SquadArena.tscn статически — видны и
## правятся во вьюпорте/инспекторе; контроллеры, камера и HUD тоже в сцене.

func _ready() -> void:
	# Новый матч всегда начинается без паузы и на скорости ×1, даже после рестарта.
	GameState.reset_for_new_match()
	# Группы StaticBody3D нужны автопечи навмеша (NavigationBaker ждёт process_frame,
	# так что успевает увидеть группу, добавленную здесь).
	_mark_navmesh_sources(self)
	var orders: OrderController = get_node_or_null(^"OrderController") as OrderController
	var ability: AbilityController = get_node_or_null(^"AbilityController") as AbilityController
	if ability != null:
		ability.order_controller = orders
	var scenario: ScenarioController = get_node_or_null(^"ScenarioController") as ScenarioController
	if scenario != null:
		scenario.units_root = self
	var ai: EnemyAIController = get_node_or_null(^"EnemyAI") as EnemyAIController
	if ai != null:
		ai.units_root = self


func _mark_navmesh_sources(node: Node) -> void:
	if node is StaticBody3D:
		node.add_to_group(&"navmesh_source")
	for child: Node in node.get_children():
		_mark_navmesh_sources(child)
