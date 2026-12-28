"""Reproduce the resource and latency calculations in chapter 6. Python 3.8+.

Read the archived implementation reports, the power and DRC summaries, the NIST length fields, the
Monte Carlo stimulus, and both Monte Carlo and UART XSim logs. This script never runs synthesis,
simulation or a board measurement. Optional --csv writes modelled times.
"""
import argparse
import csv
import re
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOP = 'SHA256_Arty_A7_Top'


def read(path):
    return (ROOT / path).read_text(encoding='utf-8', errors='replace')


def require(ok, detail):
    if not ok:
        raise ValueError(detail)


def resource_use():
    util = read('reports/SHA256_Utilization.rpt')
    require('Physopt postRoute' in util and 'xc7a35ticsg324-1L' in util,
            'Expected routed XC7A35T report')
    rows = {}
    for line in util.splitlines():
        fields = [item.strip() for item in line.strip('|').split('|')]
        if len(fields) == 10 and fields[2].isdigit():
            lut, logic, lutram, srl, ff, ramb36, ramb18, dsp = map(int, fields[2:])
            rows[fields[0]] = lut, ff
            if fields[0] == TOP:
                require(lut == logic and not any((lutram, srl, ramb36, ramb18, dsp)),
                        'Review the non-logic LUT, BRAM and DSP counts')
    top = rows[TOP]
    core = rows['u_core']
    pad = rows['u_padding']
    data = rows['u_sha256_datapath']
    ctrl = rows['u_sha256_controller']
    require(top == (2123, 2584) and core == (1927, 1607), 'Changed resource totals')
    require(data == (1119, 1575) and ctrl == (808, 32) and pad == (133, 617),
            'Changed partition')
    require(tuple(a + b for a, b in zip(ctrl, data)) == core, 'Review hierarchy')
    ff = sum(rows[name][1] for name in ('u_input_capture', 'u_message_schedule',
                                       'u_work_registers', 'u_hash_registers'))
    require(ff == 1537 and data[1] - ff == 32 + 6, 'Review datapath storage')
    for i, (kind, capacity) in enumerate((('LUT', 5200 * 4), ('FF', 5200 * 8))):
        rest = top[i] - core[i] - pad[i]
        print(f'{kind} used {top[i]}/{capacity} = {100*top[i]/capacity:.2f}%, '
              f'free {capacity-top[i]}, outside core {top[i]-core[i]}')
        for name, value in zip(('datapath', 'controller', 'padding', 'other'),
                               (data[i], ctrl[i], pad[i], rest)):
            print(f'  {name:<10} {value:4d} = {100*value/top[i]:5.2f}% of system')
    return core[0]


def frequency():
    rpt = read('reports/SHA256_Timing_Summary.rpt')
    require('Physopt postRoute' in rpt and TOP in rpt, 'Wrong timing report')
    mhz = float(re.search(r'^\s*clk50_raw\s+\{[^}]+\}\s+\S+\s+([\d.]+)', rpt, re.M)[1])
    table = rpt.split('Design Timing Summary\n')[-1]
    values = next(line.split() for line in table.splitlines()
                  if len(line.split()) == 12 and re.match(r'^\s*\d+\.\d+', line))
    require(mhz == 170 and values == '0.209 0.000 0 7176 0.034 0.000 0 7176 2.441 0.000 0 2590'.split(),
            'Review the timing summary')
    delays = re.search(r'Data Path Delay:\s+([\d.]+)ns\s+\(logic ([\d.]+)ns.*?route ([\d.]+)ns', rpt)
    total, logic, routing = map(float, delays.groups())
    require(abs(total-logic-routing) < 1e-6 and 'fo=112, routed' in rpt, 'Review setup path')
    print(f'Clock {mhz:g} MHz. WNS {values[0]} ns, WHS {values[4]} ns, '
          f'route {routing}/{total} ns = {100*routing/total:.2f}%')
    return mhz


def power_and_drc():
    """Check the two reference reports exported from the routed design."""
    power = read('reports/SHA256_Power.rpt')
    drc = read('reports/SHA256_DRC.rpt')
    for report in (power, drc):
        require(re.search(r'^\| Design\s+:\s+' + re.escape(TOP) + r'\s*$', report, re.M),
                'Wrong top in Power or DRC')
        require(re.search(r'^\| Device\s+:\s+xc7a35ticsg324-1L\s*$', report, re.M),
                'Wrong part in Power or DRC')
        require(re.search(r'^\| Design State\s+:\s+(?:fully )?routed\s*$', report, re.I | re.M),
                'Expected a routed design')
    fields = {}
    for line in power.splitlines():
        if line.startswith('|'):
            columns = [x.strip() for x in line.strip('|').split('|')]
            if len(columns) >= 2:
                fields[columns[0]] = columns[1]
    total, dynamic, static, mmcm, core = (Decimal(fields[k]) for k in (
        'Total On-Chip Power (W)', 'Dynamic (W)', 'Device Static (W)', 'MMCM', 'u_core'))
    require(dynamic + static == total, 'Power total does not match')
    require((total, dynamic, static, mmcm, core) == tuple(map(Decimal,
            ('0.197', '0.135', '0.062', '0.098', '0.031'))), 'Review power estimates')
    require(fields['Confidence Level'] == 'Medium' and fields['Simulation Activity File'] == '---',
            'Review switching activity or confidence level')
    require(re.search(r'^\s*Ruledeck:\s*default\s*$', drc, re.M) and
            re.search(r'^\s*Checks found:\s*0\s*$', drc, re.M), 'Review DRC results')
    print(f'Estimated on-chip power {total} W = {dynamic} W dynamic + {static} W static '
          f'(Medium confidence). Core dynamic {core} W, MMCM {mmcm} W.')
    print('DRC: 0 reported violations, default rule deck.')


