const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");

/// A 2D view of the first layer of `image`, from mip level 0 up to
/// `level_count`.
pub fn create(
    device: vk.DeviceProxy,
    image: vk.Image,
    format: vk.Format,
    aspect: vk.ImageAspectFlags,
    level_count: u32,
) !vk.ImageView {
    assert(image != .null);
    assert(format != .undefined);
    assert(level_count > 0);

    return device.createImageView(&.{
        .image = image,
        .view_type = .@"2d",
        .format = format,
        .components = .{
            .r = .identity,
            .g = .identity,
            .b = .identity,
            .a = .identity,
        },
        .subresource_range = .{
            .aspect_mask = aspect,
            .base_mip_level = 0,
            .level_count = level_count,
            .base_array_layer = 0,
            .layer_count = 1,
        },
    }, null);
}
