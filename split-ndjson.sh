#!/bin/env bash
# /cygdrive/c/Users/trichter/bin/ndjson-split.sh

#function splitf() { # not POSIX
function splitf() {
    FILE="$1"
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
    FILENAME=`basename "$FILE"`
    echo "FILENAME $FILENAME"
    DIRNAME=`dirname "$FILE"`
    echo "DIRNAME $DIRNAME"
    EXT="${FILENAME##*.}"
    echo "EXT $EXT"
    BASENAME=`basename -s "."$EXT "$FILENAME"`
    echo "BASENAME $BASENAME"
    # skik if ext != ndjson
    if [ "$EXT" != "ndjson" ] ; then
        echo "skipping $FILE"
        return
    fi
    lineNumbers=$(wc -l "$FILE" | sed -Ee 's# .*##g')
    echo "lineNumbers $lineNumbers"
    len=${#lineNumbers}
    echo "len $len"
    echo split --lines=1 --elide-empty-files --verbose --numeric-suffixes \
    --additional-suffix=.json --suffix-length=$len "$FILE" "$DIRNAME/""$BASENAME."
    split --lines=1 --elide-empty-files --verbose --numeric-suffixes \
    --additional-suffix=.json --suffix-length=$len "$FILE" "$DIRNAME/""$BASENAME."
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
    EXTENSION="ndjson"
fi

#
# take file names from
# * commandline or
# * pipe and call for each file
# * or find files in STARTDIR with EXTENSION and call for each file
if [ "$#" -gt 0 ] ; then
    for FILE in "$@" ; do
        echo "FILE $FILE"
        splitf "$FILE"
    done
    elif [ ! -t 0 ] ; then
    while IFS= read -r FILE; do
        echo "FILE $FILE"
        splitf "$FILE"
    done
else
    find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" |
    while IFS= read -r FILE; do
        echo "FILE $FILE"
        splitf "$FILE"
    done
fi
