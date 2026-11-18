"""Differential arithmetic checks; needs g++, Lua 5.1 and LuaJIT, not OpenMW."""
from pathlib import Path
import random
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
rng = random.Random(510)


def f32(value):
    return struct.unpack('f', struct.pack('f', value))[0]


actor = [40, 40, 40, 100, 0, 100]
cases = []
for level in [0, 0.5, 1, 21, 50, 99, 100]:
    for mod in [0, 1, 10, 37]:
        for disposition in [0, 50, 100]:
            for current in [-50, 0, 50, 100, 150]:
                cases.append([level, mod, disposition, 1.25, 0.5, *actor[:-1], current, *actor])
for maximum in [0, 0.5, 1, 100]:
    for modifier in [-150, -100, 0, 50]:
        cases.append([50, 10, 50, 1.25, 0.5, 40, 40, 40, maximum, modifier, 100, *actor])
for _ in range(5000):
    row = [f32(rng.uniform(0, 100)), rng.randint(0, 100), rng.randint(0, 100),
           f32(rng.uniform(0.5, 2)), f32(rng.uniform(0, 1))]
    for _ in range(2):
        row.extend(f32(rng.uniform(0, 200)) for _ in range(3))
        row.extend([f32(rng.uniform(50, 500)), f32(rng.uniform(-25, 50)), f32(rng.uniform(-100, 800))])
    cases.append(row)

with tempfile.TemporaryDirectory(prefix='trainerqol-pricing-') as directory:
    executable = Path(directory) / 'reference'
    subprocess.run(['g++', '-std=c++17', '-O2', '-ffp-contract=off',
                    str(root / 'tests/pricing_reference.cpp'), '-o', str(executable)], check=True)
    lines = [' '.join(map(str, row)) for row in cases]
    result = subprocess.run([str(executable)], input='\n'.join(lines) + '\n',
                            text=True, capture_output=True, check=True)
    prices = result.stdout.splitlines()
    assert len(prices) == len(lines)
    reference = Path(directory) / 'prices.txt'
    reference.write_text(''.join(f'{line} {price}\n' for line, price in zip(lines, prices)))
    for lua in ['lua5.1', 'luajit']:
        subprocess.run([lua, 'tests/pricing_compare.lua', str(reference)], cwd=root, check=True)
