const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const GpuBuffer = @import("GpuBuffer.zig");
const Mesh = @import("Mesh.zig");

/// Vertices from offset 0, then u16 indices from `index_offset`.
buffer: GpuBuffer,
index_offset: vk.DeviceSize,
index_count: u32,

const Self = @This();

/// Copies the mesh into a new buffer. The mesh can be freed afterwards.
pub fn create(context: *const Context, mesh: *const Mesh) !Self {
    assert(mesh.vertices.len > 0);
    assert(mesh.indices.len > 0);

    const vertex_bytes = std.mem.sliceAsBytes(mesh.vertices);
    const index_bytes = std.mem.sliceAsBytes(mesh.indices);

    const buffer = try GpuBuffer.create(context, .{
        .size = vertex_bytes.len + index_bytes.len,
        .usage = .{ .vertex_buffer = true, .index_buffer = true },
    });
    @memcpy(buffer.mapped[0..vertex_bytes.len], vertex_bytes);
    @memcpy(buffer.mapped[vertex_bytes.len..], index_bytes);

    return .{
        .buffer = buffer,
        .index_offset = vertex_bytes.len,
        .index_count = @intCast(mesh.indices.len),
    };
}

pub fn destroy(self: *const Self) void {
    self.buffer.destroy();
}
