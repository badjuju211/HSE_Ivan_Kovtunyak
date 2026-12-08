BEGIN;
--запрещаем дубли номеров производств в одном суде и создадим индекс по нему
CREATE UNIQUE INDEX IF NOT EXISTS uq_proceeding_case_number
    ON proceeding (court_id, case_number)
    WHERE case_number IS NOT NULL;
--индекс по номеру всего дела
CREATE INDEX IF NOT EXISTS idx_proceeding_case_id ON proceeding (case_id);
--индекс по дате события в производстве
CREATE INDEX IF NOT EXISTS idx_case_event_proc_time ON case_event (proceeding_id, occurred_at, event_id);
--индекс для поиска всех производств по id участника
CREATE INDEX IF NOT EXISTS idx_case_participant_person ON case_participant (person_id);
--индекс для поиска дел конкретного судьи
CREATE INDEX IF NOT EXISTS idx_judge_assignment_judge ON judge_assignment (judge_id);
--индекс для поиска решений по конкретному требованию
CREATE INDEX IF NOT EXISTS idx_claim_decision_claim ON claim_decision (claim_id);
--индекс для поиска физлиц по фамилии и имени
CREATE INDEX IF NOT EXISTS idx_individual_fio ON individual (last_name, first_name);

COMMIT;