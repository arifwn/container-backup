#!/bin/bash
set -e
set -o pipefail

SINGLE_TRANSACTION_OPT=""
if [[ "$USE_SINGLE_TRANSACTION" == "true" || "$USE_SINGLE_TRANSACTION" == "1" || "$USE_SINGLE_TRANSACTION" == "yes" ]]; then
    SINGLE_TRANSACTION_OPT="--single-transaction"
fi

NO_TABLESPACES_OPT="--no-tablespaces"

COLUMN_STATISTICS_OPT=""
if [[ "$NO_COLUMN_STATISTICS" == "true" || "$NO_COLUMN_STATISTICS" == "1" || "$NO_COLUMN_STATISTICS" == "yes" ]]; then
    COLUMN_STATISTICS_OPT="--column-statistics=0"
fi

BINLOG_POSITION_OPT=""
if [[ "$BACKUP_BINLOG_POSITION" == "true" || "$BACKUP_BINLOG_POSITION" == "1" || "$BACKUP_BINLOG_POSITION" == "yes" ]]; then
    if [[ "$USE_SOURCE_DATA" == "true" || "$USE_SOURCE_DATA" == "1" || "$USE_SOURCE_DATA" == "yes" ]]; then
        BINLOG_POSITION_OPT="--source-data=2"
    else
        BINLOG_POSITION_OPT="--master-data=2"
    fi
fi

# Tables to skip, as "db.table" separated by spaces or commas.
IGNORE_TABLE_OPTS=()
for table in ${IGNORE_TABLES//,/ }; do
    IGNORE_TABLE_OPTS+=("--ignore-table=$table")
done

# A view whose tables are gone stops mysqldump before the remaining tables are saved.
# Views hold no data, so list them here to be skipped.
broken_views() {
    local db="$1" view error
    MYSQL_PWD="$PASSWORD" mysql --host="$HOST" --port="$PORT" "-u$USER" -N -B \
        -e "SELECT table_name FROM information_schema.views WHERE table_schema = '$db'" |
    while IFS= read -r view; do
        [[ " ${IGNORE_TABLES//,/ } " == *" $db.$view "* ]] && continue
        error=$(MYSQL_PWD="$PASSWORD" mysql --host="$HOST" --port="$PORT" "-u$USER" \
            -e "SHOW FIELDS FROM \`$db\`.\`$view\`" < /dev/null 2>&1 > /dev/null) || true
        [[ "$error" == *"ERROR 1356"* ]] && echo "$view"
    done
    return 0
}

# Writes to a temporary file first, so a failed dump never replaces the last good one.
dump_database() {
    local db="$1" view
    local view_opts=()
    while IFS= read -r view; do
        [ -z "$view" ] && continue
        echo "WARNING: skipping broken view $db.$view"
        view_opts+=("--ignore-table=$db.$view")
    done <<< "$(broken_views "$db")"
    local opts=(--max_allowed_packet=1073741824 $SINGLE_TRANSACTION_OPT $NO_TABLESPACES_OPT $COLUMN_STATISTICS_OPT --routines --triggers --events $BINLOG_POSITION_OPT "${IGNORE_TABLE_OPTS[@]}" "${view_opts[@]}" --host "$HOST" --port "$PORT" "-u$USER")

    echo "running mysqldump ${opts[*]} $db > $db.sql.gz"
    if mysqldump "${opts[@]}" "-p$PASSWORD" "$db" | gzip -c > "$db.sql.gz.partial"; then
        mv "$db.sql.gz.partial" "$db.sql.gz"
    else
        rm -f "$db.sql.gz.partial"
        echo "ERROR: dump of $db failed, $db.sql.gz was not updated"
        return 1
    fi
}

if [ -z "$DBNAME" ]
then
    exec "$@"
else
    if [ "$DBNAME" == "ALL" ]
    then
        failed=""
        databases=$(mysql --host="$HOST" --port="$PORT" "-u$USER" "-p$PASSWORD" -e "SHOW DATABASES;")
        for db in $databases; do
            if [[ " ${IGNORE_DATABASES//,/ } " == *" $db "* ]]; then
                    echo "skipping database $db"
            elif [[ "$db" != "information_schema" ]] && [[ "$db" != "performance_schema" ]] && [[ "$db" != "mysql" ]] && [[ "$db" != "sys" ]] && [[ "$db" != "Database" ]] ; then
                    dump_database "$db" || failed="$failed $db"

                    if [ -z "$SLEEP_DELAY" ]
                    then
                        echo ""
                    else
                        echo "Sleeping for $SLEEP_DELAY seconds"
                        sleep "$SLEEP_DELAY"
                    fi
            fi
        done

        if [ -n "$failed" ]
        then
            echo "FAILED databases:$failed"
            exit 1
        fi
    else
        dump_database "$DBNAME"
    fi
    echo "done"
fi
