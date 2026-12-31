const std = @import("std");
const builtin = @import("builtin");
const manifest = @import("build.zig.zon");

// Zig 0.17 resolves the install prefix while the build runs, not while
// build.zig configures it: `b.install_path` is gone and the prefix is a
// LazyPath. `addFmt` takes LazyPaths too. Drop with Zig 0.16 support.
const zig_0_17 = builtin.zig_version.major > 0 or builtin.zig_version.minor >= 17;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // serpapi module: zero dependency, std only.
    const mod = b.addModule("serpapi", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // The library version reported to serpapi.com comes straight from the
    // package manifest, so `rake release` and the User-Agent agree.
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", manifest.version);
    mod.addOptions("build_options", build_options);

    // Unit tests: zig build test
    // the name also disambiguates kcov's per-binary report directories
    const mod_tests = b.addTest(.{ .name = "unit-tests", .root_module = mod });
    const run_mod_tests = b.addRunArtifact(mod_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_mod_tests.step);

    // Integration tests (hit serpapi.com, require SERPAPI_API_KEY): zig build itest
    const itest_mod = b.createModule(.{
        .root_source_file = b.path("test/integration.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "serpapi", .module = mod }},
    });
    const itests = b.addTest(.{ .name = "integration-tests", .root_module = itest_mod });
    const run_itests = b.addRunArtifact(itests);
    const itest_step = b.step("itest", "Run integration tests against serpapi.com (needs SERPAPI_API_KEY)");
    itest_step.dependOn(&run_itests.step);

    // Out-of-box testing demo: zig build oobt
    const demo = b.addExecutable(.{
        .name = "demo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("oobt/demo.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "serpapi", .module = mod }},
        }),
    });
    b.installArtifact(demo);
    const run_demo = b.addRunArtifact(demo);
    const oobt_step = b.step("oobt", "Run out-of-box testing demo (needs SERPAPI_API_KEY)");
    oobt_step.dependOn(&run_demo.step);

    // Benchmark persistent vs non-persistent connections: zig build bench
    const bench = b.addExecutable(.{
        .name = "benchmark",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/benchmark.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "serpapi", .module = mod }},
        }),
    });
    const run_bench = b.addRunArtifact(bench);
    const bench_step = b.step("bench", "Benchmark persistent vs non-persistent connections (needs SERPAPI_API_KEY)");
    bench_step.dependOn(&run_bench.step);

    // Code coverage: zig build cov (requires kcov)
    //
    // Zig omits generic (`anytype`) functions that a test binary never
    // instantiates, so a unit-test-only report flatters itself by shrinking
    // the denominator. Both suites are measured and merged to cover the
    // HTTP paths; export SERPAPI_API_KEY for the full picture.
    const cov_dir: std.Build.LazyPath = if (zig_0_17)
        b.graph.path(.install_prefix, "coverage")
    else
        .{ .cwd_relative = b.pathJoin(&.{ b.install_path, "coverage" }) };
    // Match on the path fragment rather than an absolute --include-path:
    // the unit-test binary records source paths relative to the build root
    // on Linux, so an absolute include path selects nothing there.
    const include = "--include-pattern=src/";

    // kcov does not create missing parent directories
    const cov_mkdir = b.addSystemCommand(&.{ "mkdir", "-p" });
    cov_mkdir.addDirectoryArg(cov_dir);
    cov_mkdir.has_side_effects = true;

    const cov_unit = b.addSystemCommand(&.{ "kcov", include });
    cov_unit.addDirectoryArg(cov_dir.path(b, "unit"));
    cov_unit.addArtifactArg(mod_tests);
    cov_unit.has_side_effects = true;
    cov_unit.step.dependOn(&cov_mkdir.step);

    const cov_itest = b.addSystemCommand(&.{ "kcov", include });
    cov_itest.addDirectoryArg(cov_dir.path(b, "itest"));
    cov_itest.addArtifactArg(itests);
    cov_itest.has_side_effects = true;
    cov_itest.step.dependOn(&cov_mkdir.step);

    // Merge the per-run report directories, whose names carry a build hash
    // (`unit-tests.a1b2c3d4`). Handing kcov their parent directory instead
    // silently keeps only one of the two on Linux. The coverage directory
    // comes in as $1.
    const cov_merge = b.addSystemCommand(&.{
        "sh",
        "-c",
        "rm -rf \"$1/merged\" && kcov --merge \"$1/merged\" \"$1\"/unit/unit-tests.* \"$1\"/itest/integration-tests.*",
        "sh",
    });
    cov_merge.addDirectoryArg(cov_dir);
    cov_merge.has_side_effects = true;
    cov_merge.step.dependOn(&cov_unit.step);
    cov_merge.step.dependOn(&cov_itest.step);

    const cov_step = b.step("cov", "Measure code coverage with kcov (needs kcov; SERPAPI_API_KEY for full coverage)");
    cov_step.dependOn(&cov_merge.step);

    // Lint: zig build lint (checks formatting, demos included)
    const lint_paths = [_][]const u8{ "build.zig", "src", "test", "oobt", "bench", "demo" };
    const lint = b.addFmt(.{ .paths = if (zig_0_17) b.pathList(&lint_paths) else &lint_paths, .check = true });
    const lint_step = b.step("lint", "Check code formatting (zig fmt --check)");
    lint_step.dependOn(&lint.step);

    // Docs: zig build doc
    const doc_obj = b.addObject(.{ .name = "serpapi", .root_module = mod });
    const install_docs = b.addInstallDirectory(.{
        .source_dir = doc_obj.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });
    const doc_step = b.step("doc", "Build documentation");
    doc_step.dependOn(&install_docs.step);
}