def model(length, mhz):
    blocks = (length + 9 + 63) // 64
    cycles = 67 * blocks + 1
    return length, blocks, cycles, cycles / mhz, 8 * length * mhz / cycles


def workload(mhz, csv_path):
    def lengths(name):
        raw = read('tb/vectors/SHA256' + name + '.rsp')
        bits = [int(n) for n in re.findall(r'^Len = (\d+)$', raw, re.M)]
        require(all(n % 8 == 0 for n in bits), 'Not byte-aligned')
        return [n // 8 for n in bits]
    short, long = lengths('ShortMsg'), lengths('LongMsg')
    for name, sizes, expected in (
            ('ShortMsg', short, (65, 2080, 74, 5023)),
            ('LongMsg', long, (64, 210016, 3322, 222638)),
            ('Total', short + long, (129, 212096, 3396, 227661))):
        n = sum(model(x, mhz)[1] for x in sizes)
        c = sum(model(x, mhz)[2] for x in sizes)
        require((len(sizes), sum(sizes), n, c) == expected, name)
        print(f'{name} {len(sizes)} cases, {sum(sizes)} bytes, {n} blocks, '
              f'{c} cycles, model {8*mhz*sum(sizes)/c:.1f} Mbit/s')
    if csv_path:
        with open(csv_path, 'w', encoding='utf-8', newline='') as f:
            writer = csv.writer(f)
            writer.writerow(('bytes', 'padded_blocks', 'cycles_no_wait', 'model_us', 'model_Mbit_s'))
            for length in [*range(196), 256, 512, 1024, 4096, 6400]:
                length, n, c, t, rate = model(length, mhz)
                writer.writerow((length, n, c, f'{t:.6f}', f'{rate:.6f}'))


def monte_carlo(mhz):
    tb = read('tb/tb_SHA256_MonteCarlo.sv')
    log = read('results/xsim/monte_carlo.log')
    half_ns = Decimal(re.search(r'always\s+#([\d.]+)\s+clk', tb)[1])
    period_ps = 2 * round(1000 * half_ns)
    end_ps = int(re.search(r'\$finish called at time\s*:\s*(\d+)\s+ps', log)[1])
    count = int(re.findall(r'PASS COUNT=\d+ hashes=(\d+)', log)[-1])
    # 64 cycles waiting for block 1, 135 active, two to restart.
    period_cycles = 64 + model(96, mhz)[2] + 2
    require(count == 100000 and end_ps == (5 + 2 + count * period_cycles) * period_ps,
            'Monte Carlo elapsed time disagrees with the model')
    print(f'MCT {period_cycles} cycles per start, {end_ps} ps, '
          f'simulated {count*96*8*1e6/end_ps:.1f} Mbit/s')


def uart_simulation():
    log = read('results/xsim/uart_nist.log')
    lengths = [int(x) for x in re.findall(r'^PASS case=\d+ bytes=(\d+) digest=', log, re.M)]
    require(len(lengths) == 129 and sum(lengths) == 212096, 'Check UART workload')
    baud = int(re.search(r'UART=(\d+) baud', log)[1])
    finish_ps = int(re.search(r'\$finish called at time\s*:\s*(\d+)\s+ps', log)[1])
    wire_bits = (sum(lengths) + len(lengths) * (4 + 32)) * 10
    seconds = finish_ps / 1e12
    rate = 8 * sum(lengths) / seconds / 1000
    print(f'UART XSim: {len(lengths)} cases, {wire_bits} bits at {baud} baud, '
          f'nominal {wire_bits/baud:.4f} s, simulated {seconds:.4f} s, '
          f'payload rate {rate:.2f} kbit/s')


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--csv', type=Path, help='write length and throughput model to a CSV file')
    args = cli.parse_args()
    luts = resource_use()
    clock = frequency()
    power_and_drc()
    workload(clock, args.csv)
    monte_carlo(clock)
    uart_simulation()
    print(f'Model limit {512*clock/67/1000:.3f} Gbit/s, {512*clock/67/luts:.3f} Mbit/s/LUT')
    # 70 bytes and 15 ms are readings from the PC screenshot, not independent measurements.
    bits = 10 * (4 + 70 + 32)
    print(f'UART {bits} bits, nominal {bits*1000/115200:.3f} ms, '
          f'PC example {70*8/15:.1f} kbit/s')
