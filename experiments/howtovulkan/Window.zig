const std = @import("std");
const assert = std.debug.assert;
const common = @import("common");
const c = common.sdl.c;
const vk = @import("vulkan");
const sdl_vulkan = @import("sdl_vulkan.zig");

handle: *c.SDL_Window,
instance: vk.InstanceProxy,
surface: vk.SurfaceKHR,

const Self = @This();

pub fn create(instance: vk.InstanceProxy) !Self {
    const handle = c.SDL_CreateWindow(
        "How to Vulkan",
        1280,
        720,
        c.SDL_WINDOW_VULKAN | c.SDL_WINDOW_RESIZABLE,
    ) orelse return error.CreateWindowFailed;
    errdefer c.SDL_DestroyWindow(handle);

    const surface = try sdl_vulkan.createSurface(handle, instance.handle);
    assert(surface != .null);

    return .{ .handle = handle, .instance = instance, .surface = surface };
}

pub fn destroy(self: *const Self) void {
    assert(self.surface != .null);

    self.instance.destroySurfaceKHR(self.surface, null);
    c.SDL_DestroyWindow(self.handle);
}

pub fn extent(self: *const Self) vk.Extent2D {
    var width: c_int = 0;
    var height: c_int = 0;
    const ok = c.SDL_GetWindowSizeInPixels(self.handle, &width, &height);
    assert(ok);
    assert(width >= 0);
    assert(height >= 0);
    return .{ .width = @intCast(width), .height = @intCast(height) };
}
