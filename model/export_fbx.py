import bpy
import os

OUT_DIR = r"G:\game-godot-template\cell-shade-template\model\export"
OUT_FBX = os.path.join(OUT_DIR, "character.fbx")

os.makedirs(OUT_DIR, exist_ok=True)

# Pack any externally-referenced textures into the .blend's data block first
# so that embed_textures=True actually has bytes to write into the FBX. If
# a texture file is missing on disk, packing skips it silently.
try:
    bpy.ops.file.pack_all()
    print("packed all external data into the .blend")
except Exception as e:
    print(f"pack_all() warning: {e}")

# Make sure every mesh + armature is selectable, visible, and selected so
# the FBX exporter sees them. Hidden / disabled-in-viewport objects would
# otherwise be skipped.
for obj in bpy.data.objects:
    obj.hide_set(False)
    obj.hide_viewport = False
    obj.hide_select = False
bpy.ops.object.select_all(action="SELECT")

# Counts for the report.
n_mesh = sum(1 for o in bpy.data.objects if o.type == "MESH")
n_arm = sum(1 for o in bpy.data.objects if o.type == "ARMATURE")
n_img = len(bpy.data.images)
n_packed = sum(1 for img in bpy.data.images if img.packed_file is not None)
print(f"objects: meshes={n_mesh} armatures={n_arm} images={n_img} packed={n_packed}")

# Binary FBX 7.4, embed packed textures, copy mode is required for embed.
bpy.ops.export_scene.fbx(
    filepath=OUT_FBX,
    use_selection=False,
    use_visible=False,
    use_active_collection=False,
    object_types={"MESH", "ARMATURE", "EMPTY"},
    apply_unit_scale=True,
    apply_scale_options="FBX_SCALE_NONE",
    bake_space_transform=False,
    mesh_smooth_type="FACE",
    use_subsurf=False,
    use_mesh_modifiers=True,
    use_mesh_edges=False,
    use_tspace=True,
    use_custom_props=False,
    add_leaf_bones=False,
    primary_bone_axis="Y",
    secondary_bone_axis="X",
    use_armature_deform_only=False,
    armature_nodetype="NULL",
    bake_anim=True,
    bake_anim_use_all_bones=True,
    bake_anim_use_nla_strips=True,
    bake_anim_use_all_actions=True,
    bake_anim_force_startend_keying=True,
    bake_anim_step=1.0,
    bake_anim_simplify_factor=1.0,
    path_mode="COPY",       # required pair for embed_textures
    embed_textures=True,    # writes texture bytes inside the FBX
    batch_mode="OFF",
    axis_forward="-Z",
    axis_up="Y",
)

print(f"exported FBX -> {OUT_FBX}")
print(f"size = {os.path.getsize(OUT_FBX)} bytes")
