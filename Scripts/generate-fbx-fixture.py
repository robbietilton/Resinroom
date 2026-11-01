"""Generate a small binary FBX fixture equivalent to Tests/Fixtures/Imports/quad.fbx."""
from pathlib import Path
import struct
import zlib

def prop(value):
    if isinstance(value, str):
        data = value.encode()
        return b'S' + struct.pack('<I', len(data)) + data
    if isinstance(value, int):
        return b'L' + struct.pack('<q', value)
    if isinstance(value, float):
        return b'D' + struct.pack('<d', value)
    kind, data = value
    raw = struct.pack('<' + kind * len(data), *data)
    packed = zlib.compress(raw)
    return kind.encode() + struct.pack('<III', len(data), 1, len(packed)) + packed

def node(name, properties=(), children=()):
    return name, properties, children

def encode(tree, offset):
    name, properties, children = tree
    name = name.encode()
    data = b''.join(map(prop, properties))
    position = offset + 13 + len(name) + len(data)
    encoded = b''
    for child in children:
        part = encode(child, position)
        encoded += part
        position += len(part)
    if children:
        encoded += bytes(13)
    end = offset + 13 + len(name) + len(data) + len(encoded)
    return struct.pack('<IIIB', end, len(properties), len(data), len(name)) + name + data + encoded

axes = [('UpAxis', 2), ('UpAxisSign', 1), ('FrontAxis', 1), ('FrontAxisSign', -1), ('CoordAxis', 0), ('CoordAxisSign', 1)]
roots = [
    node('FBXHeaderExtension', children=[node('FBXHeaderVersion', [1003]), node('FBXVersion', [7400])]),
    node('GlobalSettings', children=[node('Version', [1000]), node('Properties70', children=[
        *[node('P', [name, 'int', 'Integer', '', value]) for name, value in axes],
        node('P', ['UnitScaleFactor', 'double', 'Number', '', 1.0])])]),
    node('Objects', children=[
        node('Geometry', [100, 'Geometry::Quad', 'Mesh'], [node('Vertices', [('d', [0.,0.,0.,2.,0.,0.,2.,3.,0.,0.,3.,0.])]), node('PolygonVertexIndex', [('i', [0,1,2,-4])])]),
        node('Model', [200, 'Model::Quad', 'Mesh'], [node('Version', [232]), node('Properties70', children=[node('P', ['Lcl Translation','Lcl Translation','','A',1.0,2.0,3.0])])])]),
    node('Connections', children=[node('C', ['OO',100,200]), node('C', ['OO',200,0])]),
]
result = b'Kaydara FBX Binary  \x00\x1a\x00' + struct.pack('<I', 7400)
for root in roots:
    result += encode(root, len(result))
result += bytes(13)
Path('Tests/Fixtures/Imports/quad-binary.fbx').write_bytes(result)
