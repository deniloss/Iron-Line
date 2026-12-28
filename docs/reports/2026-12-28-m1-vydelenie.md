# M1 — выделение (шаг 2)

Дата: 2026-12-28

## Сделано

- `entities/unit.gd` — `Unit`: явный `team`, слои `units_player`/`units_enemy` + `selectable`, кольцо выделения, `Pausable`; материал стороны ставится через `material_override`.
- `scenes/entities/Unit.tscn` — юнит со телом, коллизией и кольцом: виден и двигается в редакторе.
- `systems/selection_controller.gd` — `SelectionController`: клик, рамка, Shift+клик добавляет, пустой клик снимает; `Process Mode = Always`.
- `ui/selection_box.gd` — рамка выделения, узел сам входит в группу `selection_box`.
- `autoload/event_bus.gd` — сигнал `selection_changed(units)`.
- `project.godot` — действие `select` (ЛКМ).
- `scenes/arenas/TestArena.tscn` — собрана целиком: земля с коллизией (слой 1), два препятствия (слой 4), три юнита, `SelectionController`, `SelectionBox`.
- `tests/m1_test_runner.gd` — проверки выделения и отдельная проверка собранной арены.
- Обновлены `PROJECT_MAP.md`, `CONTEXT.md`, `README.md`.

## Проверки

- M0 headless tests — 22 проверки — всё ок.
- M1 headless tests — 47 проверок — всё ок.
- Главная сцена в headless 120 кадров — без ошибок.
- Проверены: слои юнитов, кольцо выделения, клик по своему, клик по пустому, Shift+клик, рамка по своим, рамка не берёт чужого, сигнал `selection_changed`, выделение на паузе, режим `Always`, состав арены (3 юнита, коллизия земли, препятствия, контроллер, рамка на весь экран).

Команда проверки:

```bash
godot --headless --path . res://tests/m1_test_runner.tscn
```

## Что в арене

| Узел | Что |
| :--- | :--- |
| `Ground` (`StaticBody3D`) | земля: меш и коллизия внутри одного узла, слой 1 `terrain` |
| `ObstacleA`, `ObstacleB` | экземпляры `Obstacle.tscn` (куб 2×1.5×2 + коллизия), слой 4 `cover_hard` |
| `UnitPlayer1`, `UnitPlayer2`, `UnitEnemy1` | экземпляры `Unit.tscn`, `team` = Player/Player/Enemy |
| `CameraRig` → `Camera3D` | обзор, WASD + колесо |
| `SelectionController` | клик и рамка |
| `HUD/SelectionBox` | рамка, якорь `Full Rect` |

## Замечания

- В headless `window/stretch` искажает координаты мыши, поэтому тест паузы передаёт событие обработчику напрямую. В реальном окне путь ввода обычный.
- Если юнит создан скриптом без сцены (как в тестах), тело, коллизия и кольцо достраиваются в `_ready`.
- Каждый объект арены — один узел: видимая геометрия и коллизия лежат внутри него, поэтому клик во вьюпорте выбирает объект целиком, а не отдельный меш.

## Следующий шаг

Приказ движения по ПКМ, очередь приказов, маршрут на паузе, `PauseOrdersTest`; арене — `NavigationRegion3D`.
