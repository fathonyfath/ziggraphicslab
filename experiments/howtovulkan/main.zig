const std = @import("std");
const common = @import("common");
const c = common.sdl.c;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const Frame = @import("Frame.zig");
const Swapchain = @import("Swapchain.zig");
const Window = @import("Window.zig");
const sdl_vulkan = @import("sdl_vulkan.zig");
const Mesh = @import("Mesh.zig");
const GpuMesh = @import("GpuMesh.zig");
const ShaderDataBuffer = @import("ShaderDataBuffer.zig");
const KtxTexture = @import("KtxTexture.zig");
const GpuTexture = @import("GpuTexture.zig");

// Events past this stay queued for the next frame.
const events_per_frame_max = 1024;
const frames_in_flight = 2;
const border_width = 8;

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

    var swapchain = try Swapchain.create(init.gpa, &context, &window, .null);
    defer swapchain.destroy();

    // The CPU copy is only needed until the upload is done.
    const gpu_mesh = blk: {
        var mesh_arena: std.heap.ArenaAllocator = .init(init.gpa);
        defer mesh_arena.deinit();
        const mesh = try Mesh.loadLeaky(
            mesh_arena.allocator(),
            "common/assets/suzanne/suzanne.obj",
        );
        break :blk try GpuMesh.create(&context, &mesh);
    };
    defer gpu_mesh.destroy();

    const device = context.device;

    var frames: [frames_in_flight]Frame = undefined;
    var frames_created: usize = 0;
    defer for (frames[0..frames_created]) |*frame| {
        frame.destroy();
    };
    for (&frames) |*frame| {
        frame.* = try Frame.create(&context);
        frames_created += 1;
    }

    var shader_data_buffers: [frames_in_flight]ShaderDataBuffer = undefined;
    var shader_data_buffers_created: usize = 0;
    defer for (shader_data_buffers[0..shader_data_buffers_created]) |*buffer| {
        buffer.destroy();
    };
    for (&shader_data_buffers) |*buffer| {
        buffer.* = try ShaderDataBuffer.create(&context);
        shader_data_buffers_created += 1;
    }

    const texture_paths = [_][:0]const u8{
        "common/assets/suzanne/suzanne0.ktx",
        "common/assets/suzanne/suzanne1.ktx",
        "common/assets/suzanne/suzanne2.ktx",
    };
    var textures: [texture_paths.len]GpuTexture = undefined;
    var textures_created: usize = 0;
    defer for (textures[0..textures_created]) |*texture| {
        texture.destroy();
    };
    for (&textures, texture_paths) |*texture, path| {
        // The CPU copy is only needed until the upload is done.
        const ktx_texture = try KtxTexture.load(path);
        defer ktx_texture.deinit();
        texture.* = try GpuTexture.create(&context, &ktx_texture);
        textures_created += 1;
    }

    defer device.deviceWaitIdle() catch {};

    // Done through https://howtovulkan.com/#present-image, clearing only.

    var event: c.SDL_Event = undefined;
    var running = true;
    var frame_index: usize = 0;
    var update_swapchain = false;

    // Runs until the user quits.
    while (running) {
        for (0..events_per_frame_max) |_| {
            if (!c.SDL_PollEvent(&event)) {
                break;
            }
            switch (event.type) {
                c.SDL_EVENT_QUIT => running = false,
                c.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED => {
                    update_swapchain = true;
                },
                c.SDL_EVENT_KEY_DOWN => {
                    if (event.key.scancode == c.SDL_SCANCODE_ESCAPE) {
                        running = false;
                    }
                },
                else => {},
            }
        }

        if (update_swapchain) {
            try device.deviceWaitIdle();
            swapchain.recreate(&context, &window) catch |err| switch (err) {
                error.WindowMinimized => {
                    // Nothing to draw into. Sleep until the next event.
                    _ = c.SDL_WaitEvent(null);
                    continue;
                },
                else => |e| return e,
            };
            update_swapchain = false;
        }

        const frame = &frames[frame_index];
        frame_index = (frame_index + 1) % frames_in_flight;

        _ = try device.waitForFences(
            &.{frame.fence},
            .true,
            std.math.maxInt(u64),
        );
        const acquired = device.acquireNextImageKHR(
            swapchain.handle,
            std.math.maxInt(u64),
            frame.image_acquired,
            .null,
        ) catch |err| switch (err) {
            error.OutOfDateKHR => {
                update_swapchain = true;
                continue;
            },
            else => |e| return e,
        };
        if (acquired.result == .suboptimal_khr) {
            update_swapchain = true;
        }
        const image_index = acquired.image_index;

        try device.resetFences(&.{frame.fence});

        try recordFrame(device, frame.command_buffer, &swapchain, image_index);

        const wait_info: vk.SemaphoreSubmitInfo = .{
            .semaphore = frame.image_acquired,
            .value = 0,
            .stage_mask = .{ .color_attachment_output = true },
            .device_index = 0,
        };
        const render_complete = &swapchain.render_complete[image_index];
        const signal_info: vk.SemaphoreSubmitInfo = .{
            .semaphore = render_complete.*,
            .value = 0,
            .stage_mask = .{ .color_attachment_output = true },
            .device_index = 0,
        };
        const command_buffer_info: vk.CommandBufferSubmitInfo = .{
            .command_buffer = frame.command_buffer,
            .device_mask = 0,
        };
        try device.queueSubmit2(context.queue, &.{.{
            .wait_semaphore_info_count = 1,
            .p_wait_semaphore_infos = @ptrCast(&wait_info),
            .command_buffer_info_count = 1,
            .p_command_buffer_infos = @ptrCast(&command_buffer_info),
            .signal_semaphore_info_count = 1,
            .p_signal_semaphore_infos = @ptrCast(&signal_info),
        }}, frame.fence);

        const present_info: vk.PresentInfoKHR = .{
            .wait_semaphore_count = 1,
            .p_wait_semaphores = @ptrCast(render_complete),
            .swapchain_count = 1,
            .p_swapchains = @ptrCast(&swapchain.handle),
            .p_image_indices = @ptrCast(&image_index),
        };
        if (device.queuePresentKHR(context.queue, &present_info)) |result| {
            if (result == .suboptimal_khr) {
                update_swapchain = true;
            }
        } else |err| switch (err) {
            error.OutOfDateKHR => update_swapchain = true,
            else => return err,
        }
    }
}

