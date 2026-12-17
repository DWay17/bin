#!/usr/bin/env -S sed -Ef 
s#[0-9][0-9a-zA-Z]{8,}#XXXXXXXXXX#g
s#[a-zA-Z][0-9a-zA-Z]{1,}[0-9][0-9a-zA-Z]{1,}#XXXXXXXXXX#g
# id `DISVPMTUXWMSGXNR` 
s#id[ :]?["'`][0-9a-zA-Z]{8,}["'`]#id XXXXXXXXX#g
