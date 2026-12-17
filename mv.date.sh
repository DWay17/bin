#!/bin/env bash

function dosmtg {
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
    EXT="${FILE##*.}"
    echo "EXT $EXT"
    BASENAME=`basename -s "."$EXT "$FILE"`
    echo "BASENAME $BASENAME"
    # skip if file has timestamp
    if [[ "$FILENAME" =~ \.[0-9]{14}\. ]]; then
        echo "skipping $FILE (already has timestamp)"
        return 1
    fi
    if [ -f "$FILE" ]; then
        s1=`ls -d --full-time -- "$FILE" | gawk '{print $6 "T" $7}'`
        #echo $s1
        s2=`date -d "$s1" +%Y%m%d%H%M%S`
        #echo $s2
        newName=`echo $FILENAME | sed -e "s/\.\([^.]*\)$/.$s2.\1/g"`
        #echo $newName
        mv -v "$FILE" "$newName"
        #touch "$FILENAME"
        elif [ -d "$FILE" ] ; then
        s1=`ls -d --full-time -- "$FILE" | gawk '{print $6 "T" $7}'`
        #echo $s1
        s2=`date -d "$s1" +%Y%m%d%H%M%S`
        #echo $s2
        # newName=$(`echo $FILE | sed -Ee "s#\.([^.]*)/?$#.$s2.\1#g"`)
        newName="$DIRNAME/$BASENAME.$s2.$EXT"
        echo $newName
        if [ -d "$newName" ] ; then
            echo "dir exists"
        else
            cp -rv "$FILE" "$newName"
        fi
        #touch "$FILE"
    else
        echo "doesn't exist: "$FILE
    fi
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
    EXTENSION="*"
fi



# take file names from
# * commandline or
# * pipe and call for each file
# * or find files in STARTDIR with EXTENSION and call for each file
if [ "$#" -gt 0 ] ; then
    for FILE in "$@" ; do
        # echo "FILE $FILE"
        dosmtg "$FILE"
    done
    elif [ ! -t 0 ] ; then
    while IFS= read -r FILE; do
        # echo "FILE $FILE"
        dosmtg "$FILE"
    done
else
    find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" |
    while IFS= read -r FILE; do
        # echo "FILE $FILE"
        dosmtg "$FILE"
    done
fi