/// Clears the acquired swapchain image and the depth image, and leaves the
/// swapchain image ready to present.
fn recordFrame(
    device: vk.DeviceProxy,
    cb: vk.CommandBuffer,
    swapchain: *const Swapchain,
    image_index: u32,
) !void {
    const image = swapchain.images[image_index];
    const view = swapchain.image_views[image_index];

    try device.resetCommandBuffer(cb, .{});
    try device.beginCommandBuffer(cb, &.{
        .flags = .{ .one_time_submit = true },
    });

    const to_attachment = [_]vk.ImageMemoryBarrier2{
        .{
            .src_stage_mask = .{ .color_attachment_output = true },
            .src_access_mask = .{},
            .dst_stage_mask = .{ .color_attachment_output = true },
            .dst_access_mask = .{
                .color_attachment_read = true,
                .color_attachment_write = true,
            },
            .old_layout = .undefined,
            .new_layout = .attachment_optimal,
            .src_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
            .dst_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
            .image = image,
            .subresource_range = .{
                .aspect_mask = .{ .color = true },
                .base_mip_level = 0,
                .level_count = 1,
                .base_array_layer = 0,
                .layer_count = 1,
            },
        },
        .{
            .src_stage_mask = .{ .late_fragment_tests = true },
            .src_access_mask = .{ .depth_stencil_attachment_write = true },
            .dst_stage_mask = .{ .early_fragment_tests = true },
            .dst_access_mask = .{ .depth_stencil_attachment_write = true },
            .old_layout = .undefined,
            .new_layout = .attachment_optimal,
            .src_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
            .dst_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
            .image = swapchain.depth.image,
            .subresource_range = .{
                .aspect_mask = .{ .depth = true, .stencil = true },
                .base_mip_level = 0,
                .level_count = 1,
                .base_array_layer = 0,
                .layer_count = 1,
            },
        },
    };
    device.cmdPipelineBarrier2(cb, &.{
        .image_memory_barrier_count = to_attachment.len,
        .p_image_memory_barriers = &to_attachment,
    });

    const color_attachment: vk.RenderingAttachmentInfo = .{
        .image_view = view,
        .image_layout = .attachment_optimal,
        .resolve_mode = .{},
        .resolve_image_layout = .undefined,
        .load_op = .clear,
        .store_op = .store,
        .clear_value = .{ .color = .{ .float_32 = .{ 0.1, 0.2, 0.3, 1.0 } } },
    };
    const depth_attachment: vk.RenderingAttachmentInfo = .{
        .image_view = swapchain.depth.view,
        .image_layout = .attachment_optimal,
        .resolve_mode = .{},
        .resolve_image_layout = .undefined,
        .load_op = .clear,
        .store_op = .dont_care,
        .clear_value = .{ .depth_stencil = .{ .depth = 1.0, .stencil = 0 } },
    };
    device.cmdBeginRendering(cb, &.{
        .render_area = .{
            .offset = .{ .x = 0, .y = 0 },
            .extent = swapchain.extent,
        },
        .layer_count = 1,
        .view_mask = 0,
        .color_attachment_count = 1,
        .p_color_attachments = @ptrCast(&color_attachment),
        .p_depth_attachment = &depth_attachment,
    });
    drawBorder(device, cb, swapchain.extent);
    // Draw calls go here.
    device.cmdEndRendering(cb);

    const to_present = [_]vk.ImageMemoryBarrier2{.{
        .src_stage_mask = .{ .color_attachment_output = true },
        .src_access_mask = .{ .color_attachment_write = true },
        .dst_stage_mask = .{ .color_attachment_output = true },
        .dst_access_mask = .{},
        .old_layout = .attachment_optimal,
        .new_layout = .present_src_khr,
        .src_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
        .dst_queue_family_index = vk.QUEUE_FAMILY_IGNORED,
        .image = image,
        .subresource_range = .{
            .aspect_mask = .{ .color = true },
            .base_mip_level = 0,
            .level_count = 1,
            .base_array_layer = 0,
            .layer_count = 1,
        },
    }};
    device.cmdPipelineBarrier2(cb, &.{
        .image_memory_barrier_count = to_present.len,
        .p_image_memory_barriers = &to_present,
    });

    try device.endCommandBuffer(cb);
}

