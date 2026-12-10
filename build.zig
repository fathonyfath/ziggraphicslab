const std = @import("std");
const builtin = @import("builtin");

comptime {
    const required_zig = "0.17.0";
    const current_zig = builtin.zig_version;
    const min_zig = std.SemanticVersion.parse(required_zig) catch unreachable;
    if (current_zig.order(min_zig) == .lt) {
        @compileError(std.fmt.comptimePrint("Compiling this project requires Zig {} or higher.", .{min_zig}));
    }
}

const Api = enum { opengl, vulkan };

const Module = struct {
    name: []const u8,
    main_file: []const u8,
    /// Extra external dependencies beyond common (e.g. "zstbi").
    dependencies: ?[]const []const u8 = null,
    /// Graphics API. Selects the API-specific modules the experiment can import.
    api: Api = .opengl,
    /// GLSL files, relative to experiments/, compiled to SPIR-V. Each is
    /// imported under its file name: `@embedFile("shader.vert")` gives the
    /// SPIR-V.
    shaders: []const []const u8 = &.{},
};

const experiments = [_]Module{
    .{
        .name = "hello_window",
        .main_file = "learnopengl/001_hello_window/main.zig",
    },
    .{
        .name = "hello_triangle",
        .main_file = "learnopengl/002_hello_triangle/main.zig",
    },
    .{
        .name = "hello_rectangle",
        .main_file = "learnopengl/003_hello_rectangle/main.zig",
    },
    .{
        .name = "hello_shaders",
        .main_file = "learnopengl/004_hello_shaders/main.zig",
    },
    .{
        .name = "hello_textures",
        .main_file = "learnopengl/005_hello_textures/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "hello_transformations",
        .main_file = "learnopengl/006_hello_transformations/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "hello_coordinates",
        .main_file = "learnopengl/007_hello_coordinates/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "hello_camera",
        .main_file = "learnopengl/008_hello_camera/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "hello_colors",
        .main_file = "learnopengl/009_hello_colors/main.zig",
        .dependencies = &.{},
    },
    .{
        .name = "hello_lighting",
        .main_file = "learnopengl/010_hello_lighting/main.zig",
        .dependencies = &.{},
    },
    .{
        .name = "hello_materials",
        .main_file = "learnopengl/011_hello_materials/main.zig",
        .dependencies = &.{},
    },
    .{
        .name = "lighting_maps",
        .main_file = "learnopengl/012_lighting_maps/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "light_casters",
        .main_file = "learnopengl/013_light_casters/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "multiple_lights",
        .main_file = "learnopengl/014_multiple_lights/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "model_loading",
        .main_file = "learnopengl/015_model_loading/main.zig",
        .dependencies = &.{ "zstbi", "assimp" },
    },
    .{
        .name = "depth_testing",
        .main_file = "learnopengl/016_depth_testing/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "stencil_testing",
        .main_file = "learnopengl/017_stencil_testing/main.zig",
        .dependencies = &.{"zstbi"},
    },
    .{
        .name = "how_to_vulkan",
        .main_file = "howtovulkan/main.zig",
        .api = .vulkan,
        .dependencies = &.{ "assimp", "ktx" },
    },
};

/// Each pub fn here is an external dependency applier.
/// The function name is the key used in Module.dependencies.
const dep_appliers = struct {
    pub fn sdl(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) void {
        const dep = b.dependency("sdl", .{ .target = target, .optimize = optimize });
        const lib = dep.artifact("SDL3");

        const translate = b.addTranslateC(.{
            .root_source_file = b.path("common/sdl_entry.h"),
            .target = target,
            .optimize = optimize,
        });
        translate.addIncludePath(lib.getEmittedIncludeTree());

        module.linkLibrary(lib);
        module.addImport("sdl_c", translate.createModule());
    }

    /// The bindings load Vulkan functions at runtime, so nothing links against the loader.
    pub fn vulkan(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) void {
        const dep = b.dependency("vulkan_zig", .{
            .registry = b.dependency("vulkan_headers", .{}).path("registry/vk.xml"),
        });
        const vulkan_module = dep.module("vulkan-zig");
        module.addImport("vulkan", vulkan_module);

        const vma_dep = b.dependency("vma_zig", .{ .target = target, .optimize = optimize });
        const vma_module = vma_dep.module("vma-zig");
        // Share our bindings so that vk types match on both sides.
        vma_module.addImport("vulkan", vulkan_module);
        module.addImport("vma", vma_module);
    }

    pub fn opengl(b: *std.Build, module: *std.Build.Module, _: std.Build.ResolvedTarget, _: std.lang.Optimize) void {
        const bindings = @import("zigglgen").generateModule(b, .{
            .api = .gl,
            .version = .@"4.1",
            .profile = .core,
            .extensions = &.{},
        });
        module.addImport("opengl", bindings);
    }

    pub fn zstbi(b: *std.Build, module: *std.Build.Module, _: std.Build.ResolvedTarget, _: std.lang.Optimize) void {
        const dep = b.dependency("zstbi", .{});
        module.addImport("stbi", dep.module("root"));
    }

    pub fn zmath(b: *std.Build, module: *std.Build.Module, _: std.Build.ResolvedTarget, _: std.lang.Optimize) void {
        const dep = b.dependency("zmath", .{});
        module.addImport("zmath", dep.module("root"));
    }

    /// libktx, built from source in vendor/ktx.
    pub fn ktx(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) void {
        const dep = b.dependency("ktx", .{ .target = target, .optimize = optimize });
        module.addImport("ktx", dep.module("ktx"));
    }

    pub fn assimp(b: *std.Build, module: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) void {
        const assimp_dep = b.dependency("zig_assimp", .{
            .target = target,
            .optimize = optimize,
            .formats = @as([]const u8, "Obj"),
            .double = false,
        });
        const lib = assimp_dep.artifact("assimp");

        const translate = b.addTranslateC(.{
            .root_source_file = b.path("common/assimp_entry.h"),
            .target = target,
            .optimize = optimize,
        });
        translate.addIncludePath(lib.getEmittedIncludeTree());

        module.linkLibrary(lib);
        module.addImport("assimp_c", translate.createModule());
    }
};

