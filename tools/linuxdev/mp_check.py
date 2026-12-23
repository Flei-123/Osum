# SPDX-License-Identifier: GPL-2.0-only
"""What python multiprocessing needs from the system: named semaphores, shared memory, pipes and fd passing."""
import faulthandler
import multiprocessing as mp
import sys
from concurrent.futures import ProcessPoolExecutor
from multiprocessing import shared_memory

WORKERS = 4
ADDS = 200
# below the guest's `timeout`, so a hang names the call it sits in
HANG_DUMP_SECONDS = 180


def square(x):
    return x * x


def count_up(lock, counter, done):
    for _ in range(ADDS):
        with lock:
            counter.value += 1
    done.put(True)


def mark_shared(name):
    block = shared_memory.SharedMemory(name=name)
    block.buf[0] = 42
    block.close()


def check_pools(ctx):
    with ctx.Pool(WORKERS) as pool:
        assert sum(pool.map(square, range(1000))) == 332833500
    with ProcessPoolExecutor(WORKERS, mp_context=ctx) as executor:
        assert sum(executor.map(square, range(100))) == 328350


def check_locks(ctx):
    lock, counter, done = ctx.Lock(), ctx.Value("i", 0), ctx.Queue()
    workers = [ctx.Process(target=count_up, args=(lock, counter, done)) for _ in range(WORKERS)]
    for worker in workers:
        worker.start()
    for _ in workers:
        done.get(timeout=30)
    for worker in workers:
        worker.join()
    assert counter.value == WORKERS * ADDS


def check_shared_memory(ctx):
    block = shared_memory.SharedMemory(create=True, size=4096)
    child = ctx.Process(target=mark_shared, args=(block.name,))
    child.start()
    child.join()
    assert block.buf[0] == 42
    block.close()
    block.unlink()


def main(method):
    faulthandler.dump_traceback_later(HANG_DUMP_SECONDS)
    ctx = mp.get_context(method)
    check_pools(ctx)
    check_locks(ctx)
    check_shared_memory(ctx)
    print("MPOK", method)


if __name__ == "__main__":
    main(sys.argv[1])
