const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const vma = @import("vma");
const Context = @import("Context.zig");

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
};

/// A 2D image with one mip level and one layer, in its own allocation.
pub fn create(context: *const Context, options: Options) !Self {
    assert(options.extent.width > 0);
    assert(options.extent.height > 0);

    const image_info: vk.ImageCreateInfo = .{
        .image_type = .@"2d",
        .format = options.format,
        .extent = .{
            .width = options.extent.width,
            .height = options.extent.height,
            .depth = 1,
        },
        .mip_levels = 1,
        .array_layers = 1,
        .samples = .{ .@"1" = true },
        .tiling = .optimal,
        .usage = options.usage,
        .initial_layout = .undefined,
        .sharing_mode = .exclusive,
    };

    const memory_allocator = context.memory_allocator;
    const created = try memory_allocator.createImage(&image_info, &.{
        .flags = .{ .dedicated_memory = true },
        .usage = .auto,
    }, null);
    errdefer created.destroy(memory_allocator);

    const view_info: vk.ImageViewCreateInfo = .{
        .image = created.image,
        .view_type = .@"2d",
        .format = options.format,
        .components = .{
            .r = .identity,
            .g = .identity,
            .b = .identity,
            .a = .identity,
        },
        .subresource_range = .{
            .aspect_mask = options.aspect,
            .base_mip_level = 0,
            .level_count = 1,
            .base_array_layer = 0,
            .layer_count = 1,
        },
    };
    const device = context.device;
    const view = try device.createImageView(&view_info, null);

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
