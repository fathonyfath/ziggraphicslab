const common = @import("common");
const c = common.sdl.c;
const vk = @import("vulkan");

pub fn init() !void {
    if (!c.SDL_Init(c.SDL_INIT_VIDEO)) {
        return error.SDLInitFailed;
    }
    errdefer c.SDL_Quit();

    if (!c.SDL_Vulkan_LoadLibrary(null)) {
        return error.VulkanLoadFailed;
    }
}

pub fn deinit() void {
    c.SDL_Vulkan_UnloadLibrary();
    c.SDL_Quit();
}

/// SDL owns the returned names.
pub fn instanceExtensions() ![]const [*:0]const u8 {
    var count: u32 = 0;
    const extensions = c.SDL_Vulkan_GetInstanceExtensions(&count);
    if (extensions == null) {
        return error.GetInstanceExtensionsFailed;
    }

    const names: [*]const [*:0]const u8 = @ptrCast(extensions);
    return names[0..count];
}

pub fn getInstanceProcAddr() !vk.PfnGetInstanceProcAddr {
    const get_proc = c.SDL_Vulkan_GetVkGetInstanceProcAddr() orelse
        return error.GetProcAddrFailed;
    return @ptrCast(get_proc);
}

pub fn presentationSupport(
    instance: vk.Instance,
    device: vk.PhysicalDevice,
    queue_family: u32,
) bool {
    return c.SDL_Vulkan_GetPresentationSupport(
        @ptrCast(instance),
        @ptrCast(device),
        queue_family,
    );
}

pub fn createSurface(
    window: *c.SDL_Window,
    instance: vk.Instance,
) !vk.SurfaceKHR {
    var surface: vk.SurfaceKHR = .null;
    if (!c.SDL_Vulkan_CreateSurface(
        window,
        @ptrCast(instance),
        null,
        @ptrCast(&surface),
    )) {
        return error.CreateSurfaceFailed;
    }
    return surface;
}
