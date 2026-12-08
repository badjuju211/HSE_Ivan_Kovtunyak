BEGIN;

-- Проверка типа лица для individual и organization
CREATE OR REPLACE FUNCTION fn_check_person_subtype()
RETURNS TRIGGER AS $$
DECLARE
    v_type VARCHAR(20);
BEGIN
    SELECT person_type INTO v_type FROM person WHERE person_id = NEW.person_id;
    IF v_type <> TG_TABLE_NAME THEN
        RAISE EXCEPTION 'Лицо % имеет тип %, нельзя добавить в %', NEW.person_id, v_type, TG_TABLE_NAME;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_individual_type
    BEFORE INSERT OR UPDATE ON individual
    FOR EACH ROW EXECUTE FUNCTION fn_check_person_subtype();

CREATE TRIGGER trg_check_organization_type
    BEFORE INSERT OR UPDATE ON organization
    FOR EACH ROW EXECUTE FUNCTION fn_check_person_subtype();

-- Проверка допустимости события по allowed_status
CREATE OR REPLACE FUNCTION fn_check_allowed_status()
RETURNS TRIGGER AS $$
DECLARE
    v_track VARCHAR(60);
BEGIN
    SELECT track INTO v_track FROM proceeding WHERE proceeding_id = NEW.proceeding_id;
    IF NOT EXISTS (
        SELECT 1 FROM allowed_status
        WHERE track = v_track AND status_id = NEW.status_id
    ) THEN
        RAISE EXCEPTION 'Событие status_id=% недопустимо для вида производства %', NEW.status_id, v_track;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_check_allowed_status
    BEFORE INSERT OR UPDATE ON case_event
    FOR EACH ROW EXECUTE FUNCTION fn_check_allowed_status();

-- Запрет удаления дела, если в нём остались незавершённые производства или производства без статуса
CREATE OR REPLACE FUNCTION fn_prevent_delete_open_case()
RETURNS TRIGGER AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM proceeding p
        WHERE p.case_id = OLD.case_id
          AND (
              SELECT cs.effect
              FROM case_event ce
              JOIN case_status cs ON cs.status_id = ce.status_id
              WHERE ce.proceeding_id = p.proceeding_id
                AND cs.effect IN ('открыто', 'окончено')
              ORDER BY ce.occurred_at DESC, ce.event_id DESC
              LIMIT 1
          ) IS DISTINCT FROM 'окончено'
    ) THEN
        RAISE EXCEPTION 'Нельзя удалить дело %: есть незавершённые производства', OLD.case_id;
    END IF;
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_prevent_delete_open_case
    BEFORE DELETE ON court_case
    FOR EACH ROW EXECUTE FUNCTION fn_prevent_delete_open_case();

COMMIT;
