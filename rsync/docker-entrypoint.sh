#!/bin/sh
set -e

# Exit code 24 means some files vanished during the copy, which is normal for live data.
sync_files() {
    code=0
    /usr/bin/rsync -e "$1" -avzh /source/ $TARGET --delete --ignore-errors || code=$?
    if [ "$code" -eq 24 ]
    then
        echo "some files vanished during the copy, treating it as done"
    elif [ "$code" -ne 0 ]
    then
        echo "ERROR: rsync failed with code $code"
        exit "$code"
    fi
    echo "done"
}

if [ -z "$TARGET" ]
then
    exec "$@"
else
    if [ -z "$PRIVATE_KEY" ]
    then
        echo "syncing files to $TARGET"
        sync_files "ssh -o StrictHostKeyChecking=no"
    else
        echo "$PRIVATE_KEY" > /home/.ssh-private-key
        chmod 0600 /home/.ssh-private-key
        echo "using PRIVATE_KEY"

        echo "syncing files to $TARGET"
        sync_files "ssh -o StrictHostKeyChecking=no -i /home/.ssh-private-key"
    fi
fi
