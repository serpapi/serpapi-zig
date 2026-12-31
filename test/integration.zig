//! Integration tests against the live serpapi.com backend.
//!
//! These mirror the serpapi-ruby spec suite:
//!  * search API (JSON + HTML decoders, dynamic and typed)
//!  * extract API (one page, a website's URLs, a crawl, a page it rejects)
//!  * location API (persistent and non-persistent connections)
//!  * account API
//!  * search archive API
//!  * image API (upload, then a Google Lens search on the uploaded image)
//!  * error reporting on invalid input (message, HTTP status, key-free URL)
//!  * usage reporting (User-Agent header, caller-provided `source`)
//!
//! Tests that need an API key read the SERPAPI_API_KEY environment variable
//! and are skipped otherwise (e.g. `SERPAPI_API_KEY=secret zig build itest`).

const std = @import("std");
const serpapi = @import("serpapi");
const testing = std.testing;

fn apiKey(allocator: std.mem.Allocator) ?[]u8 {
    return std.testing.environ.getAlloc(allocator, "SERPAPI_API_KEY") catch null;
}

test "search returns coffee results from google" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    var result = try client.search(.{
        .q = "coffee",
        .location = "Austin, TX, Texas, United States",
    });
    defer result.deinit();

    const metadata = result.value.object.get("search_metadata").?.object;
    try testing.expectEqualStrings("Success", metadata.get("status").?.string);
    const organic = result.value.object.get("organic_results").?.array;
    try testing.expect(organic.items.len > 1);
}

test "searchAs decodes into a typed struct" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    const Answer = struct {
        search_metadata: struct {
            id: []const u8,
            status: []const u8,
        },
    };

    var result = try client.searchAs(Answer, .{ .q = "coffee" });
    defer result.deinit();

    try testing.expectEqualStrings("Success", result.value.search_metadata.status);
    try testing.expect(result.value.search_metadata.id.len > 0);
}

test "html returns raw page" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    const page = try client.html(.{ .q = "coffee" });
    defer testing.allocator.free(page);

    try testing.expect(std.ascii.findIgnoreCase(page, "<html") != null);
}

test "md returns markdown page" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    const page = try client.md(.{ .q = "coffee" });
    defer testing.allocator.free(page);

    try testing.expect(page.len > 0);
    try testing.expect(std.ascii.findIgnoreCase(page, "<html") == null);
}

test "extract returns the content of a web page" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    // extract uses its own engine, whatever the constructor's default
    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    var page = try client.extract(.{ .url = "https://example.com/" });
    defer page.deinit();

    const root = page.value.object;
    try testing.expectEqualStrings("extract", root.get("search_parameters").?.object.get("engine").?.string);
    try testing.expectEqualStrings("Example Domain", root.get("page_information").?.object.get("title").?.string);
    try testing.expect(std.mem.indexOf(u8, root.get("markdown").?.string, "# Example Domain") != null);
}

test "extractAs maps and crawls a website into typed structs" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    const Map = struct { urls: []const struct { url: []const u8 } };
    var map = try client.extractAs(Map, .{ .url = "https://books.toscrape.com/", .mode = "map" });
    defer map.deinit();
    try testing.expect(map.value.urls.len > 1);
    try testing.expect(std.mem.startsWith(u8, map.value.urls[0].url, "https://books.toscrape.com/"));

    const Crawl = struct { pages: []const struct { url: []const u8, markdown: ?[]const u8 = null } };
    var crawl = try client.extractAs(Crawl, .{
        .url = "https://books.toscrape.com/",
        .mode = "crawl",
        .max_pages = 2,
        .max_depth = 1,
    });
    defer crawl.deinit();
    try testing.expect(crawl.value.pages.len > 0 and crawl.value.pages.len <= 2);
    try testing.expect(crawl.value.pages[0].markdown.?.len > 0);
}

test "md and html return an extracted page as text" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    const markdown = try client.md(.{ .engine = "extract", .url = "https://example.com/" });
    defer testing.allocator.free(markdown);
    try testing.expect(std.mem.indexOf(u8, markdown, "# Example Domain") != null);

    const page = try client.html(.{ .engine = "extract", .url = "https://example.com/" });
    defer testing.allocator.free(page);
    try testing.expect(std.ascii.findIgnoreCase(page, "<html") != null);
}

