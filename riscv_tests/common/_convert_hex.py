import re, sys
with open(sys.argv[1]) as f:
    lines = f.readlines()
words = []
for line in lines:
    line = line.strip()
    if line.startswith('@') or not line:
        continue
    bs = line.split()
    for i in range(0, len(bs), 4):
        if i + 3 < len(bs):
            w = ''.join(reversed(bs[i:i+4]))
            words.append(int(w, 16))
with open(sys.argv[2], 'w') as f:
    for w in words:
        f.write(f'{w:08x}\n')
print(f'Words: {len(words)}')
