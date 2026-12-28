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
- **M1, шаг 2 (2026-12-28):** `entities/unit.gd` (сторона, слои, кольцо), `systems/selection_controller.gd` (клик, рамка, Shift), `ui/selection_box.gd`, сигнал `EventBus.selection_changed`; `M1 tests` — 39 проверок, 0 ошибок.
- Арена собрана целиком: земля с коллизией (слой 1), два препятствия (слой 4), три юнита из `scenes/entities/Unit.tscn`, `SelectionController`, рамка в HUD. Юниты видны и двигаются в редакторе.
- **M1, шаг 3 (2026-12-28):** приказы по ПКМ и очередь Shift+ПКМ, движение через `NavigationAgent3D`, навмеш печётся при старте, маршрут на паузе, начинается от текущей позиции и не рисуется поверх моделей.
- **M1 завершён (2026-12-28):** камера, выделение, приказы с очередью, маршрут, ускорение времени ×1/×2/×3 (клавиши 1/2/3). `M1 tests` — 76 проверок, 0 ошибок. Отчёт — `docs/reports/2026-12-28-m1-vremya.md`.
- Юниты сталкиваются с землёй, препятствиями и друг с другом; дым и слой `selectable` движение не блокируют.

## Известные баги / долги
- **BL-001:** линия маршрута рисуется по прямой и проходит сквозь препятствия — должна повторять путь навигации. **BL-002:** юниты толкаются в одной точке. Подробности и план — `docs/BACKLOG.md`.
- Механик M2–M4 нет: бой, LOS, подавление, танк.
- У юнитов нет здоровья и данных оружия — появятся в M2 через `Resource`.
- Godot на машине выводит служебную ошибку `get_system_ca_certificates` в headless; на результат проверок не влияет.
- В headless `window/stretch` искажает координаты мыши — тест паузы вызывает обработчик выделения напрямую; в реальном окне путь обычный.

## Следующий шаг
- M2 (в новом чате): данные юнитов и оружия в `.tres`, LOS-проверка перед попаданием, трассеры, подавление 0–100, полоска здоровья, тесты `LOSTest` и `SuppressionTest`. План шагов — в отчёте `docs/reports/2026-12-28-m1-vremya.md`.

Ссылки: `AGENTS.md`, `PROJECT_MAP.md`, `docs/concept.md`, `docs/roadmap.md`, `docs/DECISIONS.md`, `README.md`.
