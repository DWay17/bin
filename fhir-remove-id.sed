#!/bin/sed -Ef 
#PID-a22c32abce8832c10f018fd6b91cd376c939c34414dd064a1726d665
s#([a-zA-Z]{2,3})-[0-9a-fA-F]{56}#\1-01234567890abcdef01234567890abcdef01234567890abcdef23456#g
s#([0-9]{2})-([0-9]{2})-([0-9]{2})#\1-\2-15#g
s#T([0-9]{2}):([0-9]{1})([0-9]{1}):([0-9]{2})#T\1:\20:30#g
s#mii-fhirserver.distan.medicsh.de(:[0-9]+)#mii-fhirserver#g
