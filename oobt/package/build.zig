//! Out-of-box test of the published package.
//!
//! A standalone consumer project, built the way a user's project is: it
//! gets serpapi with `zig fetch --save`, not from this checkout. Its
//! `build.zig.zon` lists no dependency on purpose. `rake oobt:package`
//! copies this directory and `oobt/demo.zig` to a temporary directory,
//! fetches a git ref of serpapi-zig there (the release tag by default), and
//! runs the demo against it.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const serpapi = b.dependency("serpapi", .{
        .target = target,
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "oobt",
        .root_module = b.createModule(.{
            .root_source_file = b.path("demo.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "serpapi", .module = serpapi.module("serpapi") }},
        }),
    });

    const run_exe = b.addRunArtifact(exe);
    const run_step = b.step("run", "Run the out-of-box demo against the fetched package (needs SERPAPI_API_KEY)");
    run_step.dependOn(&run_exe.step);
}
