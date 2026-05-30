"""Convert binary file to hex word-per-line format for $readmemh."""
import sys

with open(sys.argv[1], 'rb') as f:
    data = f.read()

# Pad to 4-byte boundary
while len(data) % 4 != 0:
    data += b'\x00'

with open(sys.argv[2], 'w') as f:
    for i in range(0, len(data), 4):
        word = int.from_bytes(data[i:i+4], 'little')
        f.write(f'{word:08X}\n')
