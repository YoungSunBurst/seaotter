# Sound effects for a calm sea-otter game

Make 16 sound effects **from scratch** (synthesis in code, no recordings, no downloaded samples,
nothing under someone else's licence). Write one Python generator script `make_sounds.py`
in this folder that creates all WAV files in this folder, so every sound can be remade.

Python with numpy and scipy is ready at:
`/private/tmp/claude-501/s/920012391862/scratchpad/venv/bin/python`
Do not install anything. Work only inside this folder.

The game: you are a sea otter floating on its back on a calm sea, near rocky islets. You dive,
come up with a clam and a stone, pound the clam open on your chest, eat, toss the shell. Other
otters float nearby. The mood is gentle, cosy and a little cute, never harsh or startling.
Sounds are played in 3D from where they happen; several may overlap.

Format for every file: WAV, 44100 Hz, mono, 16-bit. Peak no higher than about -1 dBFS.
No click at the start or end. Files marked LOOP must repeat seamlessly (no click, no audible
jump at the seam) and be at least 4 s long.

| file | what it is | about how long |
|---|---|---|
| surf.wav | LOOP. Waves breaking on rocks some tens of metres away: a roar that builds and drains, with constant low rumble and fizz between waves | 15 s |
| rain.wav | LOOP. Steady rain falling on open sea: a soft hiss of countless small drops, a few closer ones | 10 s |
| bubbles.wav | LOOP. Air bubbles rising from an otter under water, heard from just above the surface, muffled | 4 s |
| paddle.wav | One stroke of an otter paw/foot pushing water while swimming on the surface | 0.45 s |
| splash.wav | An otter diving in or bursting out of the water: slap, gush, drops falling back | 1.4 s |
| plop.wav | A small object (clam shell, small stone) dropped into the sea: hollow bloop | 0.35 s |
| tap.wav | A small stone knocking on a small clam shell held on the otter's chest. Played 3-7 times in a row, about 0.45 s apart | 0.2 s |
| knock.wav | A big stone thrown down with both paws on a big clam: heavier, lower knock with a thud. Played 4-7 times, about 0.85 s apart | 0.4 s |
| crack.wav | The clam shell finally breaking open: a short crackle of small breaks | 0.5 s |
| munch.wav | The otter chewing clam meat: a few soft wet bites, a little crunch | 0.9 s |
| gulp.wav | Swallowing a small clam in one go, cute | 0.3 s |
| whimper.wav | A sad little otter cry when it found nothing; played 5-6 times, each a bit lower in pitch. Real sea otters squeal/whine in a high voice | 0.7 s |
| chirp.wav | Happy: two quick bright squeaks when holding paws with another otter | 0.4 s |
| call.wav | Calling another otter over: one longer, rising whistle-like squeak | 0.35 s |
| click.wav | Soft UI button press | 0.06 s |
| chime.wav | New announcement arrived: two soft bell notes | 1.6 s |

When done, write `NOTES.md`: for each file one line on how it was made. Then check every file
(format, length, peak, seams of the loops) with a short script and report the numbers.
