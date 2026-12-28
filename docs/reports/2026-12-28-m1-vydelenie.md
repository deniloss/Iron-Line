# M1 — выделение (шаг 2)

Дата: 2026-12-28

## Сделано

- `entities/unit.gd` — `Unit`: явный `team`, слои `units_player`/`units_enemy` + `selectable`, кольцо выделения, тело и коллизия-примитивы в `_ready`, `Pausable`.
- `systems/selection_controller.gd` — `SelectionController`: клик, рамка, Shift+клик добавляет, пустой клик снимает; `Process Mode = Always`.
- `ui/selection_box.gd` — рамка выделения, узел сам входит в группу `selection_box`.
- `autoload/event_bus.gd` — сигнал `selection_changed(units)`.
- `project.godot` — действие `select` (ЛКМ).
- `tests/m1_test_runner.gd` — секция проверок выделения.
- Обновлены `PROJECT_MAP.md`, `CONTEXT.md`, `README.md`.

## Проверки

- M0 headless tests — 22 проверки — всё ок.
- M1 headless tests — 39 проверок — всё ок.
- Проверены: слои юнитов, кольцо выделения, клик по своему, клик по пустому, Shift+клик, рамка по своим, рамка не берёт чужого, сигнал `selection_changed`, выделение на паузе, режим `Always`.

Команда проверки:

```bash
godot --headless --path . res://tests/m1_test_runner.tscn
```

## Чек-лист: арена с выделением

**1. Земля с коллизией**

1. В `scenes/arenas/TestArena.tscn` выделить узел `Ground`.
2. Добавить ему дочерний `StaticBody3D`, имя `GroundBody`.
3. Внутрь `GroundBody` добавить `CollisionShape3D`, в инспекторе `Shape` → `New BoxShape3D`, размеры `Size = (60, 1, 60)`, `Position = (0, -0.5, 0)`.
4. У `GroundBody`: `Collision Layer` — только слой 1 `terrain`; `Collision Mask` — снять все.

**2. Препятствия (2 штуки)**

5. Добавить в `TestArena` узел `StaticBody3D`, имя `ObstacleA`, позиция `(-6, 0, -4)`.
6. Внутрь: `CollisionShape3D` с `BoxShape3D` `Size = (2, 1.5, 2)`, `Position = (0, 0.75, 0)`; и `MeshInstance3D` с `BoxMesh` `Size = (2, 1.5, 2)`, `Position = (0, 0.75, 0)`.
7. У `ObstacleA`: `Collision Layer` — только слой 4 `cover_hard`.
8. Скопировать `ObstacleA` (`Ctrl+D`), переименовать в `ObstacleB`, позиция `(6, 0, -4)`.

**3. Юниты (2 своих + 1 чужой)**

9. Добавить в `TestArena` узел `CharacterBody3D`, имя `UnitPlayer1`, позиция `(-3, 0, 2)`.
10. Прикрепить скрипт `res://entities/unit.gd`; в инспекторе `Team = Player`.
11. `Ctrl+D` дважды: `UnitPlayer2` с позицией `(0, 0, 2)`, `UnitEnemy1` с позицией `(3, 0, 2)` и `Team = Enemy`.

**4. Контроллер и рамка**

12. Добавить в `TestArena` узел `Node`, имя `SelectionController`, скрипт `res://systems/selection_controller.gd`.
13. В `HUD` добавить `Control`, имя `SelectionBox`, скрипт `res://ui/selection_box.gd`.
14. У `SelectionBox`: меню `Layout` → `Anchors Preset` → `Full Rect` (иначе рамка будет рисоваться в левом верхнем углу).

**5. Проверка**

15. `Ctrl+S`, `F5`: ЛКМ по своему юниту — кольцо; протяжка ЛКМ — рамка; Shift+клик добавляет; клик по пустому снимает; чужой юнит не выделяется.
16. Space — пауза: выделение продолжает работать.

## Замечания

- В headless `window/stretch` искажает координаты мыши, поэтому тест паузы передаёт событие обработчику напрямую. В реальном окне путь ввода обычный.
- Примитивы юнита (тело, коллизия, кольцо) создаются в `_ready`, если их нет в сцене — в редакторе юнит выглядит пустым узлом, это ожидаемо.

## Следующий шаг

Приказ движения по ПКМ, очередь приказов, маршрут на паузе, `PauseOrdersTest`; арене — `NavigationRegion3D`.
