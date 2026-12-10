const std = @import("std");
const assert = std.debug.assert;
const ktx = @import("ktx");

/// Owned by libktx, which allocates it with malloc. Freed with `deinit`.
texture: *ktx.ktxTexture,

const Self = @This();

/// Loads the whole file, all mip levels, into memory.
pub fn load(path: [:0]const u8) !Self {
    var texture: ?*ktx.ktxTexture = null;
    const result = ktx.ktxTexture_CreateFromNamedFile(
        path.ptr,
        ktx.KTX_TEXTURE_CREATE_LOAD_IMAGE_DATA_BIT,
        &texture,
    );
    if (result != ktx.KTX_SUCCESS) {
        std.log.err("ktx: {s}: {s}", .{ path, ktx.ktxErrorString(result) });
        return error.KtxLoadFailed;
    }
    return .{ .texture = texture.? };
}

pub fn deinit(self: *const Self) void {
    // ktxTexture_Destroy is a macro that doesn't translate.
    self.texture.vtbl.*.Destroy.?(self.texture);
}

/// All mip levels, back to back. Copy this into the staging buffer.
pub fn data(self: *const Self) []const u8 {
    assert(self.texture.pData != null);

    return self.texture.pData[0..self.texture.dataSize];
}

/// Byte offset of a mip level in `data`.
pub fn levelOffset(self: *const Self, level: u32) !u64 {
    assert(level < self.texture.numLevels);

    var offset: ktx.ktx_size_t = 0;
    // ktxTexture_GetImageOffset is a macro that doesn't translate.
    const result = self.texture.vtbl.*.GetImageOffset.?(
        self.texture,
        level,
        0,
        0,
        &offset,
    );
    if (result != ktx.KTX_SUCCESS) {
        return error.KtxBadLevel;
    }
    assert(offset < self.texture.dataSize);
    return offset;
}

/// The VkFormat value. Convert it with @enumFromInt on the Vulkan side.
pub fn vkFormat(self: *const Self) u32 {
    return @intCast(ktx.ktxTexture_GetVkFormat(self.texture));
}
