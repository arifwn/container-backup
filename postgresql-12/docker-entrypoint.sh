#!/bin/bash
set -e

# Writes to a temporary file first, so a failed dump never replaces the last good one.
dump_database() {
    local db="$1"
    echo "dumping database $db"
    if /usr/bin/pg_dump -U "$USER" -h "$HOST" -p "$PORT" -Fc "$db" > "$db.backup.partial"; then
        mv "$db.backup.partial" "$db.backup"
    else
        rm -f "$db.backup.partial"
        echo "ERROR: dump of $db failed, $db.backup was not updated"
        return 1
    fi
}

if [ -z "$DBNAME" ]
then
    exec "$@"
else
    export PGPASSFILE=/home/.pgpass
    echo "$HOST:$PORT:*:$USER:$PASSWORD" > /home/.pgpass
    chmod 0600 /home/.pgpass

    if [ "$DBNAME" == "ALL" ]
    then
        failed=""
        databases=$(/usr/bin/psql -U "$USER" -d postgres -h "$HOST" -p "$PORT" -q -t -c "SELECT datname from pg_database")
        for db in $databases; do
            if [[ "$db" != "template1" ]] && [[ "$db" != "template0" ]] ; then
                dump_database "$db" || failed="$failed $db"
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
