# encoding=utf-8
"""
Regression tests for ssdb-server.

Usage:
    ssdb-server /path/to/ssdb.conf &
    python3 tests/test_ssdb.py [host] [port]

The tests cover the bugs that were fixed:
    * integer overflow in incr/decr/hincr/zincr must not kill the server
    * slaveof with too few arguments must not kill the server
    * an invalid zset score must be rejected
    * utf-8 values survive the round trip
"""
import os, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'api', 'python'))
from SSDB import SSDB

HOST = sys.argv[1] if len(sys.argv) > 1 else '127.0.0.1'
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8888

failed = []

def check(name, got, want):
    ok = (got == want)
    print('%-52s %s' % (name, 'ok' if ok else 'FAIL'))
    if not ok:
        print('    got : %r' % (got,))
        print('    want: %r' % (want,))
        failed.append(name)
    return ok

def main():
    c = SSDB(HOST, PORT)

    print('--- integer overflow must be rejected ---')
    c.request('set', ['t_max', '9223372036854775807'])
    r = c.request('incr', ['t_max', '1'])
    check('incr on INT64_MAX', (r.code, r.message), ('error', 'value is not an integer or out of range'))
    r = c.request('get', ['t_max'])
    check('value unchanged', r.data, '9223372036854775807')

    c.request('set', ['t_big', '99999999999999999999999999'])
    r = c.request('incr', ['t_big', '1'])
    check('incr on 26 digits', r.code, 'error')

    c.request('set', ['t_nan', 'abc'])
    r = c.request('incr', ['t_nan', '1'])
    check('incr on a non number', r.code, 'error')

    c.request('set', ['t_min', '-9223372036854775808'])
    r = c.request('decr', ['t_min', '1'])
    check('decr on INT64_MIN', r.code, 'error')

    c.request('hset', ['t_h', 'f', '9223372036854775807'])
    r = c.request('hincr', ['t_h', 'f', '1'])
    check('hincr on INT64_MAX', r.code, 'error')

    c.request('zset', ['t_z', 'm', '9223372036854775807'])
    r = c.request('zincr', ['t_z', 'm', '1'])
    check('zincr on INT64_MAX', r.code, 'error')

    print('--- a normal counter still works ---')
    c.request('set', ['t_ok', '41'])
    r = c.request('incr', ['t_ok', '1'])
    check('incr', r.data, 42)

    print('--- invalid zset score ---')
    r = c.request('zset', ['t_z2', 'm', 'not-a-number'])
    check('zset with an invalid score', r.code, 'error')

    print('--- slaveof with too few arguments ---')
    r = c.request('slaveof', ['id1', HOST])
    check('slaveof with 3 arguments', r.code, 'client_error')
    r = c.request('slaveof', ['id1'])
    check('slaveof with 2 arguments', r.code, 'client_error')

    print('--- the server is still alive ---')
    r = c.request('ping')
    check('ping', r.code, 'ok')

    print('--- utf-8 round trip ---')
    c.request('set', ['t_cn', '中文值'])
    r = c.request('get', ['t_cn'])
    check('utf-8 value', r.data, '中文值')

    c.close()

    print()
    if failed:
        print('FAILED: %d' % len(failed))
        for f in failed:
            print('  - %s' % f)
        return 1
    print('ALL TESTS PASSED')
    return 0

if __name__ == '__main__':
    sys.exit(main())
