#!/bin/env bash
# /cygdrive/c/Users/trichter/bin/remove_newer_dups.sh
# use find to get files with same name in different subfolders
# check for same content
# keep the oldest one and remove newer file

# MAXDEPTH
# STARTDIR
# EXT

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
    MAXDEPTH=5
fi
# check for empty and set default
if [ -z "$STARTDIR" ]; then
    STARTDIR="."
fi
# check for empty and set default
if [ -z "$EXTENSION" ]; then
    EXTENSION="*"
fi

echo "MAXDEPTH $MAXDEPTH"
echo "STARTDIR $STARTDIR"
echo "EXTENSION $EXTENSION"

OIFS="$IFS"
IFS=$'\n'

for f in $(find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" | sort | gawk '!seen[$0]++' ); do
    echo -n "check for file $f ... "
    # if filename ends with ~ skip
    if [[ "$f" == *~ ]]; then
        echo "skipping file (backup)"
        continue
    fi
    for g in $(find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "$(basename "$f")" | sort); do
        # echo -n "found for file $f also file $g"
        # echo -ne "\n\tfound also file $g ... "
        if [ "$f" != "$g" ]; then
            if cmp -s "$f" "$g"; then
                if [ "$f" -nt "$g" ]; then
                    echo "Removing newer duplicate: $f"
                    #rm "$f"
                    mv -v --backup=numbered "$f" "$f~"
                else
                    echo "Removing newer duplicate: $g"
                    #   rm "$g"
                    mv -v --backup=numbered "$g" "$g~"
                fi
            else
                echo "file $f and file $g are not equal"
            fi
        else
            true
            # echo "filename+path is the same"
        fi
    done
    echo ""
done
IFS="$OIFS"

