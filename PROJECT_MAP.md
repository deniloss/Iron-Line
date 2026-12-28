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
| `docs/reports/` | Отчёты по этапам; M0 — `2026-12-28-m0-karkas.md` |
| `autoload/game_state.gd` | Тактическая пауза (`is_paused`, `toggle_pause`, `set_paused`) |
| `autoload/event_bus.gd` | Глобальные сигналы; сейчас `pause_changed` |
| `systems/camera_rig.gd` | `CameraRig`: движение WASD и зум колесом, работает на паузе (`Always`) |
| `scenes/main.tscn` | Точка входа матча; инстансит `TestArena` |
| `scenes/arenas/TestArena.tscn` | Песочница M0: земля, свет, камера, HUD паузы |
| `scenes/arenas/test_arena.gd` | Обновляет HUD по `EventBus.pause_changed` |
| `tests/test_runner.tscn`, `tests/test_runner.gd` | Headless-проверки M0 |
| `tests/m1_test_runner.tscn`, `tests/m1_test_runner.gd` | Headless-проверки M1: камера |

Папка `systems/` заведена в M1. Плановые `simulation/`, `data/`, `entities/`, `ui/` появятся вместе с файлами.
