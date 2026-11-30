const common = @import("common");
const c = common.sdl.c;

handle: *c.SDL_Window,

const Self = @This();

pub fn create() !Self {
    const handle = c.SDL_CreateWindow(
        "How to Vulkan",
        1280,
        720,
        c.SDL_WINDOW_VULKAN | c.SDL_WINDOW_RESIZABLE,
    ) orelse return error.CreateWindowFailed;

    return .{ .handle = handle };
}

pub fn destroy(self: Self) void {
    c.SDL_DestroyWindow(self.handle);
}
