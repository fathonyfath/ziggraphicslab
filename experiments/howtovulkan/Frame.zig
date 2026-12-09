const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const Context = @import("Context.zig");

command_buffer: vk.CommandBuffer,
fence: vk.Fence,
image_acquired: vk.Semaphore,
device: vk.DeviceProxy,
command_pool: vk.CommandPool,

const Self = @This();

pub fn create(context: *const Context) !Self {
    const device = context.device;
    const command_pool = context.command_pool;

    var command_buffer: vk.CommandBuffer = undefined;
    try device.allocateCommandBuffers(&.{
        .command_pool = command_pool,
        .level = .primary,
        .command_buffer_count = 1,
    }, @ptrCast(&command_buffer));
    errdefer device.freeCommandBuffers(command_pool, &.{command_buffer});

    // Signaled, so the first wait on it returns at once.
    const fence = try device.createFence(
        &.{ .flags = .{ .signaled = true } },
        null,
    );
    errdefer device.destroyFence(fence, null);

    const image_acquired = try device.createSemaphore(&.{}, null);

    return .{
        .command_buffer = command_buffer,
        .fence = fence,
        .image_acquired = image_acquired,
        .device = device,
        .command_pool = command_pool,
    };
}

pub fn destroy(self: *const Self) void {
    assert(self.fence != .null);
    assert(self.image_acquired != .null);

    self.device.destroySemaphore(self.image_acquired, null);
    self.device.destroyFence(self.fence, null);
    self.device.freeCommandBuffers(self.command_pool, &.{self.command_buffer});
}