test "extract reports a page it cannot extract" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    // the Extract API only processes HTML pages
    const pdf = "https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf";
    try testing.expectError(serpapi.Error.SerpApiError, client.extract(.{ .url = pdf }));
    const info = client.lastError().?;
    try testing.expect(info.message.len > 0);
    try testing.expect(info.search_id != null);
    try testing.expect(std.mem.indexOf(u8, info.url.?, "engine=extract") != null);
    try testing.expect(std.mem.indexOf(u8, info.url.?, key) == null);
}

test "location API returns Austin locations" {
    var client = try serpapi.Client.init(testing.allocator, .{});
    defer client.deinit();

    var result = try client.location(.{ .q = "Austin", .limit = 3 });
    defer result.deinit();

    const locations = result.value.array;
    try testing.expect(locations.items.len > 0);
    const first = locations.items[0].object;
    try testing.expect(std.mem.startsWith(u8, first.get("name").?.string, "Austin"));
}

test "location API works without persistent connection" {
    var client = try serpapi.Client.init(testing.allocator, .{ .persistent = false });
    defer client.deinit();

    try testing.expect(!client.persistent);

    // two sequential requests, each on a fresh connection
    inline for (.{ "Austin", "Dallas" }) |city| {
        var result = try client.location(.{ .q = city, .limit = 3 });
        defer result.deinit();
        try testing.expect(result.value.array.items.len > 0);
    }
}

test "account API returns account info" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    var result = try client.account();
    defer result.deinit();

    try testing.expect(result.value.object.get("account_id") != null);
    try testing.expect(result.value.object.get("account_email") != null);
}

test "accountAs overrides the constructor api_key" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = "invalid_key" });
    defer client.deinit();

    var result = try client.accountAs(std.json.Value, .{ .api_key = key });
    defer result.deinit();

    try testing.expect(result.value.object.get("account_id") != null);
}

test "search archive returns a past search" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    var original = try client.search(.{ .q = "coffee" });
    defer original.deinit();
    const search_id = original.value.object.get("search_metadata").?.object.get("id").?.string;

    var archived = try client.searchArchive(search_id);
    defer archived.deinit();

    const archived_id = archived.value.object.get("search_metadata").?.object.get("id").?.string;
    try testing.expectEqualStrings(search_id, archived_id);
}

test "search archive returns a past search as html, markdown, and typed results" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    const Metadata = struct { search_metadata: struct { id: []const u8, status: []const u8 } };
    var original = try client.searchAs(Metadata, .{ .q = "coffee" });
    defer original.deinit();
    const search_id = original.value.search_metadata.id;

    var archived = try client.searchArchiveAs(Metadata, search_id);
    defer archived.deinit();
    try testing.expectEqualStrings(search_id, archived.value.search_metadata.id);
    try testing.expectEqualStrings("Success", archived.value.search_metadata.status);

    const page = try client.searchArchiveHtml(search_id);
    defer testing.allocator.free(page);
    try testing.expect(std.ascii.findIgnoreCase(page, "<html") != null);

    const markdown = try client.searchArchiveMd(search_id);
    defer testing.allocator.free(markdown);
    try testing.expect(markdown.len > 0);
    try testing.expect(std.ascii.findIgnoreCase(markdown, "<html") == null);
}

test "a default output does not change the format a method returns" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google", .output = "md" });
    defer client.deinit();

    var original = try client.search(.{ .q = "coffee" });
    defer original.deinit();
    const search_id = original.value.object.get("search_metadata").?.object.get("id").?.string;

    var archived = try client.searchArchive(search_id);
    defer archived.deinit();
    try testing.expect(archived.value.object.get("organic_results") != null);

    const page = try client.searchArchiveHtml(search_id);
    defer testing.allocator.free(page);
    try testing.expect(std.ascii.findIgnoreCase(page, "<html") != null);

    const markdown = try client.searchArchiveMd(search_id);
    defer testing.allocator.free(markdown);
    try testing.expect(std.ascii.findIgnoreCase(markdown, "<html") == null);

    var extracted = try client.extract(.{ .url = "https://example.com/" });
    defer extracted.deinit();
    try testing.expect(extracted.value.object.get("markdown") != null);
}

