const std = @import("std");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const plugin = b.addLibrary(.{
        .name = "HelloVst3Zig",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        }),
        .linkage = .dynamic,
    });

    const translate_c = b.dependency("translate_c", .{});
    const t: Translator = .init(translate_c, .{
        .c_source_file = b.dependency("vst3_c_api", .{}).path("vst3_c_api.h"),
        .target = target,
        .optimize = optimize,
    });
    plugin.root_module.addImport("vst3", t.mod);

    const os = target.result.os.tag;
    const arch = target.result.cpu.arch;
    const bundle_path = if (target.query.isNative())
        b.fmt("{s}.vst3", .{plugin.name})
    else
        b.fmt("{t}-{t}/{s}.vst3", .{ arch, os, plugin.name });
    const contents = b.fmt("{s}/Contents", .{bundle_path});
    const binary_path = switch (os) {
        .macos => b.fmt("{s}/MacOS/{s}", .{ contents, plugin.name }),
        .windows => b.fmt("{s}/{s}-win/{s}.vst3", .{
            contents, if (arch == .aarch64) "arm64" else @tagName(arch), plugin.name,
        }),
        .linux => b.fmt("{s}/{t}-linux/{s}.so", .{ contents, arch, plugin.name }),
        else => @panic("unsupported VST3 platform"),
    };
    const install_binary = b.addInstallFile(plugin.getEmittedBin(), binary_path);
    const install_step = b.getInstallStep();

    if (os == .macos) {
        const install_plist = b.addInstallFile(b.path("res/Info.plist"), b.fmt("{s}/Info.plist", .{contents}));

        if (b.graph.host.result.os.tag == .macos) {
            const adhoc_sign_run = addAdhocSign(b, b.graph.path(.install_prefix, bundle_path));
            adhoc_sign_run.step.dependOn(&install_binary.step);
            adhoc_sign_run.step.dependOn(&install_plist.step);
            install_step.dependOn(&adhoc_sign_run.step);
        } else {
            install_step.dependOn(&install_binary.step);
            install_step.dependOn(&install_plist.step);
        }
    } else {
        install_step.dependOn(&install_binary.step);
    }
}

fn addAdhocSign(
    b: *std.Build,
    bundle_path: std.Build.LazyPath,
) *std.Build.Step.Run {
    const adhoc_sign_cmd = b.addSystemCommand(&.{
        "codesign",
        "--sign",
        "-",
        "--force",
    });
    adhoc_sign_cmd.addDirectoryArg2(bundle_path, .{});
    adhoc_sign_cmd.has_side_effects = true;
    _ = adhoc_sign_cmd.captureStdErr(.{});
    return adhoc_sign_cmd;
}
