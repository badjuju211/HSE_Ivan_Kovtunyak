--создадим таблицы справочники
BEGIN;

CREATE TABLE IF NOT EXISTS cassation_district (
    cassation_district_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    district_name VARCHAR(150) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS region (
    region_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    region_name VARCHAR(160) NOT NULL UNIQUE,
    cassation_district_id INT NOT NULL REFERENCES cassation_district(cassation_district_id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS case_category (
    category_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_name VARCHAR(150) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS process_role (
    role_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role_name VARCHAR(120) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS case_status (
    status_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    status_name VARCHAR(120) NOT NULL UNIQUE,
    effect VARCHAR(12) NOT NULL CHECK (effect IN ('открыто', 'окончено', 'сведение'))
);

COMMIT;

--теперь таблицы основных сущностей
BEGIN;

CREATE TABLE IF NOT EXISTS court (
    court_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    court_name VARCHAR(250) NOT NULL,
    court_kind VARCHAR(60) NOT NULL,
    region_id INT REFERENCES region(region_id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS person (
    person_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    person_type VARCHAR(20) NOT NULL CHECK (person_type IN ('individual', 'organization')),
    inn VARCHAR(12) UNIQUE,
    email VARCHAR(254),
    phone VARCHAR(30),
    CONSTRAINT chk_person_inn_format CHECK (
        inn IS NULL
        OR (person_type = 'individual' AND inn ~ '^[0-9]{12}$')
        OR (person_type = 'organization' AND inn ~ '^[0-9]{10}$')
    )
);

CREATE TABLE IF NOT EXISTS individual (
    person_id INT PRIMARY KEY REFERENCES person(person_id) ON DELETE CASCADE,
    last_name VARCHAR(100) NOT NULL,
    first_name VARCHAR(100) NOT NULL,
    middle_name VARCHAR(100),
    birth_date DATE CHECK (birth_date IS NULL OR birth_date <= CURRENT_DATE)
);

CREATE TABLE IF NOT EXISTS organization (
    person_id INT PRIMARY KEY REFERENCES person(person_id) ON DELETE CASCADE,
    legal_name VARCHAR(300) NOT NULL,
    is_legal_entity BOOLEAN NOT NULL DEFAULT TRUE,
    ogrn VARCHAR(13) UNIQUE CHECK (ogrn IS NULL OR ogrn ~ '^[0-9]{13}$')
);

CREATE TABLE IF NOT EXISTS judge (
    judge_id INT PRIMARY KEY REFERENCES individual(person_id) ON DELETE RESTRICT,
    appointed_on DATE CHECK (appointed_on IS NULL OR appointed_on <= CURRENT_DATE)
);

CREATE TABLE IF NOT EXISTS court_case (
    case_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    case_uid TEXT UNIQUE CHECK (case_uid IS NULL OR btrim(case_uid) <> ''),
    category_id INT NOT NULL REFERENCES case_category(category_id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS proceeding (
    proceeding_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    case_id INT NOT NULL REFERENCES court_case(case_id) ON DELETE CASCADE,
    court_id INT NOT NULL REFERENCES court(court_id) ON DELETE RESTRICT,
    register_no VARCHAR(60) NOT NULL,
    case_number VARCHAR(50),
    track VARCHAR(60) NOT NULL CHECK (track IN (
        'claim', 'order', 'special',
        'appeal', 'private_complaint',
        'cassation_presidium', 'cassation_court', 'cassation_sc',
        'supervision', 'new_circumstances', 'motion'
    )),
    CONSTRAINT uq_proceeding_register UNIQUE (court_id, register_no)
);

CREATE TABLE IF NOT EXISTS case_document (
    document_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    proceeding_id INT NOT NULL REFERENCES proceeding(proceeding_id) ON DELETE CASCADE,
    registration_no VARCHAR(50) NOT NULL,
    document_type VARCHAR(80) NOT NULL,
    title VARCHAR(250) NOT NULL,
    document_date DATE NOT NULL,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    in_force_at TIMESTAMPTZ,
    operative_text TEXT,
    CONSTRAINT uq_document_reg_no UNIQUE (proceeding_id, registration_no),
    CONSTRAINT chk_doc_registered_dates CHECK (
        registered_at::date >= document_date
        AND registered_at <= now() + INTERVAL '5 minutes'
    ),
    CONSTRAINT chk_doc_in_force_date CHECK (
        in_force_at IS NULL OR in_force_at::date >= document_date
    )
);

CREATE TABLE IF NOT EXISTS case_event (
    event_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    proceeding_id INT NOT NULL REFERENCES proceeding(proceeding_id) ON DELETE CASCADE,
    status_id INT NOT NULL REFERENCES case_status(status_id) ON DELETE RESTRICT,
    occurred_at TIMESTAMPTZ NOT NULL,
    due_on DATE,
    grounds TEXT
);

CREATE TABLE IF NOT EXISTS civil_claim (
    claim_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    case_id INT NOT NULL REFERENCES court_case(case_id) ON DELETE CASCADE,
    claim_kind VARCHAR(70) NOT NULL,
    subject TEXT NOT NULL,
    amount_rub NUMERIC(15,2) CHECK (amount_rub IS NULL OR amount_rub >= 0)
);

CREATE TABLE IF NOT EXISTS claim_decision (
    document_id INT NOT NULL REFERENCES case_document(document_id) ON DELETE CASCADE,
    claim_id INT NOT NULL REFERENCES civil_claim(claim_id) ON DELETE CASCADE,
    disposition VARCHAR(45) NOT NULL CHECK (disposition IN (
        'удовлетворено', 'удовлетворено частично', 'отказано',
        'оставлено без рассмотрения', 'производство прекращено', 'выдан судебный приказ'
    )),
    awarded_rub NUMERIC(15,2) CHECK (awarded_rub IS NULL OR awarded_rub >= 0),
    end_document_id INT REFERENCES case_document(document_id) ON DELETE SET NULL,
    PRIMARY KEY (document_id, claim_id),
    CONSTRAINT chk_claim_decision_not_self CHECK (end_document_id IS NULL OR end_document_id <> document_id)
);

COMMIT;

--таблицы связей "многие ко многим"
BEGIN;

CREATE TABLE IF NOT EXISTS judge_assignment (
    proceeding_id INT NOT NULL REFERENCES proceeding(proceeding_id) ON DELETE CASCADE,
    judge_id INT NOT NULL REFERENCES judge(judge_id) ON DELETE RESTRICT,
    assigned_at TIMESTAMPTZ NOT NULL,
    released_at TIMESTAMPTZ,
    bench_role VARCHAR(35) NOT NULL CHECK (bench_role IN (
        'единоличный судья', 'председательствующий', 'член состава'
    )),
    PRIMARY KEY (proceeding_id, judge_id, assigned_at),
    CONSTRAINT chk_judge_dates CHECK (released_at IS NULL OR released_at >= assigned_at)
);

CREATE TABLE IF NOT EXISTS case_participant (
    participant_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    proceeding_id INT NOT NULL REFERENCES proceeding(proceeding_id) ON DELETE CASCADE,
    person_id INT NOT NULL REFERENCES person(person_id) ON DELETE RESTRICT,
    role_id INT NOT NULL REFERENCES process_role(role_id) ON DELETE RESTRICT,
    CONSTRAINT uq_case_participant UNIQUE (proceeding_id, person_id, role_id)
);

CREATE TABLE IF NOT EXISTS representation (
    representative_id INT NOT NULL REFERENCES case_participant(participant_id) ON DELETE CASCADE,
    principal_id INT NOT NULL REFERENCES case_participant(participant_id) ON DELETE CASCADE,
    PRIMARY KEY (representative_id, principal_id),
    CONSTRAINT chk_rep_not_self CHECK (representative_id <> principal_id)
);

CREATE TABLE IF NOT EXISTS act_signer (
    document_id INT NOT NULL REFERENCES case_document(document_id) ON DELETE CASCADE,
    judge_id INT NOT NULL REFERENCES judge(judge_id) ON DELETE RESTRICT,
    PRIMARY KEY (document_id, judge_id)
);

CREATE TABLE IF NOT EXISTS claim_party (
    claim_id INT NOT NULL REFERENCES civil_claim(claim_id) ON DELETE CASCADE,
    person_id INT NOT NULL REFERENCES person(person_id) ON DELETE RESTRICT,
    side VARCHAR(20) NOT NULL CHECK (side IN ('Заявляющая', 'Обязанная')),
    PRIMARY KEY (claim_id, person_id)
);

CREATE TABLE IF NOT EXISTS proceeding_link (
    source_id INT NOT NULL REFERENCES proceeding(proceeding_id) ON DELETE CASCADE,
    target_id INT NOT NULL REFERENCES proceeding(proceeding_id) ON DELETE CASCADE,
    link_kind VARCHAR(50) NOT NULL,
    PRIMARY KEY (source_id, target_id, link_kind),
    CONSTRAINT chk_proc_link_not_self CHECK (source_id <> target_id)
);

CREATE TABLE IF NOT EXISTS allowed_status (
    track VARCHAR(60) NOT NULL,
    status_id INT NOT NULL REFERENCES case_status(status_id) ON DELETE CASCADE,
    PRIMARY KEY (track, status_id)
);

CREATE TABLE IF NOT EXISTS event_document (
    event_id INT NOT NULL REFERENCES case_event(event_id) ON DELETE CASCADE,
    document_id INT NOT NULL REFERENCES case_document(document_id) ON DELETE CASCADE,
    PRIMARY KEY (event_id, document_id)
);

CREATE TABLE IF NOT EXISTS document_link (
    source_doc_id INT NOT NULL REFERENCES case_document(document_id) ON DELETE CASCADE,
    target_doc_id INT NOT NULL REFERENCES case_document(document_id) ON DELETE CASCADE,
    link_kind VARCHAR(40) NOT NULL,
    PRIMARY KEY (source_doc_id, target_doc_id, link_kind),
    CONSTRAINT chk_doc_link_not_self CHECK (source_doc_id <> target_doc_id)
);

COMMIT;