test "locationAs decodes locations into typed structs" {
    var client = try serpapi.Client.init(testing.allocator, .{});
    defer client.deinit();

    const Location = struct { name: []const u8, canonical_name: []const u8, target_type: []const u8 };
    var result = try client.locationAs([]const Location, .{ .q = "Austin", .limit = 3 });
    defer result.deinit();

    try testing.expect(result.value.len > 0);
    try testing.expect(result.value.len <= 3);
    try testing.expect(std.mem.startsWith(u8, result.value[0].name, "Austin"));
    try testing.expect(result.value[0].canonical_name.len > 0);
}

test "invalid api key reports a serpapi error" {
    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = "invalid_key", .engine = "google" });
    defer client.deinit();

    const result = client.search(.{ .q = "coffee" });
    try testing.expectError(serpapi.Error.SerpApiError, result);
    try testing.expect(client.errorMessage() != null);
}

test "lastError reports the status and a key-free url" {
    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = "invalid_key_0123456789", .engine = "google" });
    defer client.deinit();

    try testing.expectError(serpapi.Error.SerpApiError, client.search(.{ .q = "coffee" }));
    const info = client.lastError().?;
    try testing.expectEqual(std.http.Status.unauthorized, info.status.?);
    try testing.expectEqualStrings(client.errorMessage().?, info.message);
    try testing.expect(std.mem.startsWith(u8, info.url.?, "https://serpapi.com/search?q=coffee&"));
    try testing.expect(std.mem.indexOf(u8, info.url.?, "api_key") == null);
    try testing.expect(std.mem.indexOf(u8, info.url.?, "invalid_key_0123456789") == null);
    try testing.expect(std.mem.indexOf(u8, info.message, "invalid_key_0123456789") == null);

    // the client prints with its key masked
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try out.writer.print("{f}", .{client});
    try testing.expect(std.mem.indexOf(u8, out.written(), "invalid_key_0123456789") == null);
    try testing.expect(std.mem.indexOf(u8, out.written(), "inva****6789") != null);
}

test "lastError reports a 404 from the search archive" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    try testing.expectError(serpapi.Error.SerpApiError, client.searchArchive("0000000000000000000000ff"));
    const info = client.lastError().?;
    try testing.expectEqual(std.http.Status.not_found, info.status.?);
    try testing.expectEqualStrings("Search not found.", info.message);
    try testing.expect(std.mem.startsWith(u8, info.url.?, "https://serpapi.com/searches/0000000000000000000000ff.json"));
    try testing.expect(std.mem.indexOf(u8, info.url.?, key) == null);
}

test "typed decoding reports a serpapi error instead of a parse error" {
    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = "invalid_key", .engine = "google" });
    defer client.deinit();

    // a struct whose fields are all optional would otherwise decode an
    // error payload as an empty success
    const Answer = struct { search_metadata: ?struct { id: []const u8 } = null };
    const result = client.searchAs(Answer, .{ .q = "coffee" });
    try testing.expectError(serpapi.Error.SerpApiError, result);
    try testing.expect(client.errorMessage() != null);
}

test "missing query reports a serpapi error" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google" });
    defer client.deinit();

    const result = client.search(.{});
    try testing.expectError(serpapi.Error.SerpApiError, result);
    const message = client.errorMessage().?;
    try testing.expect(std.ascii.findIgnoreCase(message, "missing query") != null);
}

test "persistent connection performs multiple searches" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{
        .api_key = key,
        .engine = "google",
        .persistent = true,
    });
    defer client.deinit();

    inline for (.{ "coffee", "tea" }) |query| {
        var result = try client.search(.{ .q = query });
        defer result.deinit();
        try testing.expect(result.value.object.get("organic_results") != null);
    }
}

