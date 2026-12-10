const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const vma = @import("vma");
const Context = @import("Context.zig");

buffer: vk.Buffer,
allocation: vma.Allocation,
/// The whole buffer, mapped for the CPU to write. Stays mapped until
/// `destroy`.
mapped: []u8,
memory_allocator: vma.Allocator,

const Self = @This();

pub const Options = struct {
    size: vk.DeviceSize,
    usage: vk.BufferUsageFlags,
    /// Lets VMA pick VRAM the CPU can't map, if that's faster for the GPU.
    /// Then create returns error.NotHostVisible. Staging buffers don't
    /// need fast GPU access, so they turn this off.
    allow_transfer_instead: bool = true,
};

/// A buffer in host-visible memory, written through `mapped`.
pub fn create(context: *const Context, options: Options) !Self {
    assert(options.size > 0);

    const memory_allocator = context.memory_allocator;
    // With allow_transfer_instead, VMA prefers VRAM the CPU can map (BAR).
    // It may fall back to VRAM the CPU can't map, which would need a staging
    // upload that isn't written.
    const allow_transfer_instead = options.allow_transfer_instead;
    var allocation_info: vma.AllocationInfo = undefined;
    const created = try memory_allocator.createBuffer(&.{
        .size = options.size,
        .usage = options.usage,
        .sharing_mode = .exclusive,
    }, &.{
        .flags = .{
            .host_access_sequential_write = true,
            .host_access_allow_transfer_instead = allow_transfer_instead,
            .mapped = true,
        },
        .usage = .auto,
    }, &allocation_info);
    errdefer created.destroy(memory_allocator);

    // VMA leaves memory the CPU can't map unmapped.
    const p_mapped_data = allocation_info.p_mapped_data orelse
        return error.NotHostVisible;
    const mapped: [*]u8 = @ptrCast(p_mapped_data);

    return .{
        .buffer = created.buffer,
        .allocation = created.allocation,
        .mapped = mapped[0..@intCast(options.size)],
        .memory_allocator = memory_allocator,
    };
}

pub fn destroy(self: *const Self) void {
    assert(self.buffer != .null);

    self.memory_allocator.destroyBuffer(self.buffer, self.allocation);
}
