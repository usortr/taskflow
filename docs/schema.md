# Схема данных Кейса 24 (описание)

Соответствует T1 кафедры (PDF стр. 150) + расширениям команды. Реализация DDL — `src-1c/schema.sql`. Проектные решения — `docs/adr/` (см. ниже).

## Сущности хранения (5 шт., требование ERD ≥5)
1. `users` (user_id PK, role) — справочник участников.
2. `tasks` (task_id PK, assignee FK, created_by FK, description, status, estimate_h, created_at, due_date) — документ «Задача».
3. `time_logs` (task_id FK, user_id FK, date, hours) — регистр «Трудозатраты». **Составной PK (task_id, user_id, date)**: один лог = один человек × задача × день; это обеспечивает идемпотентность повторного импорта логов (BR‑11, M9).
4. `status_history` (task_id FK, changed_at, old_status, new_status, changed_by FK) — регистр «ИсторияСтатусов» (ADR‑0002, НФТ «Трассируемость», M10).
5. `workload_report` — **VIEW (не таблица)**, источник отчёта «Загрузка команды» и экспорта `workload.csv` (M5/M6). Формула `est_h` агрегируется по паре «задача‑период» без кратности числу логов (BR‑04, см. `schema.sql`); это закрывает риск РК‑3/PK‑2.

## Расширения T1 (от команды)
- `tasks.created_by` (NOT NULL, FK users) — аудит «кто поставил задачу».
- `tasks.description` (NULL) — необязательное описание.
- `status_history` — вся сущность 4 (расширение ради НФТ).
- `users.role` CHECK IN ('teamlead','worker') — упрощение до 2 ролей (insight 4, W2; обоснование §1.5 MVP ≤5 операций).

## Вычисляемые поля (derived)
- `tasks.closed_at` — НЕ хранится. Формула: `MAX(time_logs.date) WHERE task_id = X AND status = 'done'`. Краевой случай (ADR‑0001): `done` без логов → `closed_at = NULL`; задача исключается из знаменателя `on_time_rate` с записью‑предупреждением в журнал (BR‑02).

## Дополнительные валидации (сверх BR‑12)
- `time_logs.user_id == tasks.assignee` (BR‑06, S5; Проблема 2 SKILL) — проверка в обработке импорта и при записи через форму.
- `due_date >= created_at`, `estimate_h >= 0`, `hours >= 0` (BR‑07/BR‑08) — CHECK‑ограничения в схеме.

## Проектные решения (ADR)
- ADR‑0001: `closed_at` не хранится, вычисляется как `MAX(time_logs.date)` при `status='done'` — `docs/adr/ADR-0001-derived-closed-at.md`.
- ADR‑0002: история изменений статусов — отдельная таблица `status_history` — `docs/adr/ADR-0002-status-history.md`.
- ADR‑0003: границы контейнеров — регистр (хранение), отчёт (расчёт по требованию), журнал (фиксация) — `docs/adr/ADR-0003-container-boundaries.md`.
Индекс решений и правила ведения: `docs/adr/README.md`.