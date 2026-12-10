const std = @import("std");
const assert = std.debug.assert;

pub const ShaderData = extern struct {
    projection: [16]f32,
    view: [16]f32,
    model: [3][16]f32,
    light_position: [4]f32 = .{ 0.0, -10.0, 10.0, 0.0 },
    selected: u32 = 1,
};

comptime {
    assert(@offsetOf(ShaderData, "light_position") == 320);
    assert(@offsetOf(ShaderData, "selected") == 336);
}
