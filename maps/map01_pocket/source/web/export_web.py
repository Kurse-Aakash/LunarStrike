import bpy
bpy.ops.wm.open_mainfile(filepath='/home/claude/blk/pocket/out3/map01_pocket.blend')
lvl = bpy.data.collections['Level']
for o in bpy.data.objects: o.select_set(False)
for o in lvl.objects:
    if o.get('kind') != 'prop': o.select_set(True)
bpy.ops.export_scene.gltf(filepath='/home/claude/blk/web/pocket_web.glb', export_format='GLB', use_selection=True, export_extras=False, export_yup=True,
                          export_draco_mesh_compression_enable=True, export_draco_mesh_compression_level=7, export_draco_position_quantization=16,
                          export_draco_normal_quantization=8, export_materials='EXPORT')
print('ok')
