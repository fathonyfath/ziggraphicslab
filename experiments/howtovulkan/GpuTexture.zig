const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const GpuBuffer = @import("GpuBuffer.zig");
const GpuImage = @import("GpuImage.zig");
const KtxTexture = @import("KtxTexture.zig");

image: GpuImage,
sampler: vk.Sampler,

const Self = @This();

/// Enough for a 32768x32768 image.
const levels_max = 16;

/// Uploads every mip level and waits until the GPU is done, so `texture`
/// can be freed afterwards.
pub fn create(context: *const Context, texture: *const KtxTexture) !Self {
    const level_count = texture.texture.numLevels;
    assert(level_count > 0);
    assert(level_count <= levels_max);

    const image = try GpuImage.create(context, .{
        .format = @enumFromInt(texture.vkFormat()),
        .extent = .{
            .width = texture.texture.baseWidth,
            .height = texture.texture.baseHeight,
        },
        .usage = .{ .transfer_dst = true, .sampled = true },
        .aspect = .{ .color = true },
        .mip_levels = level_count,
        .dedicated_memory = false,
    });
    errdefer image.destroy();

    try upload(context, texture, image.image);

    // The address modes, compare op and border color are the zero values
    // the tutorial's C++ initializer leaves them at.
    const sampler = try context.device.createSampler(&.{
        .mag_filter = .linear,
        .min_filter = .linear,
        .mipmap_mode = .linear,
        .address_mode_u = .repeat,
        .address_mode_v = .repeat,
        .address_mode_w = .repeat,
        .mip_lod_bias = 0.0,
        .anisotropy_enable = .true,
        .max_anisotropy = 8.0,
        .compare_enable = .false,
        .compare_op = .never,
        .min_lod = 0.0,
        .max_lod = @floatFromInt(level_count),
        .border_color = .float_transparent_black,
        .unnormalized_coordinates = .false,
    }, null);

    return .{
        .image = image,
        .sampler = sampler,
    };
}

pub fn destroy(self: *const Self) void {
    assert(self.sampler != .null);

    self.image.device.destroySampler(self.sampler, null);
    self.image.destroy();
}

/// Copies every level through a staging buffer and leaves the image ready
/// to sample. Blocks until the GPU is done.
fn upload(
    context: *const Context,
    texture: *const KtxTexture,
    image: vk.Image,
) !void {
    const data = texture.data();
    const staging = try GpuBuffer.create(context, .{
        .size = data.len,
        .usage = .{ .transfer_src = true },
        .allow_transfer_instead = false,
    });
    defer staging.destroy();
    @memcpy(staging.mapped, data);

    const device = context.device;
    const command_pool = context.command_pool;

    var command_buffer: vk.CommandBuffer = undefined;
    try device.allocateCommandBuffers(&.{
        .command_pool = command_pool,
        .level = .primary,
        .command_buffer_count = 1,
    }, @ptrCast(&command_buffer));
    defer device.freeCommandBuffers(command_pool, &.{command_buffer});

    try device.beginCommandBuffer(command_buffer, &.{
        .flags = .{ .one_time_submit = true },
    });
    try uploadRecord(device, command_buffer, texture, staging.buffer, image);
    try device.endCommandBuffer(command_buffer);

    const fence = try device.createFence(&.{}, null);
    defer device.destroyFence(fence, null);

    const command_buffer_info: vk.CommandBufferSubmitInfo = .{
        .command_buffer = command_buffer,
        .device_mask = 0,
    };
    try device.queueSubmit2(context.queue, &.{.{
        .command_buffer_info_count = 1,
        .p_command_buffer_infos = @ptrCast(&command_buffer_info),
    }}, fence);
    _ = try device.waitForFences(&.{fence}, .true, std.math.maxInt(u64));
}

fn uploadRecord(
    device: vk.DeviceProxy,
    command_buffer: vk.CommandBuffer,
    texture: *const KtxTexture,
    source: vk.Buffer,
    image: vk.Image,
) !void {
    const level_count = texture.texture.numLevels;
    assert(level_count > 0);
    assert(level_count <= levels_max);

    const range: vk.ImageSubresourceRange = .{
        .aspect_mask = .{ .color = true },
        .base_mip_level = 0,
        .level_count = level_count,
        .base_array_layer = 0,
        .layer_count = 1,
    };

    const to_transfer: vk.ImageMemoryBarrier2 = .{
        .src_stage_mask = .{},
        .src_access_mask = .{},
        .dst_stage_mask = .{ .all_transfer = true },
        .dst_access_mask = .{ .transfer_write = true },
        .old_layout = .undefined,
        .new_layout = .transfer_dst_optimal,
        .src_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
        .dst_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
        .image = image,
        .subresource_range = range,
    };
    device.cmdPipelineBarrier2(command_buffer, &.{
        .image_memory_barrier_count = 1,
        .p_image_memory_barriers = @ptrCast(&to_transfer),
    });

    const width = texture.texture.baseWidth;
    const height = texture.texture.baseHeight;
    var regions: [levels_max]vk.BufferImageCopy = undefined;
    for (regions[0..level_count], 0..) |*region, index| {
        const level: u32 = @intCast(index);
        const shift: u5 = @intCast(level);
        region.* = .{
            .buffer_offset = try texture.levelOffset(level),
            // Zero means the rows are tightly packed.
            .buffer_row_length = 0,
            .buffer_image_height = 0,
            .image_subresource = .{
                .aspect_mask = .{ .color = true },
                .mip_level = level,
                .base_array_layer = 0,
                .layer_count = 1,
            },
            .image_offset = .{ .x = 0, .y = 0, .z = 0 },
            .image_extent = .{
                .width = @max(1, width >> shift),
                .height = @max(1, height >> shift),
                .depth = 1,
            },
        };
    }
    device.cmdCopyBufferToImage(
        command_buffer,
        source,
        image,
        .transfer_dst_optimal,
        regions[0..level_count],
    );

    const to_read: vk.ImageMemoryBarrier2 = .{
        .src_stage_mask = .{ .all_transfer = true },
        .src_access_mask = .{ .transfer_write = true },
        .dst_stage_mask = .{ .fragment_shader = true },
        .dst_access_mask = .{ .shader_read = true },
        .old_layout = .transfer_dst_optimal,
        .new_layout = .read_only_optimal,
        .src_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
        .dst_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
        .image = image,
        .subresource_range = range,
    };
    device.cmdPipelineBarrier2(command_buffer, &.{
        .image_memory_barrier_count = 1,
        .p_image_memory_barriers = @ptrCast(&to_read),
    });
}
