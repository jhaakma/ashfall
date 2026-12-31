--[[
    This script provides a function to dynamically re-calculate normals on a NiTriShapeData structure.
    Uses ffi to run quick enough to call each frame, useful for calling during a shapekey animation.
]]

local ffi = require("ffi")

ffi.cdef([[
    typedef struct {
        float x;
        float y;
    } NiPoint2;

    typedef struct {
        float x;
        float y;
        float z;
    } NiPoint3;

    typedef struct {
        unsigned char b;
        unsigned char g;
        unsigned char r;
        unsigned char a;
    } NiColorA;

    typedef struct {
        unsigned short v0;
        unsigned short v1;
        unsigned short v2;
    } Triangle;

    typedef struct {
        void* vtable;
        int refCount;
        unsigned short vertexCount;
        unsigned short textureSets;
        NiPoint3 center;
        float radius;
        NiPoint3* vertex;
        NiPoint3* normal;
        NiColorA* color;
        NiPoint2* textureCoords;
        unsigned int uniqueID;
        unsigned short revisionID;
        char padding[2];
        unsigned short triangleCount;
        unsigned int triangleListLength;
        Triangle* triangleList;
        void* sharedNormals;
        unsigned short sharedNormalsArraySize;
    } NiTriShapeData;

]])

local NormalsHack = {}
local pointSize = ffi.sizeof("NiPoint3")

-- Match split UV vertices once, before the animation begins. The authored
-- normal distinguishes hard edges and opposite sides of a thin clay wall.
local function seamKey(v, n)
    return ("%d,%d,%d,%d,%d,%d"):format(
        math.floor(v.x * 10000 + 0.5), math.floor(v.y * 10000 + 0.5), math.floor(v.z * 10000 + 0.5),
        math.floor(n.x * 1000 + 0.5), math.floor(n.y * 1000 + 0.5), math.floor(n.z * 1000 + 0.5))
end

local function add(n, x, y, z)
    n.x, n.y, n.z = n.x + x, n.y + y, n.z + z
end

-- Triangles and vertex indices in the native arrays are zero-based.
-- Sum area-weighted face normals before normalizing each smooth group.
local function rebuild(data, shared)
    local vertex, normal = data.vertex, data.normal
    ffi.fill(normal, data.vertexCount * pointSize, 0)
    for i = 0, data.triangleCount - 1 do
        local triangle = data.triangleList[i]
        local a, b, c = triangle.v0, triangle.v1, triangle.v2
        local p, q, r = vertex[a], vertex[b], vertex[c]
        local ux, uy, uz = q.x - p.x, q.y - p.y, q.z - p.z
        local vx, vy, vz = r.x - p.x, r.y - p.y, r.z - p.z
        local x, y, z = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        add(normal[shared[a]], x, y, z)
        add(normal[shared[b]], x, y, z)
        add(normal[shared[c]], x, y, z)
    end
    for i = 0, data.vertexCount - 1 do
        local first = shared[i]
        if first ~= i then
            normal[i] = normal[first]
        else
            local n = normal[i]
            local length = math.sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            if length > 0 then
                n.x, n.y, n.z = n.x / length, n.y / length, n.z / length
            end
        end
    end
end

-- The temporary clay stage has open ends embedded in the wet body.
-- Their authored normals match the complete joint at the handoff.
-- Rebuilding from just the exposed side would give each end a hard rim.
local function openEnds(data, shared)
    local edges = {}
    local function edge(a, b)
        local reverse = b * 65536 + a
        if edges[reverse] then
            edges[reverse] = nil
        else
            edges[a * 65536 + b] = a
        end
    end
    for i = 0, data.triangleCount - 1 do
        local t = data.triangleList[i]
        local a, b, c = shared[t.v0], shared[t.v1], shared[t.v2]
        edge(a, b)
        edge(b, c)
        edge(c, a)
    end
    local saved = {}
    for _, first in pairs(edges) do
        saved[first] = ffi.new("NiPoint3", data.normal[first])
    end
    for i = 0, data.vertexCount - 1 do
        saved[i] = saved[shared[i]]
    end
    return saved
end

---@param shapeData niTriShapeData
---@param preserveEnds? boolean
---@return fun()
function NormalsHack.prepare(shapeData, preserveEnds)
    local function geometry()
        return ffi.cast("NiTriShapeData*", mwse.memory.addressOf(shapeData))[0]
    end
    assert(shapeData, "Missing wheel geometry")
    local data = geometry()
    assert(data.vertexCount > 0 and data.triangleCount > 0, "Empty wheel geometry")
    assert(data.normal ~= nil and data.vertex ~= nil and data.triangleList ~= nil, "Incomplete wheel geometry")
    for i = 0, data.triangleCount - 1 do
        local t = data.triangleList[i]
        assert(t.v0 < data.vertexCount and t.v1 < data.vertexCount and t.v2 < data.vertexCount, "Invalid wheel triangle")
    end
    local firstByKey = {}
    local shared = ffi.new("uint16_t[?]", data.vertexCount)
    for i = 0, data.vertexCount - 1 do
        local key = seamKey(data.vertex[i], data.normal[i])
        firstByKey[key] = firstByKey[key] or i
        shared[i] = firstByKey[key]
    end
    local saved = preserveEnds and openEnds(data, shared)
    return function()
        local current = geometry()
        rebuild(current, shared)
        if saved then
            for i, n in pairs(saved) do current.normal[i] = n end
        end
    end
end

return NormalsHack
