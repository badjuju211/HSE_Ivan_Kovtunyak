--Для наиболее часто повторяемых операций введем процедуры

BEGIN;

-- Добавить физическое лицо (person + individual)
CREATE OR REPLACE PROCEDURE sp_add_individual(
    p_last_name VARCHAR,
    p_first_name VARCHAR,
    p_middle_name VARCHAR DEFAULT NULL,
    p_birth_date DATE DEFAULT NULL,
    p_inn VARCHAR DEFAULT NULL,
    p_email VARCHAR DEFAULT NULL,
    p_phone VARCHAR DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_id INT;
BEGIN
    INSERT INTO person (person_type, inn, email, phone)
    VALUES ('individual', p_inn, p_email, p_phone)
    RETURNING person_id INTO v_id;

    INSERT INTO individual (person_id, last_name, first_name, middle_name, birth_date)
    VALUES (v_id, p_last_name, p_first_name, p_middle_name, p_birth_date);
END;
$$;

-- Добавить организацию (person + organization)
CREATE OR REPLACE PROCEDURE sp_add_organization(
    p_legal_name VARCHAR,
    p_is_legal_entity BOOLEAN DEFAULT TRUE,
    p_ogrn VARCHAR DEFAULT NULL,
    p_inn VARCHAR DEFAULT NULL,
    p_email VARCHAR DEFAULT NULL,
    p_phone VARCHAR DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_id INT;
BEGIN
    INSERT INTO person (person_type, inn, email, phone)
    VALUES ('organization', p_inn, p_email, p_phone)
    RETURNING person_id INTO v_id;

    INSERT INTO organization (person_id, legal_name, is_legal_entity, ogrn)
    VALUES (v_id, p_legal_name, p_is_legal_entity, p_ogrn);
END;
$$;

-- Обновить контакты участника по person_id, ИНН или ФИО
CREATE OR REPLACE PROCEDURE sp_update_person_contact(
    p_person_id INT DEFAULT NULL,
    p_inn VARCHAR DEFAULT NULL,
    p_last_name VARCHAR DEFAULT NULL,
    p_first_name VARCHAR DEFAULT NULL,
    p_middle_name VARCHAR DEFAULT NULL,
    p_new_email VARCHAR DEFAULT NULL,
    p_new_phone VARCHAR DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_target_id INT;
    v_cnt INT;
BEGIN
    IF p_person_id IS NOT NULL THEN
        SELECT person_id INTO v_target_id FROM person WHERE person_id = p_person_id;
    ELSIF p_inn IS NOT NULL THEN
        SELECT person_id INTO v_target_id FROM person WHERE inn = p_inn;
    ELSE
        SELECT COUNT(*), MIN(person_id)
        INTO v_cnt, v_target_id
        FROM individual
        WHERE last_name = p_last_name
          AND first_name = p_first_name
          AND (p_middle_name IS NULL OR middle_name = p_middle_name);

        IF v_cnt > 1 THEN
            RAISE EXCEPTION 'Найдено несколько участников с таким ФИО (%). Уточните отчество, ИНН или person_id', v_cnt;
        END IF;
    END IF;

    IF v_target_id IS NULL THEN
        RAISE EXCEPTION 'Участник для обновления контактов не найден';
    END IF;

    UPDATE person
    SET email = COALESCE(p_new_email, email),
        phone = COALESCE(p_new_phone, phone)
    WHERE person_id = v_target_id;
END;
$$;

-- Зарегистрировать судебный документ с подписью судьи и (опционально) выводом по требованию
CREATE OR REPLACE PROCEDURE sp_add_court_document(
    p_proceeding_id INT,
    p_registration_no VARCHAR,
    p_document_type VARCHAR,
    p_title VARCHAR,
    p_document_date DATE,
    p_judge_id INT,
    p_operative_text TEXT DEFAULT NULL,
    p_in_force_at TIMESTAMPTZ DEFAULT NULL,
    p_claim_id INT DEFAULT NULL,
    p_disposition VARCHAR DEFAULT NULL,
    p_awarded_rub NUMERIC(15,2) DEFAULT NULL,
    p_registered_at TIMESTAMPTZ DEFAULT now()
)
LANGUAGE plpgsql AS $$
DECLARE
    v_doc_id INT;
BEGIN
    INSERT INTO case_document (
        proceeding_id, registration_no, document_type, title,
        document_date, registered_at, in_force_at, operative_text
    )
    VALUES (
        p_proceeding_id, p_registration_no, p_document_type, p_title,
        p_document_date, p_registered_at, p_in_force_at, p_operative_text
    )
    RETURNING document_id INTO v_doc_id;

    INSERT INTO act_signer (document_id, judge_id)
    VALUES (v_doc_id, p_judge_id);

    IF p_claim_id IS NOT NULL AND p_disposition IS NOT NULL THEN
        INSERT INTO claim_decision (document_id, claim_id, disposition, awarded_rub)
        VALUES (v_doc_id, p_claim_id, p_disposition, p_awarded_rub);
    END IF;
END;
$$;

-- Удалить закрытое дело со всеми документами и решениями
CREATE OR REPLACE PROCEDURE sp_delete_closed_case(p_case_id INT)
LANGUAGE plpgsql AS $$
BEGIN
    -- Триггер trg_prevent_delete_open_case проверит, что все производства окончены.
    -- ON DELETE CASCADE удалит документы, события и решения.
    DELETE FROM court_case WHERE case_id = p_case_id;
END;
$$;

COMMIT;
