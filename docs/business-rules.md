# Бизнес-правила Кейса 24
Источник: PDF стр. 122-124 (Кейс 24)

BR-01. Статусный поток задач
Задача проходит строго последовательно:
`todo → in_progress → review → done`
Пропуск статусов запрещён. Возврат на предыдущий этап — только через тимлида.

BR-02. Закрытие задачи
Задача считается закрытой, когда `status = 'done'`.
`closed_at` вычисляется как `MAX(time_logs.date)` по этой задаче.
Краевой случай (ADR-0001): задача в status='done' без строк time_logs даёт closed_at = NULL; такая задача исключается из знаменателя on_time_rate с записью-предупреждением в журнал загрузок.

BR-03. Контроль сроков (SLA)
Задача выполнена «в срок», если:
`status = 'done'`
`closed_at <= due_date`
KPI `on_time_rate` = count(в срок) / count(done), где count(done) excludes задачи с closed_at = NULL (BR-02 крайний случай).

BR-04. Учёт загрузки
Для каждого пользователя u и периода p (YYYY-MM):
`fact_h(u,p)` = SUM(hours) из time_logs, где user_id = u и date ∈ p.
`est_h(u,p)` = SUM(estimate_h) по задачам t, где t.assignee = u, t.status IN ('in_progress','review','done') и по t есть хотя бы один time_logs.date ∈ p. Оценка задачи учитывается ровно один раз на пару (задача, период), а не на каждый лог (иначе est_h завышается числом логов — см. реализацию workload_report в schema.sql).
Примечание к PDF BR-4: опция «не учитывать todo и review» не принята в MVP — todo отсекается автоматически (нет логов в периоде), review включён, т.к. над задачей уже идут трудозатраты. Алгоритм агрегации est_h по периодам — допущение, контролируемое сверкой с golden (риск №2 карточки, AC-01).

BR-05. Флаг перегрузки
`over_alloc_flag = 1`, если `fact_h > est_h` (строгое неравенство, равенство не считается переработкой).
Иначе `over_alloc_flag = 0`.

BR-06. Один исполнитель на задачу
В одной задаче может участвовать только один исполнитель (assignee).
`time_logs.user_id` обязан совпадать с `tasks.assignee`.

BR-07. Неотрицательные значения
`estimate_h >= 0`
`hours >= 0`
Отрицательные значения отклоняются при импорте.

BR-08. Корректность дат
`due_date >= created_at`
`time_logs.date >= tasks.created_at` (логически)

BR-09. Ссылочная целостность
`tasks.assignee` → существует в `users`
`tasks.created_by` → существует в `users`
`time_logs.task_id` → существует в `tasks`
`time_logs.user_id` → существует в `users`

BR-10. Роли и доступы
worker: видит только свои задачи, может менять статус и писать часы
teamlead: видит все задачи, может импортировать/экспортировать CSV, назначать задачи, просматривать дашборд загрузки

BR-11. Импорт CSV идемпотентен
Повторная загрузка одного и того же CSV не создаёт дубликатов.
Ключи идемпотентности:
`users.user_id`
`tasks.task_id`
`(time_logs.task_id, time_logs.user_id, time_logs.date)`

BR-12. Валидации при импорте (минимум 5 — PDF стр. 123)
`estimate_h >= 0`, `hours >= 0`
`assignee` существует в `users`
Статусный поток: `todo → in_progress → review → done`
`time_logs.task_id` существует в `tasks`
`due_date >= created_at`
(дополнительно от команды, BR-06): `time_logs.user_id == tasks.assignee`

BR-13. Трассируемость (НФТ, PDF стр. 124)
При каждом изменении `tasks.status` пишется запись в `status_history`:
`task_id`
`changed_at` (текущая дата-время)
`old_status`, `new_status`
`changed_by` (user_id, кто изменил)

BR-14. Формат периода
Период в `workload_report` — формат `YYYY-MM` (например, `2026-10`).
Совпадает с `golden/workload.csv` от кафедры.

BR-15. Экспорт CSV
`workload.csv`: `user_id, period, est_h, fact_h, over_alloc_flag`
`sla_tasks.csv`: `task_id, on_time_flag` (построчно); агрегат `on_time_rate` выводится в отчёте UC-05.
Формат: UTF-8, разделитель `,`, кавычки `"`, decimal с точкой.