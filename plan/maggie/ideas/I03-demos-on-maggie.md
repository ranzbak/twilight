# I03 Our demos on Maggie
Turned and distorted shapes as textured polygons (S5). Count per scene of Masagin first; Metamorphosis and Mesh are the direct cases.

## Counted by the demos' sessions, 2026-12-29 (estimates, nothing measured)
- Masagin: 19.0 to 21.5 pictures a second in the mean, evolution 13.3 to 20.4, alienvisit 19.8 to 26.2 (its `plan/waiting/M28`).
- Metamorphosis, 640x360: 15 to 20 % more in the mean, 20 to 45 % in its slowest scene (128 s). Multiply and add, 16-bit target, point sampled, repeat and
  clamp, no depth. Up to 20,000 jobs a picture at 100 clocks each; at 170 the gain falls a little. The unit works 0.4 to 4.6 M clocks a picture.
- So what counts for both is the clocks a job costs the CPU: M07's register path first, pixel speed second.
