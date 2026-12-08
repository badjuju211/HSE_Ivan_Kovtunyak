-- список дел, в которых участвует конкретное лицо (по person_id)
SELECT
    cc.case_id,
    cc.case_uid,
    cat.category_name,
    p.case_number,
    c.court_name,
    pr.role_name,
    vs.current_status
FROM case_participant cp
JOIN proceeding p ON p.proceeding_id = cp.proceeding_id
JOIN court_case cc ON cc.case_id = p.case_id
JOIN case_category cat ON cat.category_id = cc.category_id
JOIN court c ON c.court_id = p.court_id
JOIN process_role pr ON pr.role_id = cp.role_id
JOIN v_proceeding_stats vs ON vs.proceeding_id = p.proceeding_id
WHERE cp.person_id = 8
ORDER BY cc.case_id, p.proceeding_id;

-- дела, над которыми сейчас работает конкретный судья (по judge_id)
SELECT
    i.last_name || ' ' || i.first_name AS judge_name,
    cc.case_id,
    p.case_number,
    vs.category_name,
    ja.bench_role,
    ja.assigned_at::date AS assigned_date,
    vs.current_status
FROM judge_assignment ja
JOIN individual i ON i.person_id = ja.judge_id
JOIN proceeding p ON p.proceeding_id = ja.proceeding_id
JOIN court_case cc ON cc.case_id = p.case_id
JOIN v_proceeding_stats vs ON vs.proceeding_id = p.proceeding_id
WHERE ja.judge_id = 1
  AND ja.released_at IS NULL
  AND vs.current_effect = 'открыто'
ORDER BY ja.assigned_at DESC;

-- средний срок рассмотрения оконченных дел в днях по каждому судье
SELECT
    i.person_id AS judge_id,
    i.last_name || ' ' || i.first_name AS judge_name,
    COUNT(*) AS finished_proceedings,
    ROUND(AVG(vs.duration_days), 1) AS avg_days
FROM judge_assignment ja
JOIN individual i ON i.person_id = ja.judge_id
JOIN v_proceeding_stats vs ON vs.proceeding_id = ja.proceeding_id
WHERE vs.current_effect = 'окончено'
  AND vs.current_status NOT IN (
      'Заявление возвращено', 'В принятии заявления отказано',
      'Заявление о вынесении приказа возвращено', 'Отказано в принятии заявления о вынесении приказа',
      'Жалоба возвращена'
  )
  AND ja.bench_role IN ('единоличный судья', 'председательствующий')
  AND vs.last_status_at >= ja.assigned_at
  AND (ja.released_at IS NULL OR vs.last_status_at <= ja.released_at)
GROUP BY i.person_id, judge_name
ORDER BY avg_days;

-- рейтинг судей по количеству завершённых дел
SELECT
    DENSE_RANK() OVER (ORDER BY COUNT(*) DESC) AS judge_rank,
    i.last_name || ' ' || i.first_name AS judge_name,
    COUNT(*) AS completed_cases
FROM judge_assignment ja
JOIN individual i ON i.person_id = ja.judge_id
JOIN v_proceeding_stats vs ON vs.proceeding_id = ja.proceeding_id
WHERE vs.current_effect = 'окончено'
  AND vs.current_status NOT IN (
      'Заявление возвращено', 'В принятии заявления отказано',
      'Заявление о вынесении приказа возвращено', 'Отказано в принятии заявления о вынесении приказа',
      'Жалоба возвращена'
  )
  AND ja.bench_role IN ('единоличный судья', 'председательствующий')
  AND vs.last_status_at >= ja.assigned_at
  AND (ja.released_at IS NULL OR vs.last_status_at <= ja.released_at)
GROUP BY i.person_id, judge_name
ORDER BY judge_rank, judge_name;

-- судьи, завершившие больше заданного числа дел (порог 1) за последний год
SELECT
    i.last_name || ' ' || i.first_name AS judge_name,
    COUNT(*) AS cases_last_year
