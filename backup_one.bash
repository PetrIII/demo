#!/bin/bash
set -euo pipefail

# Список БД для логического бэкапа
DB_NAMES_5433=(MH_CFR_WRK)

# Параметры подключения (порт по умолчанию 5432)
DB_HOST="192.168.210.92"
DB_PORT="${DB_PORT:-5432}"
DB_USER="postgres"
DB_PASS="postgres"

# Параметры для работы с большими таблицами
PG_DUMP_OPTIONS="--format=custom --compress=9 --no-owner --no-privileges"
# Ограничиваем размер буфера для избежания ошибок памяти
export PGOPTIONS="-c work_mem=256MB -c maintenance_work_mem=1GB"

# Функция для создания бэкапа с обработкой ошибок
create_backup() {
    local db_name="$1"
    local backup_file="$2"
    local max_retries=3
    local retry_count=0
    
    while [ $retry_count -lt $max_retries ]; do
        echo "Попытка создания бэкапа ${db_name} (попытка $((retry_count + 1))/$max_retries)..."
        
        if PGPASSWORD="${DB_PASS}" pg_dump \
            ${PG_DUMP_OPTIONS} \
            --host="${DB_HOST}" \
            --port="${DB_PORT}" \
            --username="${DB_USER}" \
            --dbname="${db_name}" \
            --exclude-table-data="public._inforg52258" \
            --file="${backup_file}"; then
            echo "Бэкап ${db_name} создан успешно: ${backup_file}"
            return 0
        else
            retry_count=$((retry_count + 1))
            if [ $retry_count -lt $max_retries ]; then
                echo "Ошибка при создании бэкапа. Повторная попытка через 30 секунд..."
                sleep 30
            else
                echo "Не удалось создать бэкап ${db_name} после $max_retries попыток"
                return 1
            fi
        fi
    done
}

# Функция для создания бэкапа проблемной таблицы отдельно
create_problematic_table_backup() {
    local db_name="$1"
    local backup_dir="$2"
    local date="$3"
    
    echo "Создание отдельного бэкапа для проблемной таблицы _document1093..."
    
    # Создаем бэкап только структуры таблицы
    local structure_file="${backup_dir}/${db_name}-structure-${date}.sql"
    PGPASSWORD="${DB_PASS}" pg_dump \
        --format=plain \
        --host="${DB_HOST}" \
        --port="${DB_PORT}" \
        --username="${DB_USER}" \
        --dbname="${db_name}" \
        --schema-only \
        --table="public._document1093" \
        --file="${structure_file}"
    
    echo "Структура таблицы _document1093 сохранена: ${structure_file}"
    
    # Пытаемся создать бэкап данных с минимальными настройками памяти
    local data_file="${backup_dir}/${db_name}-data-${date}.sql"
    export PGOPTIONS="-c work_mem=64MB -c maintenance_work_mem=512MB"
    
    if PGPASSWORD="${DB_PASS}" pg_dump \
        --format=plain \
        --host="${DB_HOST}" \
        --port="${DB_PORT}" \
        --username="${DB_USER}" \
        --dbname="${db_name}" \
        --data-only \
        --table="public._document1093" \
        --file="${data_file}"; then
        echo "Данные таблицы _document1093 сохранены: ${data_file}"
    else
        echo "Не удалось создать бэкап данных таблицы _document1093"
        echo "Рекомендуется проверить размер таблицы и рассмотреть возможность архивации старых данных"
    fi
}

for i in "${DB_NAMES_5433[@]}"; do
  # Каталог и имя файла бэкапа
  BACKUP_DIR="/mnt/FILES_VOL/pg_dumps/${i}"
  DATE="$(date +%Y%m%d-%H%M%S)"
  BACKUP_FILE="${BACKUP_DIR}/${i}-${DATE}.dump"

  # Создать каталог, если нет
  install -d -m 700 "${BACKUP_DIR}"

  # Создание основного бэкапа
  echo "Создание бэкапа базы ${i}..."
  
  if create_backup "${i}" "${BACKUP_FILE}"; then
    echo "Основной бэкап ${i} создан: ${BACKUP_FILE}"
  else
    echo "Ошибка при создании основного бэкапа. Пытаемся создать бэкап без проблемной таблицы..."
    
    # Создаем бэкап без проблемной таблицы
    BACKUP_FILE_NO_PROBLEM="${BACKUP_DIR}/${i}-no-problem-table-${DATE}.dump"
    
    if PGPASSWORD="${DB_PASS}" pg_dump \
        ${PG_DUMP_OPTIONS} \
        --host="${DB_HOST}" \
        --port="${DB_PORT}" \
        --username="${DB_USER}" \
        --dbname="${i}" \
        --exclude-table-data="public._inforg52258" \
        --exclude-table-data="public._document1093" \
        --file="${BACKUP_FILE_NO_PROBLEM}"; then
        echo "Бэкап ${i} без проблемной таблицы создан: ${BACKUP_FILE_NO_PROBLEM}"
        
        # Создаем отдельный бэкап проблемной таблицы
        create_problematic_table_backup "${i}" "${BACKUP_DIR}" "${DATE}"
    else
        echo "Критическая ошибка: не удалось создать бэкап базы ${i}"
        exit 1
    fi
  fi

  # Удаление бэкапов старше 7 дней
  echo "Удаление старых бэкапов..."
  find "${BACKUP_DIR}" -type f -name "${i}-*.dump" -mtime +7 -delete
  find "${BACKUP_DIR}" -type f -name "${i}-*.sql" -mtime +7 -delete
  echo "Очистка завершена"
done

echo "Все операции завершены успешно!"