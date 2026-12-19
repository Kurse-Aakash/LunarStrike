"""Copy MakeHuman 1.1 proxy assets and rebuild each compiled .npz mesh as the .obj its .mhclo names."""
import numpy as np, os, shutil, sys, glob
SRC = "/home/claude/mh/deb/x/usr/share/makehuman/data"
DST = "/home/claude/mh/mhassets"
for rel in sys.argv[1:]:
    s, d = os.path.join(SRC, rel), os.path.join(DST, rel)
    os.makedirs(d, exist_ok=True)
    for f in glob.glob(s + "/*"):
        if not f.endswith(".npz"):
            shutil.copy(f, d)
    mhclo = glob.glob(s + "/*.mhclo")[0]
    obj_name = next(l.split()[1] for l in open(mhclo) if l.startswith("obj_file"))
    z = np.load(glob.glob(s + "/*.npz")[0])
    co, tc, fv, fu = z["coord"], z["texco"], z["fvert"], z["fuvs"]
    with open(os.path.join(d, obj_name), "w") as o:
        o.write("# rebuilt from MakeHuman compiled npz\n")
        for v in co: o.write("v %.6f %.6f %.6f\n" % tuple(v))
        for t in tc: o.write("vt %.6f %.6f\n" % tuple(t))
        for f, u in zip(fv, fu):
            n = 3 if f[3] == f[2] or f[3] == f[0] else 4
            o.write("f " + " ".join(f"{f[i]+1}/{u[i]+1}" for i in range(n)) + "\n")
    print(rel, obj_name, len(co), "verts", len(fv), "faces")