FROM judge_assignment ja
JOIN individual i ON i.person_id = ja.judge_id
JOIN v_proceeding_stats vs ON vs.proceeding_id = ja.proceeding_id
WHERE vs.current_effect = 'окончено'
  AND vs.current_status NOT IN (
      'Заявление возвращено', 'В принятии заявления отказано',
      'Заявление о вынесении приказа возвращено', 'Отказано в принятии заявления о вынесении приказа',
      'Жалоба возвращена'
  )
  AND ja.bench_role IN ('единоличный судья', 'председательствующий')
  AND vs.last_status_at >= ja.assigned_at
  AND (ja.released_at IS NULL OR vs.last_status_at <= ja.released_at)
  AND vs.last_status_at >= now() - INTERVAL '1 year'
GROUP BY i.person_id, judge_name
HAVING COUNT(*) > 1
ORDER BY cases_last_year DESC;

-- юрлица, выигравшие больше половины своих дел в выбранной категории
WITH org_cases AS (
    SELECT
        o.person_id,
        o.legal_name,
        cl.case_id,
        BOOL_AND(COALESCE(cp.side = v.winning_side, FALSE)) AS is_win
    FROM organization o
    JOIN claim_party cp ON cp.person_id = o.person_id
    JOIN civil_claim cl ON cl.claim_id = cp.claim_id
    JOIN court_case cc ON cc.case_id = cl.case_id
    JOIN case_category cat ON cat.category_id = cc.category_id
    LEFT JOIN v_active_claim_decision v ON v.claim_id = cl.claim_id
    WHERE o.is_legal_entity = TRUE
      AND cat.category_name = 'Взыскание долга'
    GROUP BY o.person_id, o.legal_name, cl.case_id
    HAVING COUNT(v.claim_id) > 0
)
SELECT
    legal_name,
    COUNT(*) AS total_cases,
    COUNT(*) FILTER (WHERE is_win) AS won_cases
FROM org_cases
GROUP BY person_id, legal_name
-- оставляем тех, у кого побед строго больше половины
HAVING COUNT(*) FILTER (WHERE is_win) > COUNT(*) / 2.0
ORDER BY won_cases DESC;

-- категории дел с наибольшим числом и долей отказов по первоначальным требованиям
WITH case_outcomes AS (
    SELECT
        category_name,
        case_id,
        BOOL_AND(disposition = 'отказано') AS is_rejected
    FROM v_active_claim_decision
    WHERE claim_kind = 'первоначальное'
    GROUP BY category_name, case_id
)
SELECT
    category_name,
    COUNT(*) AS total_cases,
    COUNT(*) FILTER (WHERE is_rejected) AS rejected_cases,
    ROUND(100.0 * COUNT(*) FILTER (WHERE is_rejected) / COUNT(*), 1) AS rejected_pct
FROM case_outcomes
GROUP BY category_name
ORDER BY rejected_cases DESC, rejected_pct DESC;

-- физлица, выигравшие 100% своих дел, и судьи по этим делам
WITH indiv_cases AS (
    SELECT
        i.person_id,
        i.last_name || ' ' || i.first_name AS person_name,
        cl.case_id,
        BOOL_AND(COALESCE(cp.side = v.winning_side, FALSE)) AS is_win
    FROM individual i
    JOIN claim_party cp ON cp.person_id = i.person_id
    JOIN civil_claim cl ON cl.claim_id = cp.claim_id
    LEFT JOIN v_active_claim_decision v ON v.claim_id = cl.claim_id
    GROUP BY i.person_id, person_name, cl.case_id
    HAVING COUNT(v.claim_id) > 0
),
winner_individuals AS (
    -- отбираем только тех, у кого нет ни одного проигранного или частично выигранного дела
    SELECT person_id, person_name
    FROM indiv_cases
    GROUP BY person_id, person_name
    HAVING BOOL_AND(is_win)
)
SELECT DISTINCT
    w.person_name AS winner_individual,
    ic.case_id,
    j_ind.last_name || ' ' || j_ind.first_name AS judge_name
