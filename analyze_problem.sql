-- Анализ проблемной таблицы _document1093
-- Выполните эти запросы на сервере PostgreSQL для диагностики

-- 1. Размер таблицы и индексов
SELECT 
    schemaname,
    tablename,
    pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) as total_size,
    pg_size_pretty(pg_relation_size(schemaname||'.'||tablename)) as table_size,
    pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename) - pg_relation_size(schemaname||'.'||tablename)) as indexes_size
FROM pg_tables 
WHERE tablename = '_document1093';

-- 2. Количество строк в таблице
SELECT 
    schemaname,
    tablename,
    n_tup_ins as inserts,
    n_tup_upd as updates,
    n_tup_del as deletes,
    n_live_tup as live_tuples,
    n_dead_tup as dead_tuples,
    last_vacuum,
    last_autovacuum,
    last_analyze,
    last_autoanalyze
FROM pg_stat_user_tables 
WHERE relname = '_document1093';

-- 3. Структура таблицы (типы данных и размеры)
SELECT 
    column_name,
    data_type,
    character_maximum_length,
    is_nullable,
    column_default
FROM information_schema.columns 
WHERE table_name = '_document1093' 
ORDER BY ordinal_position;

-- 4. Проверка на большие текстовые поля
SELECT 
    column_name,
    data_type,
    character_maximum_length,
    CASE 
        WHEN data_type IN ('text', 'character varying', 'character') THEN 'TEXT_FIELD'
        WHEN data_type IN ('bytea') THEN 'BINARY_FIELD'
        ELSE 'OTHER'
    END as field_type
FROM information_schema.columns 
WHERE table_name = '_document1093' 
    AND data_type IN ('text', 'character varying', 'character', 'bytea')
ORDER BY character_maximum_length DESC NULLS LAST;

-- 5. Статистика по самым большим значениям в текстовых полях
-- (выполните только если таблица не слишком большая)
SELECT 
    '_fld28120' as field_name,
    MAX(LENGTH(_fld28120::text)) as max_length,
    AVG(LENGTH(_fld28120::text)) as avg_length
FROM public._document1093 
WHERE _fld28120 IS NOT NULL
UNION ALL
SELECT 
    '_fld28121' as field_name,
    MAX(LENGTH(_fld28121::text)) as max_length,
    AVG(LENGTH(_fld28121::text)) as avg_length
FROM public._document1093 
WHERE _fld28121 IS NOT NULL
UNION ALL
SELECT 
    '_fld28122' as field_name,
    MAX(LENGTH(_fld28122::text)) as max_length,
    AVG(LENGTH(_fld28122::text)) as avg_length
FROM public._document1093 
WHERE _fld28122 IS NOT NULL
UNION ALL
SELECT 
    '_fld28123' as field_name,
    MAX(LENGTH(_fld28123::text)) as max_length,
    AVG(LENGTH(_fld28123::text)) as avg_length
FROM public._document1093 
WHERE _fld28123 IS NOT NULL
UNION ALL
SELECT 
    '_fld28127' as field_name,
    MAX(LENGTH(_fld28127::text)) as max_length,
    AVG(LENGTH(_fld28127::text)) as avg_length
FROM public._document1093 
WHERE _fld28127 IS NOT NULL
UNION ALL
SELECT 
    '_fld28128' as field_name,
    MAX(LENGTH(_fld28128::text)) as max_length,
    AVG(LENGTH(_fld28128::text)) as avg_length
FROM public._document1093 
WHERE _fld28128 IS NOT NULL
UNION ALL
SELECT 
    '_fld28129' as field_name,
    MAX(LENGTH(_fld28129::text)) as max_length,
    AVG(LENGTH(_fld28129::text)) as avg_length
FROM public._document1093 
WHERE _fld28129 IS NOT NULL;

-- 6. Проверка на TOAST таблицы (большие значения)
SELECT 
    schemaname,
    tablename,
    pg_size_pretty(pg_total_relation_size(schemaname||'.'||tablename)) as toast_size
FROM pg_tables 
WHERE tablename LIKE '%_document1093%' AND tablename != '_document1093';

-- 7. Активные соединения и их использование памяти
SELECT 
    pid,
    usename,
    application_name,
    client_addr,
    state,
    query_start,
    state_change,
    LEFT(query, 100) as query_preview
FROM pg_stat_activity 
WHERE state = 'active' 
    AND query NOT LIKE '%pg_stat_activity%'
ORDER BY query_start;