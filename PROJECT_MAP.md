# PROJECT_MAP.md — Iron Line / Trench Command

| Путь | Ответственность |
| :--- | :--- |
| `AGENTS.md` | Контракт работы с ИИ, слои физики `1..6`, пауза (`Process Mode`), роли и отчётность |
| `CONTEXT.md` | Текущий статус, долги и следующий шаг (до ~60–80 строк) |
| `README.md` | Запуск игры и команда проверки M0 |
| `Концепт.docx` | Восстановленная Word-копия: концепт и раздел с планом разработки M0–M5 |
| `docs/concept.md` | Канонический GDD, доктрины (оборона/атака) и ядро (LOS, броня, подавление) |
| `docs/roadmap.md` | Этапы M0–M5 и критерии приёмки |
| `docs/DECISIONS.md` | Короткий лог архитектурных решений (`DR-001`…`DR-005`) |
| `docs/BACKLOG.md` | Известные долги и отложенные задачи (`BL-xxx`) |
| `docs/reports/` | Отчёты по этапам; M0 — `2026-12-28-m0-karkas.md` |
| `autoload/game_state.gd` | Тактическая пауза и скорость времени (`is_paused`, `toggle_pause`, `set_time_scale`) |
| `autoload/event_bus.gd` | Глобальные сигналы: `pause_changed`, `selection_changed` |
| `entities/unit.gd` | `Unit`: сторона (`player`/`enemy`), слои 2/3 + 6, кольцо, очередь приказов и движение через `NavigationAgent3D` |
| `scenes/entities/Unit.tscn` | Юнит: капсула, коллизия, кольцо выделения — виден и двигается в редакторе |
| `scenes/entities/Obstacle.tscn` | Препятствие: куб 2×1.5×2 с коллизией, слой 4 `cover_hard` |
| `systems/camera_rig.gd` | `CameraRig`: движение WASD и зум колесом, работает на паузе (`Always`) |
| `systems/selection_controller.gd` | `SelectionController`: выделение кликом и рамкой, `Always` |
| `systems/order_controller.gd` | `OrderController`: приказ по ПКМ, Shift+ПКМ в очередь, `Always` |
| `systems/route_view.gd` | `RouteView`: линия маршрута выделенных юнитов, видна на паузе |
| `systems/navigation_baker.gd` | `NavigationBaker`: печёт навмеш арены при старте по коллизиям |
| `ui/selection_box.gd` | Рамка выделения (Control, группа `selection_box`) |
| `scenes/main.tscn` | Точка входа матча; инстансит `TestArena` |
| `scenes/arenas/TestArena.tscn` | Песочница: земля, препятствия, три юнита, навигация, маршрут, камера, выделение, приказы, HUD |
| `scenes/arenas/test_arena.gd` | Обновляет HUD по `EventBus.pause_changed` |
| `tests/test_runner.tscn`, `tests/test_runner.gd` | Headless-проверки M0 |
| `tests/m1_test_runner.tscn`, `tests/m1_test_runner.gd` | Headless-проверки M1: камера и выделение |

Папки `systems/`, `entities/` и `ui/` заведены в M1. Плановые `simulation/` и `data/` появятся вместе с файлами.
