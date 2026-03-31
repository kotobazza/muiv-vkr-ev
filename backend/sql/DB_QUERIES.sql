-- Активные выборы и количество голосов

SELECT 
    e.id,
    e.title,
    e.start_time,
    e.end_time,
    COUNT(DISTINCT v.id) as total_votes,
    COUNT(DISTINCT o.id) as total_options,
    COUNT(DISTINCT a.id) as total_appeals
FROM election e
LEFT JOIN vote v ON e.id = v.election_id
LEFT JOIN option o ON e.id = o.election_id
LEFT JOIN appeal a ON e.id = a.election_id
WHERE e.status = 'active'
GROUP BY e.id, e.title, e.start_time, e.end_time
ORDER BY e.start_time DESC;


-- Явка избирателей по факультетам для конкретного голосования

SELECT 
    f.name as faculty_name,
    ug.name as group_name,
    COUNT(DISTINCT u.id) as total_students,
    COUNT(DISTINCT v.id) as voted_count,
    ROUND(COUNT(DISTINCT v.id)::numeric / NULLIF(COUNT(DISTINCT u.id), 0) * 100, 2) as turnout_percentage
FROM faculty f
JOIN user_group ug ON f.id = ug.faculty_id
JOIN "user" u ON ug.id = u.group_id
LEFT JOIN vote v ON u.id = v.voter_id AND v.election_id = 'конкретный-election-id'
WHERE u.year = 2024 -- текущий год
GROUP BY f.name, ug.name
ORDER BY turnout_percentage DESC;


-- Топ-10 самых активных пользователей (по голосованиям и апелляциям)

SELECT 
    u.fio,
    u.email,
    u.year,
    COUNT(DISTINCT v.id) as votes_cast,
    COUNT(DISTINCT a.id) as appeals_filed,
    COUNT(DISTINCT v.id) + COUNT(DISTINCT a.id) as total_activity,
    MAX(v.created_at) as last_vote_date,
    MAX(a.created_at) as last_appeal_date
FROM "user" u
LEFT JOIN vote v ON u.id = v.voter_id
LEFT JOIN appeal a ON u.id = a.user_id
GROUP BY u.id, u.fio, u.email, u.year
HAVING COUNT(DISTINCT v.id) + COUNT(DISTINCT a.id) > 0
ORDER BY total_activity DESC
LIMIT 10;


-- Статистика создателей выборов

SELECT 
    u.fio as creator_name,
    COUNT(DISTINCT e.id) as elections_created,
    AVG(EXTRACT(EPOCH FROM (e.end_time - e.start_time))/3600) as avg_duration_hours,
    SUM(CASE WHEN e.status = 'completed' THEN 1 ELSE 0 END) as completed_elections,
    SUM(CASE WHEN e.status = 'cancelled' THEN 1 ELSE 0 END) as cancelled_elections
FROM "user" u
JOIN election e ON u.id = e.created_by
GROUP BY u.id, u.fio
ORDER BY elections_created DESC;


-- Распределение ролей по выборам

SELECT 
    e.title as election_title,
    r.name as role_name,
    COUNT(DISTINCT ur.user_id) as users_with_role,
    JSONB_ARRAY_LENGTH(r.abilities) as abilities_count,
    STRING_AGG(DISTINCT u.fio, ', ') as users_list
FROM election e
JOIN user_role ur ON e.id = ur.election_id
JOIN role r ON ur.role_id = r.id
JOIN "user" u ON ur.user_id = u.id
GROUP BY e.id, e.title, r.id, r.name, r.abilities
ORDER BY e.start_time DESC, users_with_role DESC;



-- Пользователи с несколькими ролями в одном голосовании

SELECT 
    u.fio,
    u.email,
    e.title,
    COUNT(DISTINCT r.id) as roles_count,
    STRING_AGG(r.name, ', ') as role_names
FROM "user" u
JOIN user_role ur ON u.id = ur.user_id
JOIN role r ON ur.role_id = r.id
JOIN election e ON ur.election_id = e.id
GROUP BY u.id, u.fio, u.email, e.id, e.title
HAVING COUNT(DISTINCT r.id) > 1
ORDER BY roles_count DESC;


-- Последние действия пользователей (Audit Log)

SELECT 
    u.fio as user_name,
    al.action,
    al.timestamp,
    al.details,
    CASE 
        WHEN al.related_vote_id IS NOT NULL THEN 'Vote'
        WHEN al.related_appeal_id IS NOT NULL THEN 'Appeal'
        WHEN al.related_session_id IS NOT NULL THEN 'Session'
        ELSE 'Other'
    END as related_object_type
FROM audit_log al
LEFT JOIN "user" u ON al.user_id = u.id
WHERE al.timestamp > NOW() - INTERVAL '7 days'
ORDER BY al.timestamp DESC
LIMIT 100;

-- Статистика сессий и активных пользователей

SELECT 
    DATE_TRUNC('hour', s.expires_at) as hour,
    COUNT(DISTINCT s.user_id) as unique_users,
    COUNT(s.id) as total_sessions,
    AVG(EXTRACT(EPOCH FROM (s.expires_at - s.created_at))/60) as avg_session_duration_minutes
FROM session s
WHERE s.expires_at > NOW()
GROUP BY DATE_TRUNC('hour', s.expires_at)
ORDER BY hour DESC;


-- Статистика апелляций по выборам и статусам

SELECT 
    e.title as election_title,
    a.status,
    COUNT(*) as appeals_count,
    COUNT(DISTINCT a.user_id) as unique_appellants,
    MIN(a.created_at) as first_appeal,
    MAX(a.created_at) as last_appeal,
    AVG(LENGTH(a.message)) as avg_message_length
FROM appeal a
JOIN election e ON a.election_id = e.id
GROUP BY e.id, e.title, a.status
ORDER BY e.start_time DESC, appeals_count DESC;


-- Полная статистика по кампусу

SELECT 
    c.name as campus_name,
    COUNT(DISTINCT f.id) as faculties_count,
    COUNT(DISTINCT ug.id) as groups_count,
    COUNT(DISTINCT u.id) as users_count,
    COUNT(DISTINCT CASE WHEN u.is_council_member THEN u.id END) as council_members,
    COUNT(DISTINCT e.id) as total_elections,
    COUNT(DISTINCT v.id) as total_votes,
    ROUND(AVG(u.year)) as avg_student_year
FROM campus c
LEFT JOIN faculty f ON c.id = f.campus_id
LEFT JOIN user_group ug ON f.id = ug.faculty_id
LEFT JOIN "user" u ON ug.id = u.group_id
LEFT JOIN election e ON c.id = e.created_by -- предполагая связь
LEFT JOIN vote v ON e.id = v.election_id
GROUP BY c.id, c.name
ORDER BY users_count DESC;


-- Временной анализ голосований

SELECT 
    EXTRACT(YEAR FROM start_time) as year,
    EXTRACT(MONTH FROM start_time) as month,
    COUNT(*) as elections_count,
    SUM(COUNT(DISTINCT v.id)) OVER (ORDER BY EXTRACT(YEAR FROM start_time), EXTRACT(MONTH FROM start_time)) as running_total_votes,
    AVG(COUNT(DISTINCT v.id)) OVER (ORDER BY EXTRACT(YEAR FROM start_time), EXTRACT(MONTH FROM start_time) ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) as moving_avg_votes
FROM election e
LEFT JOIN vote v ON e.id = v.election_id
GROUP BY EXTRACT(YEAR FROM start_time), EXTRACT(MONTH FROM start_time)
ORDER BY year DESC, month DESC;











