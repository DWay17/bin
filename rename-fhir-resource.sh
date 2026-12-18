#!/bin/env bash
# /cygdrive/c/Users/trichter/bin/fhir-resource-rename.sh
function add2fn () {
    IN="$1"
    # echo "add2fn  IN $IN" >&2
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

function rnmr () {
    # echo -ne "rnmr $1\t"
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
        echo " no JSON"
        return 1
    fi
    CNT_RT=$(jq . < "$FILE" | grep '"resourceType"' | wc -l)
    # accept only 1 resourceType
    RTYPE=$(jq -r .resourceType "$FILE")
    if [ $CNT_RT -ge 2 ]; then
        echo " found $CNT_RT resourceTypes (topmost type $RTYPE)"
        return 1
    fi
    if [ $CNT_RT -eq 0 ]; then
        echo " found $CNT_RT resourceTypes ... no FHIR?"
        return 1
    fi
    # echo "NEWFILENAME $NEWFILENAME"
    NEWFILENAME_UNMOD="${DIRNAME}/${BASENAME}"
    NEWFILENAME="${DIRNAME}/${BASENAME}"
    #echo "NEWFILENAME $NEWFILENAME"
    # add RTYPE in not already in NEWFILENAME
    #NEWFILENAME=$(add2fn "$NEWFILENAME" "$RTYPE")
    # echo "NEWFILENAME $NEWFILENAME"
    case "$RTYPE" in
        Task)
            # echo "found resourceType $RTYPE"
            META_PROFILE=$(jq -r .meta.profile[0] "$FILE" | sed -Ee 's#.*\/([^/]+)$#\1#g')
            # echo "META_PROFILE $META_PROFILE"
            # echo "NEWFILENAME $NEWFILENAME"
            NEWFILENAME=$(add2fn "$NEWFILENAME" "$META_PROFILE")
            MESSAGE_NAME=$(jq -r '.input[] | select(.type.coding[].code == "message-name") | .valueString' "$FILE")
            # echo "MESSAGE_NAME $MESSAGE_NAME"
            NEWFILENAME=$(add2fn "$NEWFILENAME" "$MESSAGE_NAME")
        ;;
        ActivityDefinition|Binary|Condition|Consent|DiagnosticReport|DocumentReference|Encounter|Measure|Medication|MedicationAdministration|MedicationRequest|MedicationStatement|Observation|OperationDefinition|Organization|OrganizationAffiliation|Patient|Profil|Questionnaire|QuestionnaireResponse|ServiceRequest|Specimen|Task)
            NEWFILENAME=$(add2fn "$NEWFILENAME" "$RTYPE")
        ;;
        *)
            echo " unknown resourceType $RTYPE"
            return 1
        ;;
    esac
    # compare FILE and NEWFILENAME
    if [ "$NEWFILENAME_UNMOD" == "${NEWFILENAME}" ] ; then
        echo " no rename needed"
        return 0
    fi
    echo -n " "
    mv -v "$FILE" "${DIRNAME}/$NEWFILENAME.$EXT"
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
# * pipe and call rnmr for each file
# * or find files in STARTDIR with EXTENSION and call rnmr for each file
if [ "$#" -gt 0 ] ; then
    for FILE in "$@" ; do
        echo -n "FILE $FILE"
        rnmr "$FILE"
    done
    elif [ ! -t 0 ] ; then
    while IFS= read -r FILE; do
        echo -n "FILE $FILE"
        rnmr "$FILE"
    done
else
    find "$STARTDIR" -maxdepth "$MAXDEPTH" -type f -name "*.$EXTENSION" |
    while IFS= read -r FILE; do
        echo -n "FILE $FILE"
        rnmr "$FILE"
    done
fi

