const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const vma = @import("vma");
const Context = @import("Context.zig");
const image_view = @import("image_view.zig");

image: vk.Image,
allocation: vma.Allocation,
view: vk.ImageView,
device: vk.DeviceProxy,
memory_allocator: vma.Allocator,

const Self = @This();

pub const Options = struct {
    format: vk.Format,
    extent: vk.Extent2D,
    usage: vk.ImageUsageFlags,
    aspect: vk.ImageAspectFlags,
    mip_levels: u32 = 1,
    /// Gives the image its own memory block instead of sharing one.
    dedicated_memory: bool = true,
};

/// A 2D image with one layer. The view covers every mip level.
pub fn create(context: *const Context, options: Options) !Self {
    assert(options.extent.width > 0);
    assert(options.extent.height > 0);
    assert(options.mip_levels > 0);

    const image_info: vk.ImageCreateInfo = .{
        .image_type = .@"2d",
        .format = options.format,
        .extent = .{
            .width = options.extent.width,
            .height = options.extent.height,
            .depth = 1,
        },
        .mip_levels = options.mip_levels,
        .array_layers = 1,
        .samples = .{ .@"1" = true },
        .tiling = .optimal,
        .usage = options.usage,
        .initial_layout = .undefined,
        .sharing_mode = .exclusive,
    };

    const memory_allocator = context.memory_allocator;
    const created = try memory_allocator.createImage(&image_info, &.{
        .flags = .{ .dedicated_memory = options.dedicated_memory },
        .usage = .auto,
    }, null);
    errdefer created.destroy(memory_allocator);

    const device = context.device;
    const view = try image_view.create(
        device,
        created.image,
        options.format,
        options.aspect,
        options.mip_levels,
    );

    return .{
        .image = created.image,
        .allocation = created.allocation,
        .view = view,
        .device = device,
        .memory_allocator = memory_allocator,
    };
}

pub fn destroy(self: *const Self) void {
    assert(self.image != .null);
    assert(self.view != .null);

    self.device.destroyImageView(self.view, null);
    self.memory_allocator.destroyImage(self.image, self.allocation);
}
