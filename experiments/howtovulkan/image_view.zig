const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");

/// A 2D view of the first mip level and layer of `image`.
pub fn create(
    device: vk.DeviceProxy,
    image: vk.Image,
    format: vk.Format,
    aspect: vk.ImageAspectFlags,
) !vk.ImageView {
    assert(image != .null);
    assert(format != .undefined);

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
            .level_count = 1,
            .base_array_layer = 0,
            .layer_count = 1,
        },
    }, null);
}
