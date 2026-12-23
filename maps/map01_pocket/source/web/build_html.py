import base64, sys
t = open('template.html').read()
b64 = base64.b64encode(open('pocket_mo.glb', 'rb').read()).decode()
def make(three, bvh, out):
    open(out, 'w').write(t.replace('__THREE__', three).replace('__BVH__', bvh).replace('__GLB__', b64))
make('https://cdn.jsdelivr.net/npm/three@0.170.0', 'https://cdn.jsdelivr.net/npm/three-mesh-bvh@0.8.3', 'pocket_city_explorer.html')
make('./node_modules/three', './node_modules/three-mesh-bvh', 'test_local.html')
