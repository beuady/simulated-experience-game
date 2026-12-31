"""《早点》HD-2D 3D 化 —— Blender 资产构建公共库（纯数据 API，无需打开界面）。

约定：
- 设计坐标与 Godot 一致：X 向右，Y 向上，Z 朝向镜头（玩家）。
- 导出 glTF 时由 Blender 转换到 Y-up，Godot 里读到的坐标就是设计坐标。
- 像素贴图全部在这里用 numpy 程序化生成并存成 PNG（sRGB，最近邻采样）。
"""

import os

import bpy
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT_DIR = os.path.join(ROOT, "assets", "3d")
TEX_DIR = os.path.join(OUT_DIR, "tex")

# 像素密度：1 米 = 16 像素（贴图瓦片按 2m = 32px 设计）
PX_PER_M = 16.0


# ---------------------------------------------------------------------------
# 场景 / 消息
# ---------------------------------------------------------------------------

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(TEX_DIR, exist_ok=True)


def ensure_dir(path):
    os.makedirs(path, exist_ok=True)


# ---------------------------------------------------------------------------
# 像素画布：以「左上角为 (0,0)、向下为 +y」的直觉坐标绘制，最后翻成 Blender 的 bottom-up
# ---------------------------------------------------------------------------

class PixCanvas:
    def __init__(self, w, h, fill=(0.0, 0.0, 0.0, 1.0)):
        self.w = w
        self.h = h
        self.buf = np.zeros((h, w, 4), dtype=np.float32)
        self.buf[:, :] = fill

    def px(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.buf[y, x, :3] = c[:3]
            if len(c) > 3:
                self.buf[y, x, 3] = c[3]

    def rect(self, x0, y0, x1, y1, c):
        for y in range(y0, y1):
            for x in range(x0, x1):
                self.px(x, y, c)

    def hline(self, x0, x1, y, c):
        self.rect(x0, y, x1, y + 1, c)

    def vline(self, x, y0, y1, c):
        self.rect(x, y0, x + 1, y1, c)

    def border(self, c, t=1):
        self.rect(0, 0, self.w, t, c)
        self.rect(0, self.h - t, self.w, self.h, c)
        self.rect(0, 0, t, self.h, c)
        self.rect(self.w - t, 0, self.w, self.h, c)

    def to_rgba(self):
        # 翻转成 bottom-up（Blender 图像行 0 = 底部）
        return np.ascontiguousarray(self.buf[::-1, :, :])


def hexc(s, mul=1.0, add=0.0):
    s = s.lstrip("#")
    r, g, b = (int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return (min(1.0, max(0.0, r * mul + add)), min(1.0, max(0.0, g * mul + add)), min(1.0, max(0.0, b * mul + add)), 1.0)


def jitter(c, rng, amt=0.015):
    d = float(rng.uniform(-amt, amt))
    return (min(1.0, max(0.0, c[0] + d)), min(1.0, max(0.0, c[1] + d)), min(1.0, max(0.0, c[2] + d)), 1.0)


# ---------------------------------------------------------------------------
# 图像 → bpy.data.images（存盘 + 可嵌入 glb）
# ---------------------------------------------------------------------------

def make_image(name, rgba_bottom_up):
    """把「左上角为原点的 sRGB 画布」写成 PNG。

    注意：Blender 的 bpy 图像像素缓冲在 8-bit PNG 保存时是直接按字节落盘的（不会再做
    线性→sRGB 编码），所以这里直接把画布里的 sRGB 0..1 数值写进去，存出来的 PNG 与
    画布逐像素一致（已用解码 PNG 校验过）。
    """
    h, w = rgba_bottom_up.shape[0], rgba_bottom_up.shape[1]
    arr = np.ascontiguousarray(rgba_bottom_up, dtype=np.float32)
    img = bpy.data.images.new(name, width=w, height=h, alpha=True)
    img.colorspace_settings.name = "sRGB"
    img.alpha_mode = "STRAIGHT"
    img.pixels.foreach_set(arr.ravel())
    path = os.path.join(TEX_DIR, name + ".png")
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


# ---------------------------------------------------------------------------
# 材质
# ---------------------------------------------------------------------------

def _new_mat(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Roughness"].default_value = 0.95
    bsdf.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.15
    return mat, nt, bsdf


def srgb1_to_linear(c):
    c = min(1.0, max(0.0, float(c)))
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def lin4(c):
    """把 sRGB 颜色（hexc 的返回值）转成 Blender/glTF 用的线性色。"""
    return (srgb1_to_linear(c[0]), srgb1_to_linear(c[1]), srgb1_to_linear(c[2]), 1.0)


def mat_flat(name, color, rough=0.95, emission=None, emission_strength=0.0):
    mat, nt, bsdf = _new_mat(name)
    bsdf.inputs["Base Color"].default_value = lin4(color)
    bsdf.inputs["Roughness"].default_value = rough
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = lin4(emission)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def mat_tex(name, image, rough=0.95, emission_strength=0.0, tint=None):
    mat, nt, bsdf = _new_mat(name)
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    tex.interpolation = "Closest"
    tex.location = (-320, 160)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    if tint is not None:
        mix = nt.nodes.new("ShaderNodeMixRGB")
        mix.blend_type = "MULTIPLY"
        mix.inputs["Fac"].default_value = 1.0
        mix.inputs["Color2"].default_value = tint
        mix.location = (-120, 160)
        nt.links.new(tex.outputs["Color"], mix.inputs["Color1"])
        nt.links.new(mix.outputs["Color"], bsdf.inputs["Base Color"])
    if emission_strength > 0.0:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


# ---------------------------------------------------------------------------
# 网格工具：设计坐标 (x 右, y 上, z 朝向镜头) → Blender (x, -z, y)
# ---------------------------------------------------------------------------

def to_bl(v):
    return (v[0], -v[2], v[1])


def _link(obj, parent):
    col = bpy.context.scene.collection
    col.objects.link(obj)
    if parent is not None:
        obj.parent = parent
    return obj


def add_empty(name, loc=(0.0, 0.0, 0.0), parent=None):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_size = 0.1
    obj.location = to_bl(loc)
    return _link(obj, parent)


def _mesh_obj(name, verts, faces, uvs, mat, parent, loc, rot_x=0.0):
    """verts/faces/uvs 都在设计坐标下；uvs 与 faces 一一对应（每面 4 个或 3 个 uv）。"""
    if rot_x != 0.0:
        a = np.radians(rot_x)
        ca, sa = np.cos(a), np.sin(a)
        rv = []
        for (x, y, z) in verts:
            rv.append((x, y * ca - z * sa, y * sa + z * ca))
        verts = rv
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([to_bl(v) for v in verts], [], faces)
    mesh.update()
    uv_layer = mesh.uv_layers.new(name="UVMap")
    li = 0
    for fi, face in enumerate(faces):
        fuv = uvs[fi]
        for k in range(len(face)):
            uv_layer.data[li].uv = fuv[k]
            li += 1
    if mat is not None:
        mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    obj.location = to_bl(loc)
    return _link(obj, parent)


def add_box(name, center, size, mat, parent=None, uv_scale=0.5, uv_offset=(0.0, 0.0),
            unit=False, rot_x=0.0):
    """长方体。unit=True 时每面 UV 都是 0..1（贴图整幅贴上去）；否则按世界尺寸平铺。"""
    hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
    ox, oy, oz = center[0], center[1], center[2]

    def P(x, y, z):
        return (x, y, z)  # 局部坐标，位置交给对象 location

    c = [
        P(-hx, -hy, -hz), P(+hx, -hy, -hz), P(+hx, -hy, +hz), P(-hx, -hy, +hz),
        P(-hx, +hy, -hz), P(+hx, +hy, -hz), P(+hx, +hy, +hz), P(-hx, +hy, +hz),
    ]
    # 每个面：顶点索引 + 平面投影得到的 (u, v) 值（未缩放）
    s = uv_scale
    ou, ov = uv_offset
    faces = []
    uvs = []
    # front (+z): [c3,c2,c6,c7] ; u=x, v=y
    faces.append([3, 2, 6, 7])
    uvs.append([((c[i][0] * s + ou), (c[i][1] * s + ov)) for i in (3, 2, 6, 7)])
    # back (-z): [c1,c0,c4,c5] ; u=-x, v=y
    faces.append([1, 0, 4, 5])
    uvs.append([((-c[i][0] * s + ou), (c[i][1] * s + ov)) for i in (1, 0, 4, 5)])
    # right (+x): [c2,c1,c5,c6] ; u=-z, v=y
    faces.append([2, 1, 5, 6])
    uvs.append([((-c[i][2] * s + ou), (c[i][1] * s + ov)) for i in (2, 1, 5, 6)])
    # left (-x): [c0,c3,c7,c4] ; u=z, v=y
    faces.append([0, 3, 7, 4])
    uvs.append([((c[i][2] * s + ou), (c[i][1] * s + ov)) for i in (0, 3, 7, 4)])
    # top (+y): [c7,c6,c5,c4] ; u=x, v=z
    faces.append([7, 6, 5, 4])
    uvs.append([((c[i][0] * s + ou), (c[i][2] * s + ov)) for i in (7, 6, 5, 4)])
    # bottom (-y): [c0,c1,c2,c3] ; u=x, v=-z
    faces.append([0, 1, 2, 3])
    uvs.append([((c[i][0] * s + ou), (-c[i][2] * s + ov)) for i in (0, 1, 2, 3)])

    if unit:
        uvs = [[(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)] for _ in faces]
    return _mesh_obj(name, c, faces, uvs, mat, parent, center, rot_x)


def add_quad(name, center, w, h, mat, parent=None, uv_rect=(0.0, 0.0, 1.0, 1.0), facing="+z"):
    """朝向镜头的单面片（默认 +Z）。uv_rect=(u0,v0,u1,v1) 支持贴图集子区域 / 平铺 uv>1。"""
    hw, hh = w * 0.5, h * 0.5
    u0, v0, u1, v1 = uv_rect
    if facing == "+z":
        verts = [(-hw, -hh, 0.0), (+hw, -hh, 0.0), (+hw, +hh, 0.0), (-hw, +hh, 0.0)]
    elif facing == "-z":
        verts = [(+hw, -hh, 0.0), (-hw, -hh, 0.0), (-hw, +hh, 0.0), (+hw, +hh, 0.0)]
    else:
        raise ValueError(facing)
    faces = [[0, 1, 2, 3]]
    uvs = [[(u0, v0), (u1, v0), (u1, v1), (u0, v1)]]
    return _mesh_obj(name, verts, faces, uvs, mat, parent, center)


def add_cylinder(name, center, radius, height, segs, mat, parent=None, axis="y",
                 uv_scale=PX_PER_M / 2.0, uv_offset=(0.0, 0.0), cap_mat=None, cap_uv_scale=None,
                 top_uv_rect=None, radius_top=None):
    """圆柱：axis='y' 竖直（蒸笼/瓶子），axis='z' 朝镜头（车轮）。"""
    rt = radius if radius_top is None else radius_top
    verts = []
    for i in range(segs):
        a = 2.0 * np.pi * i / segs
        verts.append((np.cos(a) * radius, -height * 0.5, np.sin(a) * radius))  # 下环
    for i in range(segs):
        a = 2.0 * np.pi * i / segs
        verts.append((np.cos(a) * rt, +height * 0.5, np.sin(a) * rt))         # 上环
    # 底部中心 / 顶部中心
    verts.append((0.0, -height * 0.5, 0.0))
    verts.append((0.0, +height * 0.5, 0.0))
    cb = 2 * segs
    ct = 2 * segs + 1
    s = uv_scale
    ou, ov = uv_offset
    faces = []
    uvs = []
    circ = 2.0 * np.pi * radius
    # 侧面：向外 CCW = [b_i, t_i, t_{i+1}, b_{i+1}]
    for i in range(segs):
        j = (i + 1) % segs
        faces.append([i, segs + i, segs + j, j])
        u0 = ou + circ * (i / segs) * s * (1.0 / max(circ, 1e-6)) * circ  # 等价 u = 周长*i/n*s
        u0 = ou + (circ * i / segs) * s
        u1 = ou + (circ * (i + 1) / segs) * s
        uvs.append([(u0, ov), (u0, ov + height * s), (u1, ov + height * s), (u1, ov)])
    # 顶面（三角扇，被分配默认 uv）
    top_faces = []
    top_uvs = []
    for i in range(segs):
        j = (i + 1) % segs
        top_faces.append([ct, segs + j, segs + i])
        if top_uv_rect is None:
            top_uvs.append([(0.5, 0.5), (0.5 + 0.5 * np.cos(2 * np.pi * j / segs), 0.5 + 0.5 * np.sin(2 * np.pi * j / segs)),
                            (0.5 + 0.5 * np.cos(2 * np.pi * i / segs), 0.5 + 0.5 * np.sin(2 * np.pi * i / segs))])
        else:
            u0, v0, u1, v1 = top_uv_rect
            def tp(k):
                a = 2 * np.pi * k / segs
                return (0.5 * (u0 + u1) + 0.5 * (u1 - u0) * np.cos(a), 0.5 * (v0 + v1) + 0.5 * (v1 - v0) * np.sin(a))
            top_uvs.append([tp(0) if False else ((u0 + u1) * 0.5, (v0 + v1) * 0.5), tp(j), tp(i)])
    # 底面
    bot_faces = []
    bot_uvs = []
    for i in range(segs):
        j = (i + 1) % segs
        bot_faces.append([cb, i, j])
        bot_uvs.append([(0.5, 0.5), (0.5 + 0.5 * np.cos(2 * np.pi * i / segs), 0.5 + 0.5 * np.sin(2 * np.pi * i / segs)),
                        (0.5 + 0.5 * np.cos(2 * np.pi * j / segs), 0.5 + 0.5 * np.sin(2 * np.pi * j / segs))])

    # 侧面用 mat；顶/底如果给 cap_mat 就第二个材质槽
    all_faces = faces + top_faces + bot_faces
    all_uvs = uvs + top_uvs + bot_uvs
    if axis == "y":
        vv = verts
    else:  # axis='z'：把 (x, y, z) 换成 (x, -z, y) 即绕 X 轴转 90°
        vv = [(x, -z, y) for (x, y, z) in verts]
        # 旋转换手性不影响面序（旋转），但 uv 顺序保持不变即可
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([to_bl(v) for v in vv], [], all_faces)
    mesh.update()
    uv_layer = mesh.uv_layers.new(name="UVMap")
    li = 0
    for fuv in all_uvs:
        for uv in fuv:
            uv_layer.data[li].uv = uv
            li += 1
    if mat is not None:
        mesh.materials.append(mat)
    if cap_mat is not None:
        mesh.materials.append(cap_mat)
        n_side = len(faces)
        for pi, poly in enumerate(mesh.polygons):
            if pi >= n_side:
                poly.material_index = 1
    obj = bpy.data.objects.new(name, mesh)
    obj.location = to_bl(center)
    return _link(obj, parent)


# ---------------------------------------------------------------------------
# 导出
# ---------------------------------------------------------------------------

def export_glb(filename):
    path = os.path.join(OUT_DIR, filename)
    ensure_dir(OUT_DIR)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        export_apply=True,
        export_yup=True,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )
    print(f"[blender] exported {path}")
