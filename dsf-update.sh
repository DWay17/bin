#!/bin/sh
# /cygdrive/c/Users/trichter/bin/dsf-update.sh
#https://github.com/datasharingframework/dsf/releases/latest
echo "dsf-update.sh"
TS=$(date +%Y%m%d-%H%M%S)
GIT_PROJ="https://github.com/datasharingframework/dsf"
COMP_F="docker-compose.yml"
# get VER from latest release HTTP/2 302 location
LATEST_VER=$(curl -sI "$GIT_PROJ/releases/latest" | grep -i location | sed -Ee 's#.*tag/v##g' | tr -d '\r\n')
echo "LATEST_VER=$LATEST_VER"
MAJ_MIN_VER=$(echo $LATEST_VER | cut -d. -f1,2)
echo "MAJ_MIN_VER=$MAJ_MIN_VER"
MAJ_MIN_VER_REG=$(echo $MAJ_MIN_VER | sed -Ee 's#\.#\\.#g' -e 's#$#\\.[0-9]+$#g')
echo "MAJ_MIN_VER_REG=$MAJ_MIN_VER_REG"
# get type by hostname
case $(hostname) in
    *dsf-bpe*) 
       TYPE="bpe"
    ;;
    *dsf-fhir-ext*) 
       TYPE="fhir"
    ;;
    *)
    echo "Unknown $(hostname)"
    exit 1
esac
# no root -> exit
if [ "$(id -u)" -ne 0 ]; then
    echo ""
    echo "This script must be run as root"
    exit 1
fi
cd "/opt/$TYPE"
cat $COMP_F | sed -Ee "s|^([[:space:]]*image:[[:space:]]*)ghcr\.io/datasharingframework/$TYPE:$MAJ_MIN_VER_REG|\1ghcr.io/datasharingframework/fhir:$LATEST_VER|g" | grep image

sed -i ".$TS" -Ee "s|^([[:space:]]*image:[[:space:]]*)ghcr\.io/datasharingframework/$TYPE:$MAJ_MIN_VER_REG|\1ghcr.io/datasharingframework/fhir:$LATEST_VER|g" $COMP_F
grep image: docker-compose*
