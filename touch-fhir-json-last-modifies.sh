#!/bin/env bash
# touch-json-last-modifies.sh

function tch {
    FILE="$1"
    echo -ne "func touch for FILE $FILE\t"
    # check for file
    if [ ! -f "$FILE" ]; then
        # check for char * at name end remove and check again
        if [[ "$FILE" == *"*" ]]; then
            echo -ne "found * \t"
            FILE="${FILE%\*}"
            echo -ne "check for file $FILE\t"
            if [ ! -f "$FILE" ]; then
                echo "skipping $FILE (not a file)"
                return 1
            fi
        else
            echo "skipping $FILE (not a file)"
            return 1
        fi
    fi
    FILETYPE=$(file -b -- "$FILE")
    echo -ne "$FILETYPE\t"
    if [[ "$FILETYPE" != *"JSON"* ]]; then
        echo "skipping file $FILE (not JSON -> $FILETYPE)"
        return 1
    fi
    #
    RTYPE=$(jq -r .resourceType "$FILE")
    case "$RTYPE" in
        Bundle)
            echo -ne "got Bundle\t"
            TS=$(jq -r .timestamp "$FILE")
        ;;
        *)
            # count lastUpdated authoredOn print hits and skip if more then 1 hit each
            echo -ne "got $RTYPE\t"
            CNT_LU=$(jq . "$FILE" | grep lastUpdated | wc -l)
            CNT_AO=$(jq . "$FILE" | grep authoredOn | wc -l)
            echo -ne "CNT_LU $CNT_LU CNT_AO $CNT_AO\t"
            if [ $CNT_LU -gt 1 ]; then
                echo "more then 1 lastUpdated found in $FILE"
                return 1
            fi
            if [ $CNT_AO -gt 1 ]; then
                echo "more then 1 authoredOn found in $FILE"
                return 1
            fi
            # get timestamp from meta.lastUpdated or if not exists from meta.authoredOn
            if [ $CNT_LU -eq 1 ]; then
                TS=$(jq -r .meta.lastUpdated "$FILE")
                elif [ $CNT_AO -eq 1 ]; then
                TS=$(jq -r .meta.authoredOn "$FILE")
            else
                echo "no lastUpdated or authoredOn found in $FILE"
                return 1
            fi
        ;;
    esac
    # echo "touching $FILE with timestamp $TS"
    echo "use timestamp $TS"
    touch -d "$TS" "$FILE"
    # ls -l "$FILE"
}

while getopts "m:s:e:" option; do
    case $option in
        m)
            MAXDEPTH="$OPTARG"
        ;;
        s)
            STARTDIR="$OPTARG"
        ;;
        e)
            EXTENSION="$OPTARG"
        ;;
        # help ? h
        h|\?)
            echo "Usage: $0 [-m maxdepth] [-s startdir] [-e ext]"
            echo "  -m maxdepth: maximum depth for find (default: 5)"
            echo "  -s startdir: starting directory for find (default: .)"
            echo "  -e ext: file extension to search for (default: *)"
            exit 0
        ;;
        :)
        ;;
    esac
done

# check for empty and set default
if [ -z "$MAXDEPTH" ]; then
    MAXDEPTH=1
fi
# check for empty and set default
if [ -z "$STARTDIR" ]; then
    STARTDIR="."
fi
# check for empty and set default
if [ -z "$EXTENSION" ]; then
    EXTENSION="json"
fi

#
# take file names from
# * commandline or
# * pipe and call for each file
# * or find files in STARTDIR with EXTENSION and call for each file
if [ "$#" -gt 0 ] ; then
    for FILE in "$@" ; do
        #echo "FILE $FILE"
        tch "$FILE"
    done
    elif [ ! -t 0 ] ; then
    while IFS= read -r FILE; do
        #echo "FILE $FILE"
        tch "$FILE"
    done
else
    find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" |
    while IFS= read -r FILE; do
        #echo "FILE $FILE"
        tch "$FILE"
    done
fi

