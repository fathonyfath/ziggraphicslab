const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const vma = @import("vma");

vki: vk.InstanceWrapper,
instance: vk.InstanceProxy,
physical_device: vk.PhysicalDevice,
queue_family: u32,
depth_format: vk.Format,
vkd: vk.DeviceWrapper,
device: vk.DeviceProxy,
queue: vk.Queue,
memory_allocator: vma.Allocator,
command_pool: vk.CommandPool,

const Self = @This();

const api_version = vk.API_VERSION_1_3.toU32();

pub fn init(
    self: *Self,
    gpa: std.mem.Allocator,
    device_index: usize,
    instance_extensions: []const [*:0]const u8,
    get_instance_proc_addr: vk.PfnGetInstanceProcAddr,
) !void {
    assert(instance_extensions.len > 0);

    const app_info: vk.ApplicationInfo = .{
        .p_application_name = "How to Vulkan",
        .application_version = 0,
        .engine_version = 0,
        .api_version = api_version,
    };

    const instance_info: vk.InstanceCreateInfo = .{
        .p_application_info = &app_info,
        .enabled_extension_count = @intCast(instance_extensions.len),
        .pp_enabled_extension_names = instance_extensions.ptr,
    };

    const vkb = vk.BaseWrapper.load(get_instance_proc_addr);

    const handle = try vkb.createInstance(&instance_info, null);

    self.vki = vk.InstanceWrapper.load(handle, get_instance_proc_addr);
    self.instance = vk.InstanceProxy.init(handle, &self.vki);
    errdefer self.instance.destroyInstance(null);

    self.physical_device = try self.pickPhysicalDevice(gpa, device_index);
    self.queue_family = try self.findGraphicsQueueFamily(gpa);
    self.depth_format = try self.pickDepthFormat();
    try self.createDevice();
    errdefer self.device.destroyDevice(null);

    self.memory_allocator = try vma.createAllocator(&.{
        .flags = .{ .buffer_device_address = true },
        .instance = self.instance.handle,
        .physical_device = self.physical_device,
        .device = self.device.handle,
        .vulkan_api_version = api_version,
        .p_vulkan_functions = &.{
            .vk_get_instance_proc_addr = get_instance_proc_addr,
            .vk_get_device_proc_addr = self.vki.dispatch.vkGetDeviceProcAddr,
        },
    });
    errdefer self.memory_allocator.destroyAllocator();

    self.command_pool = try self.device.createCommandPool(&.{
        .flags = .{ .reset_command_buffer = true },
        .queue_family_index = self.queue_family,
    }, null);
}

pub fn deinit(self: *Self) void {
    self.device.destroyCommandPool(self.command_pool, null);
    self.memory_allocator.destroyAllocator();
    self.device.destroyDevice(null);
    self.instance.destroyInstance(null);
    self.* = undefined;
}

pub fn getPhysicalDeviceProperties2(
    self: *const Self,
) vk.PhysicalDeviceProperties2 {
    var properties: vk.PhysicalDeviceProperties2 = .{ .properties = undefined };
    self.instance.getPhysicalDeviceProperties2(
        self.physical_device,
        &properties,
    );
    return properties;
}

fn pickPhysicalDevice(
    self: *const Self,
    gpa: std.mem.Allocator,
    device_index: usize,
) !vk.PhysicalDevice {
    const devices = try self.instance.enumeratePhysicalDevicesAlloc(gpa);
    defer gpa.free(devices);

    if (device_index >= devices.len) {
        return error.InvalidDeviceIndex;
    }
    const device = devices[device_index];

    const properties = self.instance.getPhysicalDeviceProperties(device);
    if (properties.api_version < api_version) {
        return error.UnsupportedVulkanVersion;
    }

    return device;
}

fn findGraphicsQueueFamily(self: *const Self, gpa: std.mem.Allocator) !u32 {
    const instance = self.instance;
    const families = try instance.getPhysicalDeviceQueueFamilyPropertiesAlloc(
        self.physical_device,
        gpa,
    );
    defer gpa.free(families);

    for (families, 0..) |family, i| {
        if (family.queue_flags.graphics) {
            return @intCast(i);
        }
    }
    return error.NoGraphicsQueue;
}

fn createDevice(self: *Self) !void {
    const priorities = [_]f32{1.0};
    const queue_info: vk.DeviceQueueCreateInfo = .{
        .queue_family_index = self.queue_family,
        .queue_count = 1,
        .p_queue_priorities = &priorities,
    };

    const extensions = [_][*:0]const u8{
        vk.device_extensions.khr_swapchain.name,
    };

    var vk12_features: vk.PhysicalDeviceVulkan12Features = .{
        .descriptor_indexing = .true,
        .shader_sampled_image_array_non_uniform_indexing = .true,
        .descriptor_binding_variable_descriptor_count = .true,
        .runtime_descriptor_array = .true,
        .buffer_device_address = .true,
    };
    const vk13_features: vk.PhysicalDeviceVulkan13Features = .{
        .p_next = &vk12_features,
        .synchronization_2 = .true,
        .dynamic_rendering = .true,
    };
    const vk10_features: vk.PhysicalDeviceFeatures = .{
        .sampler_anisotropy = .true,
    };

    const device_info: vk.DeviceCreateInfo = .{
        .p_next = &vk13_features,
        .queue_create_info_count = 1,
        .p_queue_create_infos = &.{queue_info},
        .enabled_extension_count = extensions.len,
        .pp_enabled_extension_names = &extensions,
        .p_enabled_features = &vk10_features,
    };

    const handle = try self.instance.createDevice(
        self.physical_device,
        &device_info,
        null,
    );
    self.vkd = vk.DeviceWrapper.load(
        handle,
        self.vki.dispatch.vkGetDeviceProcAddr.?,
    );
    self.device = vk.DeviceProxy.init(handle, &self.vkd);
    self.queue = self.device.getDeviceQueue(self.queue_family, 0);
}

fn pickDepthFormat(self: *const Self) !vk.Format {
    const candidates = [_]vk.Format{ .d32_sfloat_s8_uint, .d24_unorm_s8_uint };
    for (candidates) |format| {
        var properties: vk.FormatProperties2 = .{ .format_properties = .{} };
        self.instance.getPhysicalDeviceFormatProperties2(
            self.physical_device,
            format,
            &properties,
        );
        const features = properties.format_properties.optimal_tiling_features;
        if (features.depth_stencil_attachment) {
            return format;
        }
    }
    return error.NoDepthFormat;
}
