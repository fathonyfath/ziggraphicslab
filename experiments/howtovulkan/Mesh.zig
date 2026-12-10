const std = @import("std");
const assert = std.debug.assert;
const assimp = @import("assimp_c");

pub const Vertex = extern struct {
    position: [3]f32,
    normal: [3]f32,
    uv: [2]f32,
};

comptime {
    assert(@sizeOf(Vertex) == 32);
}

vertices: []Vertex,
indices: []u16,

const Self = @This();

/// Loads the first mesh in the file. Frees nothing, and Mesh has no deinit:
/// pass an arena allocator and free the arena when done with the mesh.
pub fn loadLeaky(arena: std.mem.Allocator, path: [:0]const u8) !Self {
    const imported: ?*const assimp.aiScene = assimp.aiImportFile(
        path.ptr,
        assimp.aiProcess_Triangulate |
            assimp.aiProcess_JoinIdenticalVertices |
            assimp.aiProcess_FlipUVs,
    );
    const scene = imported orelse return error.AssimpLoadFailed;
    defer assimp.aiReleaseImport(scene);

    if (scene.mNumMeshes == 0) {
        return error.NoMesh;
    }
    const mesh: *const assimp.aiMesh = scene.mMeshes[0];
    if (mesh.mNormals == null) {
        return error.NoNormals;
    }
    if (mesh.mTextureCoords[0] == null) {
        return error.NoTexCoords;
    }
    // Indices are u16.
    if (mesh.mNumVertices > std.math.maxInt(u16)) {
        return error.TooManyVertices;
    }

    const n = mesh.mNumVertices;
    const vertices = try arena.alloc(Vertex, n);
    for (
        vertices,
        mesh.mVertices[0..n],
        mesh.mNormals[0..n],
        mesh.mTextureCoords[0][0..n],
    ) |*v, p, normal, uv| {
        // Flips Y to match the tutorial, where clip space has Y pointing down.
        v.* = .{
            .position = .{ p.x, -p.y, p.z },
            .normal = .{ normal.x, -normal.y, normal.z },
            .uv = .{ uv.x, uv.y },
        };
    }

    const faces = mesh.mFaces[0..mesh.mNumFaces];
    const indices = try arena.alloc(u16, faces.len * 3);
    for (faces, 0..) |face, f| {
        assert(face.mNumIndices == 3);
        for (face.mIndices[0..3], indices[f * 3 ..][0..3]) |src, *dst| {
            dst.* = @intCast(src);
        }
    }

    return .{
        .vertices = vertices,
        .indices = indices,
    };
}
