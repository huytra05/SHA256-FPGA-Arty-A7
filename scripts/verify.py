"""Check XSim logs against Python hashlib. Run with Python 3.8 or newer."""
from hashlib import sha256
from pathlib import Path
import argparse
import csv
import re

ROOT = Path(__file__).resolve().parents[1]
# initial_seed displayed in results/figures/mct.png
SEED = bytes.fromhex("6d1e72ad03ddeb5de891e572e2396f8da015d899ef0e79503152d6010a3fe691")


def require(ok, label):
    if not ok:
        raise ValueError(label)


def message(length, pattern):
    def byte(j):
        return (0x61, b"abc"[j % 3], j, 0, 255, (0xaa, 0x55)[j % 2],
                (j * 73 + (j >> 3) * 29 + 165) ^ (j * 17))[pattern] & 255
    return bytes(byte(j) for j in range(length))


def check_core():
    tb = (ROOT / "tb" / "tb_SHA256_Core.sv").read_text(errors="replace")
    tests = re.findall(r'run_case\("(\w+)",\s*(\d+),\s*(\d+),\s*256.h(\w{64})', tb)
    log = (ROOT / "results" / "xsim" / "core.log").read_text()
    rows = re.findall(r'PASS (\d+)\s+(\w+) bytes=(\d+) blocks=(\d+) rounds=(\d+) digest=(\w{64})', log)
    require(len(tests) == len(rows) == 37, "core case count")
    total = 0
    for i, (test, row) in enumerate(zip(tests, rows), 1):
        name, n, pattern, expected = test
        digest = sha256(message(int(n), int(pattern))).hexdigest()
        blocks = (int(n) + 72) // 64
        require(row == (f"{i:02d}", name, n, str(blocks), str(blocks * 64), digest), name)
        require(expected.lower() == digest, f"KAT {name}")
        total += blocks
    for label, value in (("Accepted padded blocks", total + 4),
                         ("ROUND edges tested", 64 * total + 3 * 64 + 17),
                         ("Feedforward edges tested", total + 2)):
        match = re.search(label + r"\s*:\s*(\d+)", log)
        require(match and int(match[1]) == value, label)
    print(f"Core: {len(rows)} digests match. Completed blocks: {total}.")


def check_mct():
    rsp = (ROOT / "tb" / "vectors" / "SHA256Monte.rsp").read_text(encoding="ascii")
    seed_text = re.search(r"^Seed = ([0-9a-fA-F]{64})$", rsp, re.M)
    require(seed_text and bytes.fromhex(seed_text[1]) == SEED, "MCT seed vs. waveform")
    md = re.findall(r"^COUNT = (\d+)\nMD = ([0-9a-fA-F]{64})$", rsp, re.M)
    require(len(md) == 100, "NIST MCT reference count")
    log = (ROOT / "results" / "xsim" / "monte_carlo.log").read_text()
    results = re.findall(r"PASS COUNT=(\d+) hashes=(\d+) MD=(\w{64})", log)
    require(len(results) == 100, "MCT checkpoint count")
    seed = SEED
    for i, row in enumerate(results):
        a = b = c = seed
        for _ in range(1000):
            a, b, c = b, c, sha256(a + b + c).digest()
        seed = c
        require(md[i] == (str(i), seed.hex()), f"NIST COUNT {i}")
        require(row == (str(i), str((i + 1) * 1000), seed.hex()), f"COUNT {i}")
    print("Monte Carlo: 100 checkpoints match after 100000 hashes.")


def vectors(suite, expected):
    rsp = (ROOT / "tb" / "vectors" / f"SHA256{suite}.rsp").read_text(encoding="ascii")
    records = re.findall(r"^Len = (\d+)\nMsg = ([0-9a-fA-F]+)\nMD = ([0-9a-fA-F]{64})$", rsp, re.M)
    require(len(records) == expected == rsp.count("Len = "), f"{suite} record count")
    out = []
    for i, (bits, msg, md) in enumerate(records, 1):
        label = f"{suite} case {i}"
        size, extra = divmod(int(bits), 8)
        require(not extra, label + " non-byte length")
        if size == 0:
            require(msg == "00", label + " invalid empty-message marker")
            data = b""
        else:
            data = bytes.fromhex(msg)
        require(len(data) == size, label + " length")
        digest = sha256(data).hexdigest()
        require(digest == md.lower(), label + " NIST vs. hashlib")
        out.append((size, md.lower(), digest))
    return out


def check_uart(csv_path=None):
    # Case numbers restart at 1 for each response file.
    log = (ROOT / "results" / "xsim" / "uart_nist.log").read_text(encoding="ascii")
    require(not re.search(r'\b(FAIL|FATAL|ERROR)\b', log, re.I), "XSim failure in log")
    suites = {"ShortMsg": 65, "LongMsg": 64}
    seen = {}
    current = None
    complete = False
    for line in log.splitlines():
        if line.startswith("Opening file:"):
            m = re.search(r"SHA256(ShortMsg|LongMsg)\.rsp$", line)
            require(m and m[1] not in seen and not current and not complete,
                    "unexpected RSP file or missing FILE PASS")
            current = m[1]
            seen[current] = []
        elif line.startswith("PASS case="):
            m = re.fullmatch(r"PASS case=(\d+) bytes=(\d+) digest=([0-9a-fA-F]{64})", line)
            require(current and m, "invalid XSim row")
            require(int(m[1]) == len(seen[current]) + 1, "non-sequential XSim cases")
            seen[current].append((int(m[2]), m[3].lower()))
        elif line.startswith("FILE PASS"):
            require(current and line.endswith(f"SHA256{current}.rsp cases={suites[current]}")
                    and len(seen[current]) == suites[current], "inconsistent file summary")
            current = None
        elif line.startswith("ALL SELECTED NIST VECTORS PASSED"):
            require(not complete and not current and list(seen) == list(suites)
                    and line == f"ALL SELECTED NIST VECTORS PASSED: {sum(suites.values())}",
                    "inconsistent final summary")
            complete = True
    require(complete, "missing final XSim summary")
    rows = []
    for name, count in suites.items():
        expected = vectors(name, count)
        observed = seen[name]
        require(len(observed) == count, f"{name} incomplete log")
        for i, (size, md, computed) in enumerate(expected, 1):
            saved_size, actual = observed[i - 1]
            require(saved_size == size and actual == md == computed, f"{name} XSim case {i}")
            rows.append((name, i, size, (size + 72) // 64, md, computed, actual, "MATCH"))
        print(f"{name}: XSim, NIST and hashlib match for {count}/{count} cases.")
    print(f"UART: all {len(rows)} cases verified, including both file summaries.")
    if csv_path is not None:
        with Path(csv_path).open("w", encoding="utf-8", newline="") as out:
            writer = csv.writer(out)
            writer.writerow(["suite", "case", "bytes", "padded_blocks", "nist_md",
                             "python_sha256", "xsim_digest", "xsim_comparison"])
            writer.writerows(rows)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv", metavar="FILE", help="write all UART comparisons to FILE")
    args = parser.parse_args()
    check_core()
    check_mct()
    check_uart(args.csv)
