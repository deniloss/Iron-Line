# CONTEXT.md — Iron Line / Trench Command

## Сейчас
- **M0 завершён (2026-12-28):** документы, настройки проекта, `GameState`/`EventBus`, `TestArena`, `main.tscn` и headless-тесты готовы.
- Движок: Godot 4.8 stable, Forward Plus, Jolt Physics; язык — GDScript со строгой типизацией.
- Пауза: Space → `GameState.set_paused()` → `SceneTree.paused` → `EventBus.pause_changed`; HUD обновляется по сигналу.
- Слои физики 1–6 и действие `toggle_pause` закреплены в `project.godot`. Главная сцена — `scenes/main.tscn`.
- M0-тесты: 22 проверки, 0 ошибок. Подробности — `docs/reports/2026-12-28-m0-karkas.md`.
- `Концепт.docx` восстановлен как валидный Word-документ: разделы 1–2 концепта и раздел 3 с планом M0–M5 из `docs/roadmap.md`.
- **M1, шаг 1 (2026-12-28):** `systems/camera_rig.gd` — движение WASD и зум колесом, `Process Mode = Always`; действия `camera_*` в `project.godot`; `M1 tests` — 24 проверки, 0 ошибок.
- `CameraRig` пока не стоит в `TestArena.tscn` — нужен чек-лист из `docs/reports/2026-12-28-m1-kamera.md`.

## Известные баги / долги
- `TestArena` без `NavigationRegion3D` и препятствий — нужны для M1.
- Нет выделения, приказов, очереди приказов и `PauseOrdersTest`.
- Механик M2–M4 нет: бой, LOS, подавление, танк.
- Godot на машине выводит служебную ошибку `get_system_ca_certificates` в headless; на результат проверок не влияет.

## Следующий шаг
- Поставить `CameraRig` в `TestArena.tscn` по чек-листу, затем выделение кликом/рамкой, приказ движения и очередь приказов по ПКМ, маршрут на паузе; затем `PauseOrdersTest`.

Ссылки: `AGENTS.md`, `PROJECT_MAP.md`, `docs/concept.md`, `docs/roadmap.md`, `docs/DECISIONS.md`, `README.md`.
