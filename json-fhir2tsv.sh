#!/bin/env bash

function convCall() {
    BASENAME="$1"
    FT="$2"
    # echo "BN $BASENAME"
    # echo "FT $FT"
    case $FT in
        Endpoint)
            if grep -E 'resourceType": ?"Endpoint' "$BASENAME.json" > /dev/null ; then
                json-endpoint2tsv.jq < "$BASENAME.json" > "$BASENAME.tsv"
                touch -r "$BASENAME.json" "$BASENAME.tsv"
            else
                echo "fount no resourceType Endpoint"
            fi
            ;;
        OrganizationAffiliation)
            if grep -E 'resourceType": ?"OrganizationAffiliation' "$BASENAME.json" > /dev/null ; then
                json-affiliation2tsv.jq < "$BASENAME.json" > "$BASENAME.tsv"
                touch -r "$BASENAME.json" "$BASENAME.tsv"
            else
                echo "fount no resourceType OrganizationAffiliation"
            fi
            ;;
        Organization)
            if grep -E 'resourceType": ?"Organization' "$BASENAME.json" > /dev/null ; then
                json-organization2tsv.jq < "$BASENAME.json" > "$BASENAME.tsv"
                touch -r "$BASENAME.json" "$BASENAME.tsv"
            else
                echo "fount no resourceType Organization"
            fi
            ;;
        Task)
            if grep -E 'resourceType": ?"Task' "$BASENAME.json" > /dev/null ; then
                json-task2tsv.jq < "$BASENAME.json" > "$BASENAME.tsv"
                touch -r "$BASENAME.json" "$BASENAME.tsv"
            else
                echo "fount no resourceType Task"
            fi
            ;;
        *)
            echo "unknown type $FT"
            ;;
    esac

}

function convert() {
    echo -ne "convert $1\t"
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
    # echo -ne "$FILETYPE\t"
    if [[ "$FILETYPE" != *"JSON"* ]]; then
        echo "no JSON"
        return 1
    fi
    BN=$(basename "$FILE" .json)
    echo -ne "check BASENAME=$BASENAME\t"
    #ls -1 "$BASENAME"*
    cnt=$(ls -1 "$BN".json "$BN".tsv 2>/dev/null | wc -l)
    echo -ne "found $cnt\t"
    if [ $cnt -eq 2 ] ; then
    	# test for empty file
        if [ ! -s "$BN".tsv ] ; then
            echo -ne "empty tsv file\t"
        else
            echo "skip tsv exists"
            return 1
        fi
    fi
	echo -ne "convert\t"
	#json-task2tsv.jq < "$BASENAME.json" > "$BASENAME.tsv"
	RESTYPE_BY_FILENAME=$(echo "$BASENAME" | sed -Ee 's#_.*##g')
	# if RESTYPE_BY_FILENAME empty grep for resourceType
	if [ -z "$RESTYPE_BY_FILENAME" ] ; then
		RESTYPE_BY_FILENAME=$(grep -E '"resourceType" ?: ?"[^"]+"' "$FILE" | \
		  sed -Ee 's/.*"resourceType": ?"([^"]+)".*/\1/g')
	fi
	echo -ne "RESTYPE_BY_FILENAME=$RESTYPE_BY_FILENAME\t"
	case $RESTYPE_BY_FILENAME in
		Endpoint|OrganizationAffiliation|Organization|Task)
			convCall "$BASENAME" "$RESTYPE_BY_FILENAME"
			;;
		*)
			echo -ne "unknown type (by filename) $RESTYPE_BY_FILENAME -> grep in file for resourceType\t"
            # set -vx
			# RESTYPE_BY_RES=$(grep -E '"resourceType" ?: ?"[^"]+"' "$FILE" | \
			#   sed -Ee 's/.*"resourceType": ?"([^"]+)".*/\1/g')
            # set +vx
			# echo -ne "RESTYPE_BY_RES=$RESTYPE_BY_RES\t"
            CNT_RT=$(jq . < "$FILE" | grep '"resourceType"' | wc -l)
            RTYPE=$(jq -r .resourceType "$FILE")
            echo -ne "cnt $CNT_RT topmost $RTYPE\t"
            case $RTYPE in
            	Bundle)
            		RTYPES=$(jq . < "$BASENAME.json" | grep resourceType | grep -v '"Bundle"' | sort | uniq -c)
            		case $(echo "$RTYPES" | wc -l) in
            			0)
            				echo "hä"
            				;;
            			1)
            				RESTYPE_BY_RES=""
            				convCall "$BASENAME" "$RTYPES"
            				;;
            			*)
            				echo "to many resourceTypes"
            				echo "$RTYPES"
            				;;
            		esac
            		;;
            	*)
            		convCall "$BASENAME" "$RTYPE"
            		;;
        	esac
			;;
	esac
	#ls -1 "$BASENAME"*
    echo
}

# if [ "$#" -gt 0 ] ; then
#     convert "$@"
# else
#     for F in $(ls -1 {Endpoint,OrganizationAffiliation,Organization}*.json | gawk '!seen[$0]++' ) ; do
#         convert "$F"
#     done
# fi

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

FI_RT="-regextype posix-extended"
FI_IREG_NF="(Endpoint|OrganizationAffiliation|Organization).*"
FI_IREG=".*${FI_IREG_NF}\.${EXTENSION}"

# 
# take file names from 
# * commandline or 
# * pipe and call for each file 
# * or find files in STARTDIR with EXTENSION and call for each file
if [ "$#" -gt 0 ] ; then
    for FILE in "$@" ; do
        convert "$FILE"
    done
elif [ ! -t 0 ] ; then
    while IFS= read -r FILE; do
        convert "$FILE"
    done
else
    find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" |
    while IFS= read -r FILE; do
        convert "$FILE"
    done
fi


