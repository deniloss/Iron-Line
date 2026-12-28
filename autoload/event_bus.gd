extends Node
## Глобальные сигналы проекта. Сигналы добавляются вместе с механикой,
## которой они принадлежат.

signal pause_changed(is_paused: bool)
signal selection_changed(units: Array[Unit])
