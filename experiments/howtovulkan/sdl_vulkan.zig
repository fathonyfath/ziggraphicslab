const common = @import("common");
const c = common.sdl.c;
const vk = @import("vulkan");

pub fn init() !void {
    if (!c.SDL_Init(c.SDL_INIT_VIDEO)) return error.SDLInitFailed;
    errdefer c.SDL_Quit();

    if (!c.SDL_Vulkan_LoadLibrary(null)) return error.VulkanLoadFailed;
}

pub fn deinit() void {
    c.SDL_Vulkan_UnloadLibrary();
    c.SDL_Quit();
}

/// SDL owns the returned names.
pub fn instanceExtensions() ![]const [*:0]const u8 {
    var count: u32 = 0;
    const extensions = c.SDL_Vulkan_GetInstanceExtensions(&count);
    if (extensions == null) return error.GetInstanceExtensionsFailed;

    const names: [*]const [*:0]const u8 = @ptrCast(extensions);
    return names[0..count];
}

pub fn getInstanceProcAddr() !vk.PfnGetInstanceProcAddr {
    return @ptrCast(c.SDL_Vulkan_GetVkGetInstanceProcAddr() orelse return error.GetProcAddrFailed);
}