/// Clears four strips along the edges of the color attachment. Must be
/// called inside rendering. Skips windows too small to hold the border.
fn drawBorder(
    device: vk.DeviceProxy,
    cb: vk.CommandBuffer,
    extent: vk.Extent2D,
) void {
    const w = extent.width;
    const h = extent.height;
    const t: u32 = border_width;
    if (w <= 2 * t) {
        return;
    }
    if (h <= 2 * t) {
        return;
    }

    const right: i32 = @intCast(w - t);
    const bottom: i32 = @intCast(h - t);
    const side = h - 2 * t;
    const strips = [_]vk.Rect2D{
        rect(0, 0, w, t),
        rect(0, bottom, w, t),
        rect(0, border_width, t, side),
        rect(right, border_width, t, side),
    };

    var clear_rects: [strips.len]vk.ClearRect = undefined;
    for (strips, &clear_rects) |strip, *clear_rect| {
        clear_rect.* = .{
            .rect = strip,
            .base_array_layer = 0,
            .layer_count = 1,
        };
    }

    const orange = [4]f32{ 1.0, 0.55, 0.1, 1.0 };
    device.cmdClearAttachments(cb, &.{.{
        .aspect_mask = .{ .color = true },
        .color_attachment = 0,
        .clear_value = .{ .color = .{ .float_32 = orange } },
    }}, &clear_rects);
}

fn rect(x: i32, y: i32, width: u32, height: u32) vk.Rect2D {
    return .{
        .offset = .{ .x = x, .y = y },
        .extent = .{ .width = width, .height = height },
    };
}
