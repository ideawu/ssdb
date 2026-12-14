#!/bin/sh
BASE_DIR=`pwd`
JEMALLOC_PATH="$BASE_DIR/deps/jemalloc-4.1.0"
LEVELDB_PATH="$BASE_DIR/deps/leveldb-1.20"
SNAPPY_PATH="$BASE_DIR/deps/snappy-1.1.0"

# dependency check
which autoconf > /dev/null 2>&1
if [ "$?" -ne 0 ]; then
	echo ""
	echo "ERROR! autoconf required! install autoconf first"
	echo ""
	exit 1
fi

if test -z "$TARGET_OS"; then
	TARGET_OS=`uname -s`
fi
if test -z "$MAKE"; then
	MAKE=make
fi
if test -z "$CC"; then
	CC=gcc
fi
if test -z "$CXX"; then
	CXX=g++
fi

case "$TARGET_OS" in
    Darwin)
        #PLATFORM_CLIBS="-pthread"
		#PLATFORM_CFLAGS=""
        ;;
    Linux)
        PLATFORM_CLIBS="-pthread -lrt"
        ;;
    OS_ANDROID_CROSSCOMPILE)
        PLATFORM_CLIBS="-pthread"
        SNAPPY_HOST="--host=i386-linux"
        ;;
    CYGWIN_*)
        PLATFORM_CLIBS="-lpthread"
        ;;
    SunOS)
        PLATFORM_CLIBS="-lpthread -lrt"
        ;;
    FreeBSD)
        PLATFORM_CLIBS="-lpthread"
		MAKE=gmake
        ;;
    NetBSD)
        PLATFORM_CLIBS="-lpthread -lgcc_s"
        ;;
    OpenBSD)
        PLATFORM_CLIBS="-pthread"
        ;;
    DragonFly)
        PLATFORM_CLIBS="-lpthread"
        ;;
    HP-UX)
        PLATFORM_CLIBS="-pthread"
        ;;
    *)
        echo "Unknown platform!" >&2
        exit 1
esac


DIR=`pwd`
cd $SNAPPY_PATH
if [ ! -f Makefile ]; then
	echo ""
	echo "##### building snappy... #####"
	# The sanity check of autoconf compares the timestamps of the distributed
	# files with a file it creates on the fly. Right after a fresh checkout
	# that comparison can fail ("newly created file is older than distributed
	# files"), so the timestamps are normalized first and configure is
	# retried once if it still complains.
	find . -exec touch {} +
	./configure $SNAPPY_HOST
	if [ $? -ne 0 ]; then
		echo "configure failed, retrying after touching the files"
		find . -exec touch {} +
		sleep 1
		./configure $SNAPPY_HOST
		if [ $? -ne 0 ]; then
			echo "ERROR! failed to configure snappy" >&2
			exit 1
		fi
	fi
	# snappy does not compile on some linux distributions out of the box
	find . | xargs touch
	make
	echo "##### building snappy finished #####"
	echo ""
fi
cd "$DIR"


case "$TARGET_OS" in
	CYGWIN*|FreeBSD|OS_ANDROID_CROSSCOMPILE)
		echo "not using jemalloc on $TARGET_OS"
	;;
	*)
		DIR=`pwd`
		cd $JEMALLOC_PATH
		if [ ! -f Makefile ]; then
			echo ""
			echo "##### building jemalloc... #####"
			sh ./autogen.sh
			./configure
			make
			echo "##### building jemalloc finished #####"
			echo ""
		fi
		cd "$DIR"
	;;
esac


# The generated files are only written when their content changes, so that
# an unchanged version does not force a rebuild of every object file.
write_if_changed () {
	if [ -f "$1" ] && cmp -s "$1" "$2"; then
		rm -f "$2"
	else
		chmod 644 "$2"
		mv -f "$2" "$1"
	fi
}

