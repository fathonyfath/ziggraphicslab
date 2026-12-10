//! glslang's command-line compiler, built from source. It compiles GLSL to
//! SPIR-V while building, so build it for the host. No HLSL input and no
//! SPIRV-Tools optimizer.

const std = @import("std");

const version = .{ 16, 6, 0 };

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const upstream = b.dependency("glslang", .{});

    const exe = b.addExecutable(.{
        .name = "glslang",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libcpp = true,
        }),
    });
    const module = exe.root_module;

    // Headers that glslang's CMake build generates.
    const generated = b.addWriteFiles();
    _ = generated.add("glslang/build_info.h", b.fmt(
        \\#define GLSLANG_VERSION_MAJOR {d}
        \\#define GLSLANG_VERSION_MINOR {d}
        \\#define GLSLANG_VERSION_PATCH {d}
        \\#define GLSLANG_VERSION_FLAVOR ""
        \\
    , version));
    _ = generated.add(
        "glslang/glsl_intrinsic_header.h",
        intrinsicHeader(b, upstream),
    );
    module.addIncludePath(generated.getDirectory());
    module.addIncludePath(upstream.path(""));

    module.addCMacro("ENABLE_SPIRV", "1");
    module.addCMacro("ENABLE_OPT", "0");
    const windows = target.result.os.tag == .windows;
    if (windows) {
        module.addCMacro("GLSLANG_OSINCLUDE_WIN32", "1");
    } else {
        module.addCMacro("GLSLANG_OSINCLUDE_UNIX", "1");
    }

    const os_source = if (windows)
        "glslang/OSDependent/Windows/ossource.cpp"
    else
        "glslang/OSDependent/Unix/ossource.cpp";
    module.addCSourceFiles(.{
        .root = upstream.path(""),
        .files = sources,
        .flags = flags,
    });
    module.addCSourceFile(.{
        .file = upstream.path(os_source),
        .flags = flags,
    });

    b.installArtifact(exe);
}

// gen_extension_headers.py's output: each GLSL file in ExtensionHeaders as
// a string, and getIntrinsic, which picks the ones a shader names.
fn intrinsicHeader(b: *std.Build, upstream: *std.Build.Dependency) []const u8 {
    var header: std.ArrayList(u8) = .empty;
    const writer = &header;
    writer.appendSlice(b.allocator,
        \\#pragma once
        \\#include <cstring>
        \\#include <string>
        \\
        \\
    ) catch @panic("OOM");
    for (extension_headers) |name| {
        const glsl = readUpstream(b, upstream, b.fmt(
            "glslang/ExtensionHeaders/{s}.glsl",
            .{name},
        ));
        writer.appendSlice(b.allocator, b.fmt(
            "std::string {s}_GLSL = R\"(\n{s}\n)\";\n\n",
            .{ name, glsl },
        )) catch @panic("OOM");
    }
    writer.appendSlice(b.allocator,
        \\std::string getIntrinsic(const char* const* shaders, int n) {
        \\    std::string shaderString = "";
        \\    for (int i = 0; i < n; i++) {
        \\
    ) catch @panic("OOM");
    for (extension_headers) |name| {
        writer.appendSlice(b.allocator, b.fmt(
            \\        if (strstr(shaders[i], "{s}") != nullptr) {{
            \\            shaderString.append({s}_GLSL);
            \\        }}
            \\
        , .{ name, name })) catch @panic("OOM");
    }
    writer.appendSlice(b.allocator,
        \\    }
        \\    return shaderString;
        \\}
        \\
    ) catch @panic("OOM");
    return header.items;
}

fn readUpstream(
    b: *std.Build,
    upstream: *std.Build.Dependency,
    sub_path: []const u8,
) []const u8 {
    const root = upstream.builder.root;
    const path = b.pathJoin(&.{ root.sub_path, sub_path });
    return root.root_dir.handle.readFileAlloc(
        b.graph.io,
        path,
        b.allocator,
        .limited(1 << 20),
    ) catch |err| std.debug.panic("reading {s}: {t}", .{ path, err });
}

// The files in glslang/ExtensionHeaders, without the .glsl extension.
const extension_headers: []const []const u8 = &.{
    "GL_EXT_shader_realtime_clock",
};

const flags: []const []const u8 = &.{
    "-std=c++17",
    // Zig enables UBSan for C++ in Debug. glslang isn't built or tested with
    // it.
    "-fno-sanitize=undefined",
};

// The glslang and SPIRV libraries without the C interface and the HLSL
// front end, plus the command-line program.
const sources: []const []const u8 = &.{
    "glslang/GenericCodeGen/CodeGen.cpp",
    "glslang/GenericCodeGen/Link.cpp",
    "glslang/MachineIndependent/attribute.cpp",
    "glslang/MachineIndependent/Constant.cpp",
    "glslang/MachineIndependent/glslang_tab.cpp",
    "glslang/MachineIndependent/InfoSink.cpp",
    "glslang/MachineIndependent/Initialize.cpp",
    "glslang/MachineIndependent/Intermediate.cpp",
    "glslang/MachineIndependent/intermOut.cpp",
    "glslang/MachineIndependent/IntermTraverse.cpp",
    "glslang/MachineIndependent/iomapper.cpp",
    "glslang/MachineIndependent/limits.cpp",
    "glslang/MachineIndependent/linkValidate.cpp",
    "glslang/MachineIndependent/parseConst.cpp",
    "glslang/MachineIndependent/ParseContextBase.cpp",
    "glslang/MachineIndependent/ParseHelper.cpp",
    "glslang/MachineIndependent/PoolAlloc.cpp",
    "glslang/MachineIndependent/propagateNoContraction.cpp",
    "glslang/MachineIndependent/reflection.cpp",
    "glslang/MachineIndependent/RemoveTree.cpp",
    "glslang/MachineIndependent/Scan.cpp",
    "glslang/MachineIndependent/ShaderLang.cpp",
    "glslang/MachineIndependent/SpirvIntrinsics.cpp",
    "glslang/MachineIndependent/SymbolTable.cpp",
    "glslang/MachineIndependent/Versions.cpp",
    "glslang/MachineIndependent/preprocessor/Pp.cpp",
    "glslang/MachineIndependent/preprocessor/PpAtom.cpp",
    "glslang/MachineIndependent/preprocessor/PpContext.cpp",
    "glslang/MachineIndependent/preprocessor/PpScanner.cpp",
    "glslang/MachineIndependent/preprocessor/PpTokens.cpp",
    "glslang/ResourceLimits/ResourceLimits.cpp",
    "SPIRV/disassemble.cpp",
    "SPIRV/doc.cpp",
    "SPIRV/GlslangToSpv.cpp",
    "SPIRV/InReadableOrder.cpp",
    "SPIRV/Logger.cpp",
    "SPIRV/SpvBuilder.cpp",
    "SPIRV/SpvPostProcess.cpp",
    "SPIRV/SpvTools.cpp",
    "StandAlone/StandAlone.cpp",
};
