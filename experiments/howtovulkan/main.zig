const std = @import("std");
const common = @import("common");
const c = common.sdl.c;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const Window = @import("Window.zig");
const sdl_vulkan = @import("sdl_vulkan.zig");

pub fn main(init: std.process.Init) !void {
    try sdl_vulkan.init();
    defer sdl_vulkan.deinit();

    var context: Context = undefined;
    try context.init(
        try sdl_vulkan.instanceExtensions(),
        try sdl_vulkan.getInstanceProcAddr(),
    );
    defer context.deinit();

    const devices = try context.enumeratePhysicalDevicesAlloc(init.gpa);
    defer init.gpa.free(devices);

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const device_index = if (args.len > 1) try std.fmt.parseInt(usize, args[1], 10) else 0;
    if (device_index >= devices.len) return error.InvalidDeviceIndex;
    const device = devices[device_index];

    const device_properties = context.getPhysicalDeviceProperties2(device);
    std.debug.print("Selected device: {s}\n", .{std.mem.sliceTo(&device_properties.properties.device_name, 0)});

    // TODO: Continue from https://howtovulkan.com/#queues

    const window = try Window.create();
    defer window.destroy();

    var event: c.SDL_Event = undefined;
    var running = true;

    while (running) {
        while (c.SDL_PollEvent(&event)) {
            switch (event.type) {
                c.SDL_EVENT_QUIT => running = false,
                c.SDL_EVENT_KEY_DOWN => {
                    if (event.key.scancode == c.SDL_SCANCODE_ESCAPE) running = false;
                },
                else => {},
            }
        }

        // Nothing is presented, so nothing else paces the loop.
        c.SDL_Delay(16);
    }
}