test "a caller's source is sent once, and the library adds none" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    // serpapi.com echoes neither the User-Agent (checked offline) nor
    // `source` back, so read the sent URL from lastError(): an archive
    // lookup of an unknown id is a 404 that costs no search credit.
    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .source = "serpapi-zig-itest" });
    defer client.deinit();

    try testing.expectError(serpapi.Error.SerpApiError, client.searchArchive("0000000000000000000000fe"));
    const info = client.lastError().?;
    try testing.expectEqual(std.http.Status.not_found, info.status.?);
    const url = info.url.?;
    try testing.expect(std.mem.startsWith(u8, url, "https://serpapi.com/searches/0000000000000000000000fe.json?"));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, url, "source="));
    try testing.expect(std.mem.indexOf(u8, url, "source=serpapi-zig-itest") != null);
    try testing.expect(std.mem.indexOf(u8, url, "serpapi-zig%3A") == null);
}

/// Smallest valid PNG: a 1x1 transparent pixel.
const png_1x1 = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1f\x15\xc4\x89" ++
    "\x00\x00\x00\x0aIDATx\x9cc\x00\x01\x00\x00\x05\x00\x01\x0d\x0a\x2d\xb4\x00\x00\x00\x00IEND\xaeB\x60\x82";

test "uploadImage uploads a file" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "pixel.png", .data = png_1x1 });
    const path = try std.fmt.allocPrint(testing.allocator, ".zig-cache/tmp/{s}/pixel.png", .{tmp.sub_path});
    defer testing.allocator.free(path);

    var upload = try client.uploadImage(path, .{});
    defer upload.deinit();

    try testing.expectEqualStrings("Image uploaded successfully.", upload.value.object.get("message").?.string);
    try testing.expect(upload.value.object.get("image_id").?.string.len > 0);
}

test "uploadImageBytesAs uploads in-memory bytes with a per-call api_key" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    // search defaults are not forwarded to the Image API
    var client = try serpapi.Client.init(testing.allocator, .{ .engine = "google_lens", .output = "html" });
    defer client.deinit();

    // no extension: the content type comes from the PNG signature
    var upload = try client.uploadImageBytesAs(struct { image_id: []const u8 }, png_1x1, "image", .{ .api_key = key });
    defer upload.deinit();

    try testing.expect(upload.value.image_id.len > 0);
}

test "uploadImageBytes rejects an invalid image" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key });
    defer client.deinit();

    try testing.expectError(serpapi.Error.SerpApiError, client.uploadImageBytes("invalid image data", "invalid.txt", .{}));
    try testing.expect(std.mem.indexOf(u8, client.errorMessage().?, "Invalid image format") != null);
    const info = client.lastError().?;
    try testing.expectEqual(std.http.Status.bad_request, info.status.?);
    try testing.expectEqualStrings("https://serpapi.com/image", info.url.?);
}

test "uploadImageBytes rejects an invalid api key" {
    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = "invalid_api_key" });
    defer client.deinit();

    try testing.expectError(serpapi.Error.SerpApiError, client.uploadImageBytes(png_1x1, "image.png", .{}));
    const message = client.errorMessage().?;
    try testing.expect(std.ascii.findIgnoreCase(message, "invalid api key") != null);
    try testing.expect(std.mem.indexOf(u8, message, "invalid_api_key") == null);
    try testing.expectEqualStrings("https://serpapi.com/image", client.lastError().?.url.?);
}

test "google lens searches an uploaded image" {
    const key = apiKey(testing.allocator) orelse return error.SkipZigTest;
    defer testing.allocator.free(key);

    var client = try serpapi.Client.init(testing.allocator, .{ .api_key = key, .engine = "google_lens" });
    defer client.deinit();

    var upload = try client.uploadImageBytes(png_1x1, "pixel.png", .{});
    defer upload.deinit();
    const image_id = upload.value.object.get("image_id").?.string;

    var results = try client.search(.{ .image_id = image_id });
    defer results.deinit();

    const metadata = results.value.object.get("search_metadata").?.object;
    try testing.expectEqualStrings("Success", metadata.get("status").?.string);
}
