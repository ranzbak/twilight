# I03 Our demos on Honig
Turned and distorted shapes as textured polygons (S5). Count per scene of Masagin first; Metamorphosis and Mesh are the direct cases.

## Counted by the demos' sessions, 2026-12-29 (estimates, nothing measured)
- Masagin: 19.0 to 21.5 pictures a second in the mean, evolution 13.3 to 20.4, alienvisit 19.8 to 26.2 (its `plan/waiting/M28`).
- Metamorphosis (port stopped by Paul on 2026-12-29), 640x360: 15 to 20 % more in the mean, 20 to 45 % in its slowest scene (128 s). Multiply and add, 16-bit target, point sampled, repeat and
  clamp, no depth. Up to 20,000 jobs a picture at 100 clocks each; at 170 the gain falls a little. The unit works 0.4 to 4.6 M clocks a picture.
- So what counts for both is the clocks a job costs the CPU: M07's register path first, pixel speed second.

## Start from the original, not from our port (Paul, 2026-12-29)
Most of these demos were OpenGL or DirectX programs: a texture engine drew their pictures already. STUDY.md judged our ports, which had replaced that by
drawing on the CPU, and so found nothing to gain. For each scene look at the original's own drawing first: its textures, blend modes and triangles.
- Goes over directly: textured triangles as spans, repeat and clamp, bilinear, copy, add, multiply, a 16-bit depth buffer.
- Does not: blending by alpha in one pass (two jobs: multiply, then add), subtract and invert, several textures in one pass, shaders.
- Stays with the CPU, though a graphics card of that time did part of it: turning the points, clipping, and cutting triangles into spans.
