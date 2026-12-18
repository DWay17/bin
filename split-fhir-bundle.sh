#!/bin/env bash
# /cygdrive/c/Users/trichter/bin/fhir-bundle-split.sh
function add2fn () {
	IN="$1"
    # echo "add2fn IN $IN" >&2
	ADD="$2"
    # echo "add2fn ADD $ADD" >&2
	ADD2=$(echo "$ADD" | sed -Ee 's#[^A-Za-z0-9._-]#-#g')
    if [[ $IN == *"$ADD2"* ]] ; then
		OUT="${IN}";
	else
		OUT="${IN}-${ADD2}"
	fi
    # echo "add2fn OUT $OUT" >&2
	echo "$OUT"
}

function splt() {
	echo -ne "splt $1\t"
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
	# echo "FILENAME $FILENAME"
	DIRNAME=`dirname "$FILE"`
	# echo "DIRNAME $DIRNAME"
	EXT="${FILENAME##*.}"
	# echo "EXT $EXT"
	BASENAME=`basename -s "."$EXT "$FILENAME"`
	# echo "BASENAME $BASENAME"
	# return 1 if no file
	FILETYPE=$(file -b -- "$FILE")
	echo -ne "$FILETYPE\t"
    if [[ "$FILETYPE" != *"JSON"* ]]; then
        echo "no JSON"
        return 1
    fi
	# grep for bundle
    if ! grep -Eiq '"resourceType": ?"Bundle"' "$FILE" ; then
		echo "no bundle"
        return 1
    fi
	echo -n "found bundle "
	# split bundle into files
	declare -A COUNTR
	COUNT=0

	while read -r RESOURCE; do
		# increase COUNT
		((COUNT++))

		# get resourceType and id
		RTYPE=$(jq -r .resourceType <<< "$RESOURCE")
        case $RTYPE in
            OrganizationAffiliation|Organization|Endpoint)
                ;;
            Task)
                ;;
            Patient|Encounter|Provenance|Consent)
                ;;
            Condition|DiagnosticReport|Procedure|Observation)
                ;;
            null)
                # not a resource maybe a DELETE
                echo -ne "N"
                ;;
            *)
                echo -ne "RTYPE $RTYPE\t"
                echo "RESOURCE $RESOURCE"
                continue
        esac
		((COUNTR["$RTYPE"]++))

		RID=$(jq -r .id <<< "$RESOURCE")

		# create filename
		FNAME="${DIRNAME}/${BASENAME}_${COUNT}"
		FNAME=$(add2fn "$FNAME" "$RTYPE")
		FNAME="${FNAME}.json"

		echo "$RESOURCE" > "$FNAME"
		echo -n "."

	done < <(jq -c '.entry[] | .resource' "$FILE")
	echo
	echo "COUNT $COUNT"

	for VALUE in "${!COUNTR[@]}"; do
		echo "$VALUE ${COUNTR[$VALUE]}"
	done
	echo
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
# * pipe and call splt for each file 
# * or find files in STARTDIR with EXTENSION and call splt for each file
if [ "$#" -gt 0 ] ; then
    for FILE in "$@" ; do
        # echo "FILE $FILE"
        splt "$FILE"
    done
elif [ ! -t 0 ] ; then
    while IFS= read -r FILE; do
        # echo "FILE $FILE"
        splt "$FILE"
    done
else
    find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" |
    while IFS= read -r FILE; do
        # echo "FILE $FILE"
        splt "$FILE"
    done
fi

