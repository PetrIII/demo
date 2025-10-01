#!/bin/bash

# Скрипт для проверки конфигурации PostgreSQL
# Выполните на сервере PostgreSQL

DB_HOST="192.168.210.92"
DB_PORT="5432"
DB_USER="postgres"
DB_PASS="postgres"

echo "=== Анализ конфигурации PostgreSQL ==="
echo

# 1. Проверка основных параметров памяти
echo "1. Параметры памяти PostgreSQL:"
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -c "
SELECT name, setting, unit, context, short_desc 
FROM pg_settings 
WHERE name IN (
    'shared_buffers', 
    'work_mem', 
    'maintenance_work_mem', 
    'effective_cache_size',
    'max_connections',
    'temp_buffers',
    'wal_buffers'
) 
ORDER BY name;"

echo
echo "2. Проверка доступной памяти системы:"
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -c "
SELECT 
    'Total RAM' as parameter,
    pg_size_pretty((SELECT setting::bigint * 1024 * 1024 FROM pg_settings WHERE name = 'shared_buffers')) as value
UNION ALL
SELECT 
    'Work Memory per connection',
    pg_size_pretty((SELECT setting::bigint * 1024 FROM pg_settings WHERE name = 'work_mem'))
UNION ALL
SELECT 
    'Max connections',
    (SELECT setting FROM pg_settings WHERE name = 'max_connections')
UNION ALL
SELECT 
    'Total work memory (max_connections * work_mem)',
    pg_size_pretty((SELECT setting::bigint * 1024 * (SELECT setting::bigint FROM pg_settings WHERE name = 'max_connections') FROM pg_settings WHERE name = 'work_mem'));"

echo
echo "3. Проверка текущих активных соединений:"
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -c "
SELECT 
    count(*) as total_connections,
    count(*) FILTER (WHERE state = 'active') as active_connections,
    count(*) FILTER (WHERE state = 'idle') as idle_connections,
    count(*) FILTER (WHERE state = 'idle in transaction') as idle_in_transaction
FROM pg_stat_activity;"

echo
echo "4. Проверка использования памяти процессами PostgreSQL:"
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -c "
SELECT 
    pid,
    usename,
    application_name,
    state,
    pg_size_pretty(pg_backend_memory_contexts()::bigint) as memory_usage
FROM pg_stat_activity 
WHERE state = 'active' 
ORDER BY pg_backend_memory_contexts() DESC;"

echo
echo "5. Проверка настроек pg_dump:"
echo "Проверьте переменные окружения:"
echo "PGOPTIONS: ${PGOPTIONS:-не установлена}"
echo "PGPASSWORD: ${PGPASSWORD:+установлена}"
echo

echo "6. Рекомендации по настройке памяти:"
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d postgres -c "
WITH memory_analysis AS (
    SELECT 
        (SELECT setting::bigint FROM pg_settings WHERE name = 'work_mem') as current_work_mem,
        (SELECT setting::bigint FROM pg_settings WHERE name = 'max_connections') as max_conn,
        (SELECT setting::bigint FROM pg_settings WHERE name = 'shared_buffers') as shared_buff
)
SELECT 
    'Текущая work_mem' as parameter,
    pg_size_pretty(current_work_mem * 1024) as value,
    CASE 
        WHEN current_work_mem < 64 THEN 'СЛИШКОМ МАЛО для больших таблиц'
        WHEN current_work_mem > 256 THEN 'ВОЗМОЖНО ИЗБЫТОЧНО'
        ELSE 'НОРМАЛЬНО'
    END as recommendation
FROM memory_analysis
UNION ALL
SELECT 
    'Максимальная память для pg_dump',
    pg_size_pretty(current_work_mem * 1024 * max_conn),
    CASE 
        WHEN current_work_mem * max_conn > 2048 THEN 'РИСК ПЕРЕПОЛНЕНИЯ ПАМЯТИ'
        ELSE 'БЕЗОПАСНО'
    END
FROM memory_analysis;"