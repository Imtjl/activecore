import os
import sys

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "udm", "sw")
)

from udm import udm
from sqrt_vectors import make_vectors

BATCH_X_BASE = 0x10000010
BATCH_Y_BASE = 0x20000010
CSR_SQRT_BUSY_ADDR = 0x20000004
BAUDRATE = 921600


def connect(port):
    print(f"connecting to {port} at {BAUDRATE} baud")
    return udm(port, BAUDRATE)


def check_batch(dev, vectors):
    xs = [x for x, _ in vectors]
    dev.wrarr32(BATCH_X_BASE, xs)
    for _ in range(100):
        if dev.rd32(CSR_SQRT_BUSY_ADDR) == 0:
            break
    else:
        raise TimeoutError("sqrt batch did not finish")
    results = dev.rdarr32(BATCH_Y_BASE, 4)
    if len(results) != 4:
        raise IOError("incomplete sqrt batch")
    errors = 0
    for (x, expected), y in zip(vectors, results):
        ok = y == expected
        errors += not ok
        print(f"{'OK' if ok else 'ERROR'} x={x:08x} y={y:08x} expected={expected:08x}")
    return errors


def run_tests(dev):
    vectors = [(81, 9)] + make_vectors()  # 36 inputs, nine batches
    errors = sum(check_batch(dev, vectors[i:i+4]) for i in range(0, len(vectors), 4))
    print(f"### SQRT PIPELINE: {len(vectors)} checks, {errors} errors ###")
    return errors


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: python3 sqrt_hw_test.py <port>   (e.g. /dev/ttyUSB1)")
    dev = connect(sys.argv[1])
    try:
        errors = run_tests(dev)
    finally:
        dev.disconnect()
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