fn applyDep(
    b: *std.Build,
    module: *std.Build.Module,
    comptime dep_name: []const u8,
    comptime parent_name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    if (!@hasDecl(dep_appliers, dep_name)) {
        @compileError("Undefined dependency '" ++ dep_name ++ "' for module '" ++ parent_name ++ "'.");
    }
    @field(dep_appliers, dep_name)(b, module, target, optimize);
}

fn setupCommon(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const module = b.addModule("common", .{
        .root_source_file = b.path("common/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    applyDep(b, module, "sdl", "common", target, optimize);
    applyDep(b, module, "zmath", "common", target, optimize);
}

fn setupCommonOpengl(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const module = b.addModule("common_opengl", .{
        .root_source_file = b.path("common_opengl/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    module.addImport("common", b.modules.get("common").?);
    applyDep(b, module, "opengl", "common_opengl", target, optimize);
    applyDep(b, module, "zstbi", "common_opengl", target, optimize);
    applyDep(b, module, "assimp", "common_opengl", target, optimize);
}

/// Compiles a GLSL file to SPIR-V for Vulkan 1.3 with glslang, built from
/// source in vendor/glslang. glslang picks the stage from the file extension
/// (.vert, .frag, ...). The depfile makes it rerun when an included file
/// changes.
fn compileShader(b: *std.Build, source: std.Build.LazyPath) std.Build.LazyPath {
    // glslang runs on the build machine, once per shader.
    const glslang = b.dependency("glslang", .{
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const run = b.addRunArtifact(glslang.artifact("glslang"));
    run.addArgs(&.{ "-V", "--quiet", "--target-env", "vulkan1.3", "-o" });
    const spirv = run.addOutputFileArg("shader.spv");
    run.addArg("--depfile");
    _ = run.addDepFileOutputArg("shader.d");
    run.addFileArg(source);
    return spirv;
}

fn addExperiment(
    b: *std.Build,
    comptime m: Module,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) void {
    const module = b.createModule(.{
        .root_source_file = b.path("experiments/" ++ m.main_file),
        .target = target,
        .optimize = optimize,
    });

    module.addImport("common", b.modules.get("common").?);
    switch (m.api) {
        .opengl => module.addImport("common_opengl", b.modules.get("common_opengl").?),
        .vulkan => applyDep(b, module, "vulkan", m.name, target, optimize),
    }

    if (m.dependencies) |deps| {
        inline for (deps) |d| {
            applyDep(b, module, d, m.name, target, optimize);
        }
    }

    inline for (m.shaders) |shader| {
        const spirv = compileShader(b, b.path("experiments/" ++ shader));
        module.addAnonymousImport(std.fs.path.basename(shader), .{
            .root_source_file = spirv,
        });
    }

    const executable = b.addExecutable(.{
        .name = m.name,
        .root_module = module,
    });

    const install_step = b.step(m.name, "Build " ++ m.name);
    install_step.dependOn(&b.addInstallArtifact(executable, .{}).step);
    b.getInstallStep().dependOn(install_step);

    const run_step = b.step(m.name ++ "-run", "Run " ++ m.name);
    const run = b.addRunArtifact(executable);
    run.addPassthruArgs();
    run_step.dependOn(&run.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    setupCommon(b, target, optimize);
    setupCommonOpengl(b, target, optimize);

    inline for (experiments) |e| {
        addExperiment(b, e, target, optimize);
    }
}
