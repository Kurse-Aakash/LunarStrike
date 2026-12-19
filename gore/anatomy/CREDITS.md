# Anatomy credits

`anatomy.glb` and `anatomy.json` are derived from **BodyParts3D**:

> BodyParts3D, © The Database Center for Life Science licensed under CC Attribution 4.0 International

- Database and downloads: https://dbarchive.biosciencedbc.jp/en/bodyparts3d/download.html
- Licence page: https://dbarchive.biosciencedbc.jp/en/bodyparts3d/lic.html
- Licence terms: https://creativecommons.org/licenses/by/4.0/

Put the credit line above in your game's credits.

**About the release used here.** These meshes were built from BodyParts3D 3.0, taken from a GitHub mirror
(Kevin-Mattheus-Moerman/BodyParts3D) because the official download site wasn't reachable from the build
machine. That copy still carries the older CC BY-SA 2.1 Japan notice. The database's current licence page says
CC BY 4.0, but it doesn't say whether that also covers the 3.0 release. Before shipping, rebuild from the
official 4.0 download with `bp3d_prepare.py` (it reads the OBJ files directly), so the licence is unambiguous.

**Changes made:**
- converted to metres, Y up, +Z forward;
- reduced to game polygon budgets;
- muscles removed;
- one-sided pieces mirrored to the other side.

**Stand-ins for parts missing from that release:**
- the first two cervical vertebrae (copies of the third, reshaped);
- the carpal bones (small ellipsoids).

**Taken from BodyParts3D 4.3:** the 20 costal cartilages, the manubrium and the xiphoid process. The 3.0
release lacks them. `bp3d_costal.py` aligned them onto the 3.0 skeleton. The 4.3 OBJ files came from the
GitHub mirror olivercase/body_parts_3d_api, which labels the data CC BY-SA 2.1 Japan, © DBCLS. The same
licence check applies: rebuild from the official download before shipping.
