# Calm sea sounds for a sea-otter game

Make these sounds **from scratch** by synthesis in code (no recordings, no downloaded samples,
nothing under someone else's licence). Write one Python script `make_sounds.py` in this folder
that writes all WAV files into this folder, so they can be remade.

Python with numpy and scipy: `/private/tmp/claude-501/s/920012391862/scratchpad/venv/bin/python`.
Do not install anything. Work only inside this folder.

The game: you are a sea otter floating on its back on a calm sea, near rocky islets, for a long
time — minutes to hours. These sounds play the whole time, so above all they must be
**gentle, quiet and soothing, never annoying**. Avoid anything that repeats noticeably,
any hiss that tires the ear, any sudden loud swell, any high fizz, any rhythmic thumping.
Think of lying on a calm sea with your ears just above the water: soft, low, slow.

Format: WAV, 44100 Hz, mono, 16-bit. Peak no higher than -1 dBFS. No click at start or end.
LOOP files must repeat seamlessly (no click, no jump, no change in level at the seam).

| file | what it is | length |
|---|---|---|
| sea.wav | LOOP. Calm open sea all around: very soft low wash of the water, slow gentle swells breathing in and out, an occasional faint distant lap. A bed that is felt more than heard. | 30 s |
| lap.wav | LOOP. Small calm waves lapping softly against the otter's floating body and fur, close by: gentle irregular little slaps and gurgles of water, sparse, unhurried, not rhythmic. | 20 s |
| paddle.wav | One soft swimming stroke at the surface: a paw/foot gently pushing water, a quiet swish and small gurgle. It is played over and over while swimming (about every 0.6–1 s, slightly varied pitch), so it must be soft, short and not tiring. | 0.45 s |

When done, write `NOTES.md` with one line per file on how it was made, then check every file
(format, length, peak, RMS, seams of the loops, how much the loudness varies over the loop
in 1 s windows) with a short script and report the numbers.
