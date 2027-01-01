mkdir -p g/sub; touch g/a.c g/b.c g/c.h g/.hidden g/sub/d.c
cd g; echo *.c; echo *; echo .h*; echo ?.h; echo [ab].c; echo */*.c; echo "*".c \*.c; echo *.none
v='*.c'; echo $v "$v"
set -f; echo *.c; set +f
cd ..; rm -rf g