TMP_VERSION_H=`mktemp`
echo "#ifndef SSDB_DEPS_H" >> $TMP_VERSION_H
echo "#ifndef SSDB_VERSION" >> $TMP_VERSION_H
echo "#define SSDB_VERSION \"`cat version`\"" >> $TMP_VERSION_H
echo "#endif" >> $TMP_VERSION_H
echo "#endif" >> $TMP_VERSION_H
case "$TARGET_OS" in
	CYGWIN*|FreeBSD)
	;;
	OS_ANDROID_CROSSCOMPILE)
        echo "#define OS_ANDROID 1" >> $TMP_VERSION_H
	;;
	*)
		echo "#ifndef IOS" >> $TMP_VERSION_H
		echo "#include <stdlib.h>" >> $TMP_VERSION_H
		echo "#include <jemalloc/jemalloc.h>" >> $TMP_VERSION_H
		echo "#endif" >> $TMP_VERSION_H
	;;
esac
write_if_changed src/version.h $TMP_VERSION_H

TMP_CONFIG_MK=`mktemp`
echo CC=$CC >> $TMP_CONFIG_MK
echo CXX=$CXX >> $TMP_CONFIG_MK
echo "MAKE=$MAKE" >> $TMP_CONFIG_MK
echo "LEVELDB_PATH=$LEVELDB_PATH" >> $TMP_CONFIG_MK
echo "JEMALLOC_PATH=$JEMALLOC_PATH" >> $TMP_CONFIG_MK
echo "SNAPPY_PATH=$SNAPPY_PATH" >> $TMP_CONFIG_MK

echo "CFLAGS=" >> $TMP_CONFIG_MK
# -fno-strict-aliasing: the code reads integers out of byte buffers through
#   pointer casts, which the compiler is otherwise allowed to miscompile
# -std=c++11: leveldb 1.20 already requires it
echo "CFLAGS = -DNDEBUG -D__STDC_FORMAT_MACROS -Wall -O2 -Wno-sign-compare -fno-strict-aliasing -std=c++11" >> $TMP_CONFIG_MK
if test -n "$DEBUG"; then
	echo "CFLAGS = -DDEBUG -D__STDC_FORMAT_MACROS -Wall -O0 -g -fno-strict-aliasing -std=c++11" >> $TMP_CONFIG_MK
fi
if test -n "$SANITIZE"; then
	echo "CFLAGS += -fsanitize=address,undefined -fno-omit-frame-pointer" >> $TMP_CONFIG_MK
	echo "CLIBS += -fsanitize=address,undefined" >> $TMP_CONFIG_MK
fi
echo "CFLAGS += ${PLATFORM_CFLAGS}" >> $TMP_CONFIG_MK
echo "CFLAGS += -I \"$LEVELDB_PATH/include\"" >> $TMP_CONFIG_MK
echo "CFLAGS += -pthread" >> $TMP_CONFIG_MK

echo "CLIBS=" >> $TMP_CONFIG_MK
echo "CLIBS += \"$LEVELDB_PATH/out-static/libleveldb.a\"" >> $TMP_CONFIG_MK
echo "CLIBS += \"$SNAPPY_PATH/.libs/libsnappy.a\"" >> $TMP_CONFIG_MK

case "$TARGET_OS" in
	CYGWIN*|FreeBSD|OS_ANDROID_CROSSCOMPILE)
	;;
	*)
		echo "CLIBS += \"$JEMALLOC_PATH/lib/libjemalloc.a\"" >> $TMP_CONFIG_MK
		echo "CFLAGS += -I \"$JEMALLOC_PATH/include\"" >> $TMP_CONFIG_MK
	;;
esac

echo "CLIBS += ${PLATFORM_CLIBS}" >> $TMP_CONFIG_MK

if test -z "$TMPDIR"; then
    TMPDIR=/tmp
fi

g++ -x c++ - -o $TMPDIR/ssdb_build_test.$$ 2>/dev/null <<EOF
	#include <unordered_map>
	int main() {}
EOF
if [ "$?" = 0 ]; then
	echo "CFLAGS += -DNEW_MAC" >> $TMP_CONFIG_MK
fi

write_if_changed build_config.mk $TMP_CONFIG_MK
