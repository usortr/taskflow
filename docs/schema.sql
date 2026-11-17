-- ============================================================
-- Кейс 24: Учёт проектных задач и загрузки команды
-- Схема данных v1.1 (исправлен VIEW workload_report)
-- ============================================================
-- Источники: PDF "Кейсы ОПД" стр. 121-125 (Кейс 24), стр. 150-151 (C24)
-- Расширения команды помечены ⚠️; исправление v1.1 помечено 🔧
-- Диалект: реляционное описание (SQLite‑синтаксис для наглядности ERD).
-- В 1С:Предприятие период формируется по реквизиту «дата» (месяц),
-- а формула est_h = сумма оценок задач, имеющих логи в периоде,
-- БЕЗ кратности числу логов (см. BR-04 и комментарий к VIEW ниже).
-- ============================================================

-- Сущность 1: Пользователи (совпадает с T1 кафедры)
CREATE TABLE users (
    user_id   INT PRIMARY KEY,
    role      VARCHAR(30) NOT NULL
        CHECK (role IN ('teamlead', 'worker'))
    -- Обоснование: НФТ стр. 124 — 2 категории доступа; §1.5 MVP ≤5 операций
);

-- Сущность 2: Задачи (T1 + расширения created_by, description)
CREATE TABLE tasks (
    task_id     INT PRIMARY KEY,
    assignee    INT NOT NULL,
    created_by  INT NOT NULL,                    -- ⚠️ расширение T1 (аудит)
    description TEXT NULL,                       -- ⚠️ расширение T1
    status      VARCHAR(20) NOT NULL DEFAULT 'todo'
        CHECK (status IN ('todo', 'in_progress', 'review', 'done')),
    estimate_h  DECIMAL(6,2) NOT NULL CHECK (estimate_h >= 0),
    created_at  DATE NOT NULL,
    due_date    DATE NOT NULL CHECK (due_date >= created_at),
    -- ⚠️ closed_at НЕ хранится — derived field (ADR-0001, BR-02)
    FOREIGN KEY (assignee)   REFERENCES users(user_id),
    FOREIGN KEY (created_by) REFERENCES users(user_id)
);

-- Сущность 3: Трудозатраты (совпадает с T1)
CREATE TABLE time_logs (
    task_id  INT NOT NULL,
    user_id  INT NOT NULL,
    date     DATE NOT NULL,
    hours    DECIMAL(5,2) NOT NULL CHECK (hours >= 0),
    PRIMARY KEY (task_id, user_id, date),        -- 1 лог = человек × задача × день (BR-11, M9)
    FOREIGN KEY (task_id) REFERENCES tasks(task_id),
    FOREIGN KEY (user_id) REFERENCES users(user_id)
    -- ⚠️ валидация time_logs.user_id == tasks.assignee (BR-06, S5) — на стороне обработки импорта/формы
);

-- Сущность 4: История статусов (расширение для НФТ, ADR-0002)
CREATE TABLE status_history (
    task_id     INT NOT NULL,
    changed_at  DATETIME NOT NULL,
    old_status  VARCHAR(20) NULL,                -- NULL для строки создания/импорта
    new_status  VARCHAR(20) NOT NULL
        CHECK (new_status IN ('todo', 'in_progress', 'review', 'done')),
    changed_by  INT NOT NULL,
    PRIMARY KEY (task_id, changed_at),
    FOREIGN KEY (task_id)    REFERENCES tasks(task_id),
    FOREIGN KEY (changed_by) REFERENCES users(user_id)
);

-- ============================================================
-- Сущность 5: Отчёт по загрузке (VIEW, не таблица) — 🔧 исправлено v1.1
-- golden: workload.csv(user_id, period, est_h, fact_h, over_alloc_flag)
-- Дефект v1.0: SUM(t.estimate_h) при LEFT JOIN time_logs умножал оценку
-- на число логов задачи → est_h завышен → провал AC-01 (риск РК-3/PK-2).
-- Исправление: est_h считается один раз на пару «задача-период» (DISTINCT),
-- fact_h агрегируется по задаче-периоду и присоединяется LEFT JOIN.
-- Статусный фильтр: todo отсекается (нет логов в периоде); review/done учитываются (BR-04).
-- ============================================================
CREATE VIEW workload_report AS
SELECT
    ta.assignee                                 AS user_id,
    ta.period,
    SUM(ta.estimate_h)                          AS est_h,        -- 1 раз на задачу-период
    COALESCE(SUM(fl.fact_h), 0)                 AS fact_h,
    CASE
        WHEN COALESCE(SUM(fl.fact_h), 0) > SUM(ta.estimate_h)
        THEN 1 ELSE 0
    END                                         AS over_alloc_flag   -- строгое > (BR-05)
FROM (
    SELECT DISTINCT t.task_id, t.assignee, t.estimate_h,
           strftime('%Y-%m', tl.date) AS period
    FROM tasks t
    JOIN time_logs tl ON tl.task_id = t.task_id
    WHERE t.status IN ('in_progress', 'review', 'done')
) ta
LEFT JOIN (
    SELECT tl.task_id, strftime('%Y-%m', tl.date) AS period,
           SUM(tl.hours) AS fact_h
    FROM time_logs tl
    GROUP BY tl.task_id, strftime('%Y-%m', tl.date)
) fl ON fl.task_id = ta.task_id AND fl.period = ta.period
GROUP BY ta.assignee, ta.period;

-- ============================================================
-- Итого: 4 таблицы + 1 VIEW = 5 сущностей (требование PDF §7.2: ERD ≥5)
-- closed_at и on_time_rate вычисляются на лету (ADR-0001, BR-02/BR-03),
-- в схеме не хранятся.
-- ============================================================