import math
import random
import struct
import sys
import wave

RATE = 16_000
SAMPLE_COUNT = 6 * RATE + 53


def write_signal(path):
    rng = random.Random(74373)
    payload = bytearray()
    for index in range(SAMPLE_COUNT):
        time = index / RATE
        envelope = 0.28 + 0.72 * (0.5 - 0.5 * math.cos(2 * math.pi * 2.4 * time))
        sample = envelope * (
            0.18 * math.sin(2 * math.pi * (137 * time + 7 * time * time))
            + 0.08 * math.sin(2 * math.pi * (593 * time + 5 * time * time))
        )
        sample += 0.041 * (2 * rng.random() - 1) + 0.018 * math.sin(2 * math.pi * 60 * time)
        payload.extend(struct.pack("<h", round(32767 * sample)))
    with wave.open(path, "wb") as destination:
        destination.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        destination.writeframes(payload)


if __name__ == "__main__":
    write_signal(sys.argv[1])
