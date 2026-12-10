//! Builds libktx from KTX-Software as a static library, read-only: KTX1 and
//! KTX2 loading, Basis and zstd decoding, and the Vulkan helpers. No writing,
//! no OpenGL upload, no ASTC decoding.
//!
//! Exposes the module "ktx": a translation of ktx.h and ktxvulkan.h, linked
//! against the library.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const upstream = b.dependency("ktx_software", .{});

    const lib = b.addLibrary(.{
        .name = "ktx",
        .linkage = .static,
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .link_libcpp = true,
        }),
    });
    const module = lib.root_module;

    for (include_paths) |path| {
        module.addIncludePath(upstream.path(path));
    }
    for (macros) |macro| {
        module.addCMacro(macro[0], macro[1]);
    }
    module.addCSourceFiles(.{
        .root = upstream.path(""),
        .files = sources,
        .flags = flags,
    });
    lib.installHeader(upstream.path("include/ktx.h"), "ktx.h");
    lib.installHeader(upstream.path("include/ktxvulkan.h"), "ktxvulkan.h");
    lib.installHeader(
        upstream.path("include/KHR/khr_df.h"),
        "KHR/khr_df.h",
    );
    b.installArtifact(lib);

    const translate = b.addTranslateC(.{
        .root_source_file = b.path("ktx_entry.h"),
        .target = target,
        .optimize = optimize,
    });
    translate.addIncludePath(upstream.path("include"));
    // KTX-Software's own copy of vulkan_core.h, which ktxvulkan.h needs.
    translate.addIncludePath(upstream.path("external/dfdutils"));
    translate.defineCMacro("KHRONOS_STATIC", null);
    translate.defineCMacro("KTX_FEATURE_KTX1", null);
    translate.defineCMacro("KTX_FEATURE_KTX2", null);

    const ktx_module = translate.addModule("ktx");
    ktx_module.linkLibrary(lib);
}

const include_paths: []const []const u8 = &.{
    "include",
    "lib",
    "utils",
    "other_include",
    "external",
    "external/basisu/transcoder",
    "external/basisu/zstd",
    "external/dfdutils",
};

const macros: []const [2][]const u8 = &.{
    .{ "LIBKTX", "1" },
    .{ "KHRONOS_STATIC", "1" },
    .{ "KTX_FEATURE_KTX1", "1" },
    .{ "KTX_FEATURE_KTX2", "1" },
    .{ "SUPPORT_SOFTWARE_ETC_UNPACK", "0" },
    .{ "BASISD_SUPPORT_FXT1", "0" },
};

const flags: []const []const u8 = &.{
    // Zig enables UBSan for C in Debug. The upstream code isn't built or
    // tested with it, and basisu and zstd trip it on intended shifts.
    "-fno-sanitize=undefined",
};

// The read-only subset of KTX_MAIN_SRC in upstream CMakeLists.txt, plus
// texture1.c for KTX1 and the Vulkan helpers. Left out: astc_codec.cpp (needs
// astc-encoder) and etcunpack.cxx (OpenGL upload only).
const sources: []const []const u8 = &.{
    "lib/basis_transcode.cpp",
    "lib/miniz_wrapper.cpp",
    "lib/checkheader.c",
    "lib/filestream.c",
    "lib/glformat_str.c",
    "lib/hashlist.c",
    "lib/info.c",
    "lib/memstream.c",
    "lib/strings.c",
    "lib/swap.c",
    "lib/texture.c",
    "lib/texture1.c",
    "lib/texture2.c",
    "lib/vkformat_check.c",
    "lib/vkformat_check_variant.c",
    "lib/vkformat_str.c",
    "lib/vkformat_typesize.c",
    "lib/vk_funcs.c",
    "lib/vkloader.c",
    "external/basisu/transcoder/basisu_transcoder.cpp",
    "external/basisu/zstd/zstd.c",
    "external/dfdutils/createdfd.c",
    "external/dfdutils/colourspaces.c",
    "external/dfdutils/interpretdfd.c",
    "external/dfdutils/printdfd.c",
    "external/dfdutils/queries.c",
    "external/dfdutils/vk2dfd.c",
};
