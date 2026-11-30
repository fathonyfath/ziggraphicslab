const std = @import("std");
const vk = @import("vulkan");

vki: vk.InstanceWrapper,
instance: vk.InstanceProxy,

const Self = @This();

pub fn init(
    self: *Self,
    instance_extensions: []const [*:0]const u8,
    get_instance_proc_addr: vk.PfnGetInstanceProcAddr,
) !void {
    const app_info: vk.ApplicationInfo = .{
        .p_application_name = "How to Vulkan",
        .application_version = 0,
        .engine_version = 0,
        .api_version = vk.API_VERSION_1_3.toU32(),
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
}

pub fn deinit(self: *Self) void {
    self.instance.destroyInstance(null);
}

pub fn enumeratePhysicalDevicesAlloc(self: *const Self, gpa: std.mem.Allocator) ![]vk.PhysicalDevice {
    return self.instance.enumeratePhysicalDevicesAlloc(gpa);
}

pub fn getPhysicalDeviceProperties2(self: *const Self, device: vk.PhysicalDevice) vk.PhysicalDeviceProperties2 {
    var properties: vk.PhysicalDeviceProperties2 = .{ .properties = undefined };
    self.instance.getPhysicalDeviceProperties2(device, &properties);
    return properties;
}
