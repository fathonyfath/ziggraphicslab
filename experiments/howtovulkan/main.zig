const std = @import("std");
const common = @import("common");
const c = common.sdl.c;
const Context = @import("Context.zig");
const Frame = @import("Frame.zig");
const Swapchain = @import("Swapchain.zig");
const Window = @import("Window.zig");
const sdl_vulkan = @import("sdl_vulkan.zig");

// Events past this stay queued for the next frame.
const events_per_frame_max = 1024;
const frames_in_flight = 2;

pub fn main(init: std.process.Init) !void {
    try sdl_vulkan.init();
    defer sdl_vulkan.deinit();

    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const device_index = if (args.len > 1)
        try std.fmt.parseInt(usize, args[1], 10)
    else
        0;

    var context: Context = undefined;
    try context.init(
        init.gpa,
        device_index,
        try sdl_vulkan.instanceExtensions(),
        try sdl_vulkan.getInstanceProcAddr(),
    );
    defer context.deinit();

    const device_properties = context.getPhysicalDeviceProperties2();
    const device_name = &device_properties.properties.device_name;
    std.debug.print("Selected device: {s}\n", .{
        std.mem.sliceTo(device_name, 0),
    });

    if (!sdl_vulkan.presentationSupport(
        context.instance.handle,
        context.physical_device,
        context.queue_family,
    )) {
        return error.PresentationNotSupported;
    }

    const window = try Window.create(context.instance);
    defer window.destroy();

    const swapchain = try Swapchain.create(init.gpa, &context, &window);
    defer swapchain.destroy();

    var frames: [frames_in_flight]Frame = undefined;
    var frames_created: usize = 0;
    defer for (frames[0..frames_created]) |*frame| {
        frame.destroy();
    };
    for (&frames) |*frame| {
        frame.* = try Frame.create(&context);
        frames_created += 1;
    }

    // Done through https://howtovulkan.com/#command-buffers

    var event: c.SDL_Event = undefined;
    var running = true;

    // Runs until the user quits.
    while (running) {
        for (0..events_per_frame_max) |_| {
            if (!c.SDL_PollEvent(&event)) {
                break;
            }
            switch (event.type) {
                c.SDL_EVENT_QUIT => running = false,
                c.SDL_EVENT_KEY_DOWN => {
                    if (event.key.scancode == c.SDL_SCANCODE_ESCAPE) {
                        running = false;
                    }
                },
                else => {},
            }
        }

        // Nothing is presented, so nothing else paces the loop.
        c.SDL_Delay(16);
    }
}
