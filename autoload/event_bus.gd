extends Node
## Глобальные сигналы проекта. Сигналы добавляются вместе с механикой,
## которой они принадлежат.

signal pause_changed(is_paused: bool)
signal selection_changed(units: Array[Unit])
signal orders_changed(unit: Unit)
signal time_scale_changed(scale: float)
signal shot_fired(shooter: Unit, target: Unit, from_position: Vector3, to_position: Vector3)
signal unit_damaged(unit: Unit, amount: float)
signal unit_died(unit: Unit)
signal satchel_used(user: Unit, target: Unit)
