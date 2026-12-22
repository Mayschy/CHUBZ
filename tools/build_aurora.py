"""Blender -b --factory-startup -P tools/build_aurora.py. Axis +Z becomes +Y in Godot."""
from pathlib import Path
import bpy
from math import sin,cos,tau

bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete()
def mat(name,rgb,m=.5,r=.32):
    x=bpy.data.materials.new(name)
    x.use_nodes=True
    node=x.node_tree.nodes.get('Principled BSDF')
    node.inputs['Base Color'].default_value=(*rgb,1)
    node.inputs['Metallic'].default_value=m
    node.inputs['Roughness'].default_value=r
    return x
dark=mat('Carbon',(.025,.037,.052))
silver=mat('Titanium',(.42,.52,.62),.82)
white=mat('Ceramic',(.79,.86,.89),.16)
teal=mat('Enamel',(.018,.28,.34),.32)
copper=mat('Coil',(.79,.31,.095),.75)
ice=mat('Discharge',(.07,.32,.44),.15)
def finish(obj,material,width):
    obj.data.materials.append(material)
    if width:
        b=obj.modifiers.new('Edges','BEVEL')
        b.width=width
        b.segments=3
        obj.modifiers.new('Normals','WEIGHTED_NORMAL')
def disk(r,z,h,material,w=.012):
    bpy.ops.mesh.primitive_cylinder_add(vertices=128,radius=r,depth=h,location=(0,0,z))
    finish(bpy.context.object,material,w)
def rim(r,z,size,material):
    bpy.ops.mesh.primitive_torus_add(major_radius=r,minor_radius=size,major_segments=128,minor_segments=10,location=(0,0,z))
    obj=bpy.context.object
    for p in obj.data.polygons:p.use_smooth=True
    finish(obj,material,0)
def radial(n,r,z,d,material,edge=.005):
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj=bpy.context.object
    obj.dimensions=d
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    finish(obj,material,edge)
    for i in range(n):
        a=tau*i/n
        item=obj if not i else obj.copy()
        if i:
            item.data=obj.data.copy()
            bpy.context.collection.objects.link(item)
        item.rotation_euler.z=a
        item.location=(r*cos(a),r*sin(a),z)
disk(1.52,.265,.15,silver)
disk(1.55,.218,.088,white)
disk(1.39,.06,.29,dark)
rim(1.418,.085,.044,copper)
rim(1.415,-.03,.044,copper)
radial(36,1.455,.053,(.145,.136,.245),silver,.013)
disk(1.55,-.125,.148,white)
disk(1.556,-.119,.043,teal,.004)  # 6 mm proud of the ceramic: no z-fighting
disk(1.44,-.209,.064,dark)
rim(1.445,-.228,.026,silver)
radial(48,1.35,-.248,(.084,.033,.026),silver)
radial(12,1.245,-.251,(.065,.27,.03),copper)
disk(1.18,-.247,.05,silver)
disk(1.12,-.277,.045,dark)
disk(1.02,-.3,.019,ice,.005)
rim(1.064,-.302,.031,white)
rim(.716,-.3,.027,white)
disk(.692,-.302,.04,dark)
rim(.61,-.322,.013,copper)
radial(32,.496,-.325,(.16,.031,.015),silver,.003)
disk(.38,-.321,.034,silver)
disk(.323,-.337,.014,dark,.004)  # 6 mm below the titanium hub: no z-fighting
rim(.226,-.339,.008,teal)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.convert(target='MESH')
bpy.ops.object.transform_apply(location=True,rotation=True,scale=True)
bpy.ops.object.join()
bpy.context.object.name='Aurora'
bpy.ops.export_scene.gltf(filepath=str(Path(__file__).resolve().parents[1]/'assets/models/aurora.glb'),use_selection=True,export_apply=True)
