BEGIN;

-- сводка по каждому производству - суд, регион, округ, текущий статус и длительность в днях
CREATE OR REPLACE VIEW v_proceeding_stats AS
SELECT
    p.proceeding_id,
    p.case_id,
    cc.category_id,
    cat.category_name,
    p.court_id,
    c.court_name,
    r.region_id,
    r.region_name,
    cd.cassation_district_id,
    cd.district_name,
    p.case_number,
    p.track,
    first_ev.started_at,
    last_st.occurred_at AS last_status_at,
    last_st.status_name AS current_status,
    last_st.effect AS current_effect,
    -- считаем срок рассмотрения в календарных днях только для оконченных производств
    CASE
        WHEN last_st.effect = 'окончено'
            THEN EXTRACT(EPOCH FROM (last_st.occurred_at - first_ev.started_at)) / 86400.0
    END AS duration_days
FROM proceeding p
JOIN court_case cc ON cc.case_id = p.case_id
JOIN case_category cat ON cat.category_id = cc.category_id
JOIN court c ON c.court_id = p.court_id
LEFT JOIN region r ON r.region_id = c.region_id
LEFT JOIN cassation_district cd ON cd.cassation_district_id = r.cassation_district_id
-- находим дату самого первого события (поступления материала)
LEFT JOIN LATERAL (
    SELECT MIN(ce.occurred_at) AS started_at
    FROM case_event ce
    WHERE ce.proceeding_id = p.proceeding_id
) first_ev ON TRUE
-- находим последний актуальный статус (открыто или окончено)
LEFT JOIN LATERAL (
    SELECT ce.occurred_at, cs.status_name, cs.effect
    FROM case_event ce
    JOIN case_status cs ON cs.status_id = ce.status_id
    WHERE ce.proceeding_id = p.proceeding_id
      AND cs.effect IN ('открыто', 'окончено')
    ORDER BY ce.occurred_at DESC, ce.event_id DESC
    LIMIT 1
) last_st ON TRUE;

-- действующие вступившие в силу выводы суда по каждому требованию
CREATE OR REPLACE VIEW v_active_claim_decision AS
SELECT
    cc.case_id,
    cc.category_id,
    cat.category_name,
    cl.claim_id,
    cl.claim_kind,
    cd.document_id,
    doc.proceeding_id,
    doc.document_date,
    doc.in_force_at,
    cd.disposition,
    cd.awarded_rub,
    -- определяем победившую сторону при полном удовлетворении или полном отказе
    CASE
        WHEN cd.disposition = 'удовлетворено' THEN 'Заявляющая'
        WHEN cd.disposition = 'отказано' THEN 'Обязанная'
        ELSE NULL
    END AS winning_side
FROM claim_decision cd
JOIN case_document doc ON doc.document_id = cd.document_id
JOIN civil_claim cl ON cl.claim_id = cd.claim_id
JOIN court_case cc ON cc.case_id = cl.case_id
JOIN case_category cat ON cat.category_id = cc.category_id
-- берём только вступившие в силу акты, которые не были отменены или изменены позже
WHERE doc.in_force_at IS NOT NULL
  AND cd.end_document_id IS NULL;

COMMIT;
