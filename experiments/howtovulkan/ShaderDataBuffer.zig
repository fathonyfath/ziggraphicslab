const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const GpuBuffer = @import("GpuBuffer.zig");
const shader = @import("shader.zig");

buffer: GpuBuffer,
/// Pushed to the shader, which reads ShaderData through it.
device_address: vk.DeviceAddress,

const Self = @This();

/// A buffer that holds one ShaderData.
pub fn create(context: *const Context) !Self {
    const buffer = try GpuBuffer.create(context, .{
        .size = @sizeOf(shader.ShaderData),
        .usage = .{ .shader_device_address = true },
    });
    const device_address = context.device.getBufferDeviceAddress(&.{
        .buffer = buffer.buffer,
    });
    assert(device_address != 0);

    return .{
        .buffer = buffer,
        .device_address = device_address,
    };
}

pub fn write(self: *const Self, data: *const shader.ShaderData) void {
    @memcpy(self.buffer.mapped, std.mem.asBytes(data));
}

pub fn destroy(self: *const Self) void {
    self.buffer.destroy();
}
