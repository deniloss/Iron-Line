extends Node
## Глобальные сигналы проекта. Сигналы добавляются вместе с механикой,
## которой они принадлежат.

signal pause_changed(is_paused: bool)
signal selection_changed(units: Array[Unit])
signal orders_changed(unit: Unit)
signal time_scale_changed(scale: float)
