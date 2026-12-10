const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const GpuTexture = @import("GpuTexture.zig");

/// Binding 0: an array of combined image samplers for the fragment shader.
/// The pipeline layout needs it.
layout: vk.DescriptorSetLayout,
pool: vk.DescriptorPool,
/// Holds every texture. Bound once per frame; shaders index into it.
set: vk.DescriptorSet,
device: vk.DeviceProxy,

const Self = @This();

const textures_max = 16;

/// The set refers to the textures' views and samplers, so destroy it before
/// the textures.
pub fn create(context: *const Context, textures: []const GpuTexture) !Self {
    assert(textures.len > 0);
    assert(textures.len <= textures_max);

    const device = context.device;
    const texture_count: u32 = @intCast(textures.len);

    // The shader declares an unsized array; the count is set per set below.
    const binding_flags: vk.DescriptorBindingFlags = .{
        .variable_descriptor_count = true,
    };
    const binding_flags_info: vk.DescriptorSetLayoutBindingFlagsCreateInfo = .{
        .binding_count = 1,
        .p_binding_flags = @ptrCast(&binding_flags),
    };
    const binding: vk.DescriptorSetLayoutBinding = .{
        .binding = 0,
        .descriptor_type = .combined_image_sampler,
        .descriptor_count = texture_count,
        .stage_flags = .{ .fragment = true },
    };
    const layout = try device.createDescriptorSetLayout(&.{
        .p_next = &binding_flags_info,
        .binding_count = 1,
        .p_bindings = @ptrCast(&binding),
    }, null);
    errdefer device.destroyDescriptorSetLayout(layout, null);

    const pool_size: vk.DescriptorPoolSize = .{
        .type = .combined_image_sampler,
        .descriptor_count = texture_count,
    };
    const pool = try device.createDescriptorPool(&.{
        .max_sets = 1,
        .pool_size_count = 1,
        .p_pool_sizes = @ptrCast(&pool_size),
    }, null);
    errdefer device.destroyDescriptorPool(pool, null);

    const count_info: vk.DescriptorSetVariableDescriptorCountAllocateInfo = .{
        .descriptor_set_count = 1,
        .p_descriptor_counts = @ptrCast(&texture_count),
    };
    var set: vk.DescriptorSet = undefined;
    try device.allocateDescriptorSets(&.{
        .p_next = &count_info,
        .descriptor_pool = pool,
        .descriptor_set_count = 1,
        .p_set_layouts = @ptrCast(&layout),
    }, @ptrCast(&set));

    var image_infos: [textures_max]vk.DescriptorImageInfo = undefined;
    for (textures, image_infos[0..textures.len]) |*texture, *info| {
        info.* = .{
            .sampler = texture.sampler,
            .image_view = texture.image.view,
            .image_layout = .read_only_optimal,
        };
    }
    device.updateDescriptorSets(&.{.{
        .dst_set = set,
        .dst_binding = 0,
        .dst_array_element = 0,
        .descriptor_count = texture_count,
        .descriptor_type = .combined_image_sampler,
        .p_image_info = &image_infos,
    }}, null);

    return .{
        .layout = layout,
        .pool = pool,
        .set = set,
        .device = device,
    };
}

pub fn destroy(self: *const Self) void {
    assert(self.pool != .null);
    assert(self.layout != .null);

    // Destroying the pool frees the set.
    self.device.destroyDescriptorPool(self.pool, null);
    self.device.destroyDescriptorSetLayout(self.layout, null);
}
