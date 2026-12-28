# Iron Line / Trench Command

Минималистичная 3D RTS с тактической паузой о Первой мировой войне. Godot 4.8, GDScript.

## Запуск

1. Открыть `project.godot` в Godot 4.8.x.
2. Нажать F5. Стартовая сцена — `scenes/main.tscn`.
3. Space включает и снимает тактическую паузу.

## Проверка M0

Из корня проекта:

```bash
godot --headless --path . res://tests/test_runner.tscn
```

Ожидаемый результат: `M0 tests: ... checks, 0 failed`, код выхода 0.

Подробности этапа — в `docs/roadmap.md` и `docs/reports/2026-12-28-m0-karkas.md`.

## Проверка M1

```bash
godot --headless --path . res://tests/m1_test_runner.tscn
```

Ожидаемый результат: `M1 tests: ... checks, 0 failed`, код выхода 0.

Камера: WASD — движение, колесо — зум; работает и на паузе.

Выделение: ЛКМ по юниту, протяжка ЛКМ — рамка, Shift добавляет к выделению, пустой клик снимает.

Приказы: ПКМ по земле — идти, Shift+ПКМ — добавить точку в очередь. Маршрут виден на паузе.
