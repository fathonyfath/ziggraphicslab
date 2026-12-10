const std = @import("std");
const assert = std.debug.assert;
const vk = @import("vulkan");
const Context = @import("Context.zig");
const GpuImage = @import("GpuImage.zig");
const image_view = @import("image_view.zig");
const Window = @import("Window.zig");

gpa: std.mem.Allocator,
handle: vk.SwapchainKHR,
device: vk.DeviceProxy,
extent: vk.Extent2D,
images: []vk.Image,
image_views: []vk.ImageView,
depth: GpuImage,
render_complete: []vk.Semaphore,

const Self = @This();

/// Pass the swapchain being replaced as `old_swapchain`, or `.null`.
pub fn create(
    gpa: std.mem.Allocator,
    context: *const Context,
    window: *const Window,
    old_swapchain: vk.SwapchainKHR,
) !Self {
    assert(window.surface != .null);

    const instance = context.instance;
    const surface_caps = try instance.getPhysicalDeviceSurfaceCapabilitiesKHR(
        context.physical_device,
        window.surface,
    );

    const extent = try chooseExtent(&surface_caps, window.extent());

    const image_format: vk.Format = .b8g8r8a8_srgb;
    const swapchain_info: vk.SwapchainCreateInfoKHR = .{
        .surface = window.surface,
        .min_image_count = surface_caps.min_image_count,
        .image_format = image_format,
        .image_color_space = .srgb_nonlinear_khr,
        .image_extent = extent,
        .image_array_layers = 1,
        .image_usage = .{ .color_attachment = true },
        .image_sharing_mode = .exclusive,
        .pre_transform = .{ .identity_khr = true },
        .composite_alpha = .{ .opaque_khr = true },
        .present_mode = .fifo_khr,
        .clipped = .false,
        .old_swapchain = old_swapchain,
    };

    const device = context.device;
    const handle = try device.createSwapchainKHR(&swapchain_info, null);
    errdefer device.destroySwapchainKHR(handle, null);

    const images = try device.getSwapchainImagesAllocKHR(handle, gpa);
    errdefer gpa.free(images);

    const image_views = try gpa.alloc(vk.ImageView, images.len);
    errdefer gpa.free(image_views);

    var views_created: usize = 0;
    errdefer for (image_views[0..views_created]) |view| {
        device.destroyImageView(view, null);
    };
    for (images, image_views) |image, *view| {
        view.* = try image_view.create(
            device,
            image,
            image_format,
            .{ .color = true },
            1,
        );
        views_created += 1;
    }

    const depth = try GpuImage.create(context, .{
        .format = context.depth_format,
        .extent = extent,
        .usage = .{ .depth_stencil_attachment = true },
        .aspect = .{ .depth = true },
    });
    errdefer depth.destroy();

    const render_complete = try gpa.alloc(vk.Semaphore, images.len);
    errdefer gpa.free(render_complete);

    var semaphores_created: usize = 0;
    errdefer for (render_complete[0..semaphores_created]) |semaphore| {
        device.destroySemaphore(semaphore, null);
    };
    for (render_complete) |*semaphore| {
        semaphore.* = try device.createSemaphore(&.{}, null);
        semaphores_created += 1;
    }

    return .{
        .gpa = gpa,
        .handle = handle,
        .device = device,
        .extent = extent,
        .images = images,
        .image_views = image_views,
        .depth = depth,
        .render_complete = render_complete,
    };
}

/// Replaces this swapchain with one at the window's current size. The GPU
/// must be idle. On error the old swapchain is kept.
pub fn recreate(
    self: *Self,
    context: *const Context,
    window: *const Window,
) !void {
    const new = try create(self.gpa, context, window, self.handle);
    self.destroy();
    self.* = new;
}

pub fn destroy(self: *const Self) void {
    assert(self.handle != .null);

    for (self.render_complete) |semaphore| {
        self.device.destroySemaphore(semaphore, null);
    }
    self.gpa.free(self.render_complete);

    self.depth.destroy();

    for (self.image_views) |view| {
        self.device.destroyImageView(view, null);
    }
    self.gpa.free(self.image_views);

    self.gpa.free(self.images);

    self.device.destroySwapchainKHR(self.handle, null);
}

fn chooseExtent(
    surface_caps: *const vk.SurfaceCapabilitiesKHR,
    window_extent: vk.Extent2D,
) !vk.Extent2D {
    const min = surface_caps.min_image_extent;
    const max = surface_caps.max_image_extent;
    const unset = std.math.maxInt(u32);

    var extent = surface_caps.current_extent;
    if (extent.width == unset) {
        extent = window_extent;
    }

    if (extent.width == 0) {
        return error.WindowMinimized;
    }
    if (extent.height == 0) {
        return error.WindowMinimized;
    }

    extent.width = std.math.clamp(extent.width, min.width, max.width);
    extent.height = std.math.clamp(extent.height, min.height, max.height);

    assert(extent.width > 0);
    assert(extent.height > 0);
    assert(extent.width >= min.width);
    assert(extent.width <= max.width);
    assert(extent.height >= min.height);
    assert(extent.height <= max.height);

    return extent;
}