FROM winner_individuals w
JOIN indiv_cases ic ON ic.person_id = w.person_id
JOIN proceeding p ON p.case_id = ic.case_id
JOIN judge_assignment ja ON ja.proceeding_id = p.proceeding_id
JOIN individual j_ind ON j_ind.person_id = ja.judge_id
WHERE ja.bench_role IN ('единоличный судья', 'председательствующий')
ORDER BY winner_individual, ic.case_id;

-- динамика поступлений новых дел по кварталам и категориям (по дате первого производства)
WITH first_case_date AS (
    SELECT
        case_id,
        category_name,
        MIN(started_at) AS first_started_at
    FROM v_proceeding_stats
    WHERE track IN ('claim', 'order', 'special')
      AND started_at IS NOT NULL
    GROUP BY case_id, category_name
)
SELECT
    TO_CHAR(date_trunc('quarter', first_started_at), 'YYYY-"Q"Q') AS period_quarter,
    category_name,
    COUNT(*) AS cases_count
FROM first_case_date
GROUP BY date_trunc('quarter', first_started_at), category_name
ORDER BY date_trunc('quarter', first_started_at), category_name;

-- сравнение кассационных округов по среднему сроку рассмотрения в категории
SELECT
    district_name,
    category_name,
    COUNT(*) AS finished_cases,
    ROUND(AVG(duration_days), 1) AS avg_days
FROM v_proceeding_stats
WHERE current_effect = 'окончено'
  AND current_status NOT IN (
      'Заявление возвращено', 'В принятии заявления отказано',
      'Заявление о вынесении приказа возвращено', 'Отказано в принятии заявления о вынесении приказа',
      'Жалоба возвращена'
  )
  AND track = 'claim'
  AND district_name IS NOT NULL
GROUP BY district_name, category_name
ORDER BY category_name, avg_days ASC;

-- добавляем нового участника через процедуру (вставляет в person и individual)
CALL sp_add_individual(
    p_last_name => 'Соколов',
    p_first_name => 'Максим',
    p_middle_name => 'Дмитриевич',
    p_birth_date => '1993-08-17',
    p_inn => '660200000011',
    p_email => 'sokolov@example.ru',
    p_phone => '+79120000011'
);

SELECT p.person_id, i.last_name, i.first_name, i.birth_date, p.inn, p.email, p.phone
FROM person p
JOIN individual i ON i.person_id = p.person_id
WHERE p.inn = '660200000011';

-- обновляем email и телефон участника по ИНН (можно и по ФИО или person_id)
CALL sp_update_person_contact(
    p_inn => '660200000011',
    p_new_email => 'sokolov.new@example.ru',
    p_new_phone => '+79990000011'
);

SELECT person_id, inn, email, phone
FROM person
WHERE inn = '660200000011';

-- удаляем закрытое дело 8 (триггер проверит статус, каскад удалит документы и решения)
CALL sp_delete_closed_case(8);

-- проверка - дело 8 удалено, а карточка участника (person_id=7) сохранилась
SELECT COUNT(*) AS remaining_case_8 FROM court_case WHERE case_id = 8;
SELECT person_id, last_name, first_name FROM individual WHERE person_id = 7;

-- регистрируем судебный документ (через процедуру)
CALL sp_add_court_document(
    p_proceeding_id => 7,
    p_registration_no => 'ОПР-7-1',
    p_document_type => 'определение',
    p_title => 'Определение о назначении судебного заседания',
    p_document_date => '2026-11-10',
    p_judge_id => 1,
    p_operative_text => 'Назначить судебное заседание на 15.12.2026 в 10:00.'
);

SELECT d.document_id, d.registration_no, d.title, d.document_date, d.registered_at,
       i.last_name || ' ' || i.first_name AS signed_by_judge
FROM case_document d
JOIN act_signer s ON s.document_id = d.document_id
JOIN individual i ON i.person_id = s.judge_id
WHERE d.proceeding_id = 7;
