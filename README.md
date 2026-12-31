# SerpApi Zig Library

[![serpapi-zig](https://github.com/serpapi/serpapi-zig/actions/workflows/ci.yml/badge.svg)](https://github.com/serpapi/serpapi-zig/actions/workflows/ci.yml)

Integrate search results and web page content into your AI workflow, RAG, fine-tuning, or Zig application using this official [SerpApi](https://serpapi.com) Zig SDK. Search Google, Google Maps, Google Shopping, Baidu, Yandex, Yahoo, eBay, App Stores, and more with [200+ Search APIs](https://serpapi.com/search-engine-apis), and get the content of any public web page with the [Extract API](https://serpapi.com/extract-api).

## Features
  * `persistent` → Keep socket connection open to save on SSL handshake / reconnection (about 4x faster on repeated searches).
  * `md` → Markdown output, token-efficient and ready to feed to LLMs and AI agents. [Search API — Markdown](#search-api--markdown)
  * `extract` → get the content of any public web page as Markdown, or crawl a website. [Extract API](#extract-api)
  * `uploadImage` → upload a local image, then search it with Google Lens. [Google Lens with File Upload](#google-lens-with-file-upload)
  * zero dependency → only the Zig standard library (`std.http`, `std.json`), nothing else to fetch.
  * cross platform → Linux, macOS, and Windows.
  * extensive documentation → easy to follow.

## Installation

Zig 0.16 or 0.17 is required. CI tests Zig 0.16.0 and 0.17.1.

Add the dependency to your project:

```bash
zig fetch --save 'git+https://github.com/serpapi/serpapi-zig#v1.3.0'
```

Then wire the module in your `build.zig`:

```zig
const serpapi = b.dependency("serpapi", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("serpapi", serpapi.module("serpapi"));
```

## Simple Usage

Query parameters are plain anonymous structs — field names are parameter
names; values may be strings, integers, floats, or booleans.

```zig
const std = @import("std");
const serpapi = @import("serpapi");

pub fn main(init: std.process.Init) !void {
    const api_key = init.environ_map.get("SERPAPI_KEY") orelse
        return error.MissingSerpApiKey;

    var client = try serpapi.Client.init(init.gpa, .{
        .engine = "google",
        .api_key = api_key,
    });
    defer client.deinit();

    var results = try client.search(.{ .q = "coffee" });
    defer results.deinit();

    std.debug.print("{f}\n", .{std.json.fmt(results.value, .{ .whitespace = .indent_2 })});
}
```

This example runs a search for "coffee" on Google. It returns the results as a
`std.json.Parsed(std.json.Value)` tree. See the
[playground](https://serpapi.com/playground) to generate your own query.

A complete, runnable version of this program lives in
[oobt/demo.zig](oobt/demo.zig) — it prints the title and link of every
organic result, then uploads a tiny image. Run it against the live API with
`zig build oobt`.

For a typed-result example against a different engine, see
[demo/flight_tracker](demo/flight_tracker) — a **standalone** Zig project
(its own `build.zig`/`build.zig.zon`, not built through this repo's
`build.zig`) that tracks a round trip from Austin to Paris on the Google
Flights API. It doubles as a worked example of wiring `serpapi` into a
downstream project's build:

```bash
cd demo/flight_tracker
SERPAPI_KEY=<secret_serpapi_key> zig build run
```

The SerpApi key can be obtained from [serpapi.com/signup](https://serpapi.com/users/sign_up?plan=free).

Environment variables are a secure, safe, and easy way to manage secrets:
set `export SERPAPI_KEY=<secret_serpapi_key>` in your shell, and the example
above reads it with `init.environ_map.get("SERPAPI_KEY")` — never hardcode
the key in source code.

As everywhere in Zig, the caller owns returned resources: results from JSON
APIs are released with `deinit()`, raw HTML and Markdown slices with
`allocator.free()`.
The remaining examples omit the `defer` cleanup lines for brevity.

## Client options

The `serpapi.Client.init` constructor takes an allocator and an anonymous
struct. `timeout` and `persistent` configure the client; every other field
becomes a default query parameter applied to every request:

```zig
var client = try serpapi.Client.init(allocator, .{
    .api_key = api_key,  // read from the SERPAPI_KEY environment variable
    .engine = "google",  // default search engine
    .gl = "us",          // any other field: default query parameter
    .timeout = 30,       // HTTP timeout in seconds [default: 120]
    .persistent = true,  // keep the connection open [default: true]
});
```

All fields are optional. Parameters passed to a method call override the
defaults provided to the constructor. A default `output` does not change the
format a method returns: `search` still returns JSON, and `md` Markdown. Call
`client.deinit()` when the client is no longer needed; it closes the connection
and frees all resources.

The client reports its configuration back:

```zig
client.engine()     // ?[]const u8: default engine, "google" here
client.apiKey()     // ?[]const u8: the API key given to the constructor
serpapi.version     // the library version, "1.3.0"
serpapi.user_agent  // "serpapi-zig/1.3.0 zig/0.16.0 (macos; aarch64)"
```

Every request sends `serpapi.user_agent` as its `User-Agent` header, so
SerpApi can see which library versions, Zig versions and platforms are in
use and focus testing on them. It names the library version, the Zig
compiler that built the client, and the build target's OS and CPU
architecture; it carries no search parameters and nothing about your
account. The client adds no `source` query parameter: a `source` you pass
yourself, to the constructor or a call, is sent as given, with searches and
image uploads alike.

Printing the client masks the API key, as serpapi-ruby's `inspect` does —
the first and last four characters of a key longer than eight, `****`
otherwise:

```zig
std.debug.print("{f}\n", .{client});
// serpapi.Client{ .engine = "google", .timeout = 30, .persistent = true, .api_key = "abcd****wxyz" }
```

The key is stored apart from the other defaults, so dumping the client's
fields with `{any}` does not reveal it either.

`timeout` bounds the whole request — connecting, TLS handshake, and reading
the response — and a request that overruns it fails with `error.Timeout`
(details in `client.errorMessage()`), dropping the stalled connection so the
next request starts fresh. Set it to `0` to wait indefinitely. The request
runs on a worker thread from the client's own `std.Io.Threaded` pool so it
can be interrupted; in a single-threaded build the limit is not enforced and
the request simply runs to completion.

## APIs

### Search API

```zig
var results = try client.search(.{
    .q = "coffee",
    .location = "Austin, TX, Texas, United States",
});
const organic = results.value.object.get("organic_results").?.array;
```

doc: [serpapi.com/search-api](https://serpapi.com/search-api)

### Search API — typed results

Following `std.json.parseFromSlice`, every JSON method has an `As` variant
that decodes into your own struct instead of a dynamic tree. Unknown JSON
fields are ignored, so declare only what you need:

```zig
const Answer = struct {
    search_metadata: struct { id: []const u8, status: []const u8 },
};

var results = try client.searchAs(Answer, .{ .q = "coffee" });
std.debug.print("status: {s}\n", .{results.value.search_metadata.status});
```

Also available: `extractAs`, `locationAs`, `searchArchiveAs`, `accountAs`,
`uploadImageAs`, and `uploadImageBytesAs`.

### Search API — raw HTML

`html` returns the raw HTML page from the search engine. It is useful for
training AI models, RAG, debugging, or when you need to parse the HTML
yourself.

```zig
const page = try client.html(.{ .q = "coffee" });
```

doc: [serpapi.com/search-api](https://serpapi.com/search-api)

### Search API — Markdown

`md` returns the search results as Markdown: the same page the search engine
served, rendered by the backend into a compact, token-efficient document. It
is useful for feeding search results directly into LLMs, AI agents, and RAG
pipelines, where raw HTML would waste most of the context window.

```zig
const page = try client.md(.{ .q = "coffee" });
```

This code prints the search results as Markdown — headings, tables, and
links, with no HTML markup to strip. :)

doc: [serpapi.com/search-api](https://serpapi.com/search-api)

### Extract API

`extract` returns the content of any public web page: the main content as
Markdown, along with page information, meta tags, structured data, links and
images.

```zig
var page = try client.extract(.{ .url = "https://example.com/" });
if (page.value.object.get("markdown")) |markdown| {
    std.debug.print("{s}\n", .{markdown.string});
}
```

The API leaves out empty fields, so check for the ones you need. It does not
run JavaScript either, so a page rendered by JavaScript may have no `markdown`.

Set `mode` to list the URLs of a website, or to crawl it. A crawl consumes one
search credit per extracted page, so it can cost up to `max_pages` credits (10
by default, 100 at most):

```zig
// list the URLs of a website, from page links and sitemaps
var map = try client.extract(.{ .url = "https://books.toscrape.com/", .mode = "map" });
const urls = map.value.object.get("urls");

// crawl a website, and extract every page visited
var crawl = try client.extract(.{
    .url = "https://books.toscrape.com/",
    .mode = "crawl",
    .max_pages = 3,
    .max_depth = 1,
});
const pages = crawl.value.object.get("pages");
```

`extract` always uses the `extract` engine, whatever the constructor's
default: a call that passes an `engine`, or leaves out the `url`, does not
compile. Its `timeout` parameter is the Extract API's limit for fetching a
page, in milliseconds; the client's own limit, in seconds, is the `timeout`
given to the constructor.

A page that cannot be extracted, such as a PDF, fails with
`error.SerpApiError`, and `client.errorMessage()` gives the reason. The URL of
a page covered by a dedicated engine, such as a Google search, returns the
results of that engine, without a `markdown` field.

`extract` always returns JSON. For the Markdown or the HTML alone, as a string,
call `md` or `html` with the `extract` engine:

```zig
const markdown = try client.md(.{ .engine = "extract", .url = "https://example.com/" });
```

Use `extract` when you need to know that a page could not be extracted: for some
of those pages, `md` and `html` do not fail, and return the API's error text or
an empty page as if it were the content.

doc: [serpapi.com/extract-api](https://serpapi.com/extract-api)

### Location API

```zig
var locations = try client.location(.{ .q = "Austin", .limit = 3 });
```

doc: [serpapi.com/locations-api](https://serpapi.com/locations-api)

### Search Archive API

Retrieve a past search by id — the id comes from
`results.value.object.get("search_metadata").?.object.get("id")`.

```zig
var archived = try client.searchArchive(search_id);

// or as raw HTML:
const page = try client.searchArchiveHtml(search_id);

// or as Markdown:
const markdown = try client.searchArchiveMd(search_id);
```

Retrieving a past search from the archive is free of charge.

doc: [serpapi.com/search-archive-api](https://serpapi.com/search-archive-api)

### Account API

```zig
var account = try client.account();
```

The api_key provided to the constructor is used; override it with
`client.accountAs(std.json.Value, .{ .api_key = "other key" })`.

doc: [serpapi.com/account-api](https://serpapi.com/account-api)

### Google Lens with File Upload

Upload an image with the Image API, then use its image ID in a Google Lens
search. Uploaded image IDs expire after 10 minutes.

```zig
var upload = try client.uploadImage("./image.jpg", .{});
const image_id = upload.value.object.get("image_id").?.string;

var results = try client.search(.{ .engine = "google_lens", .image_id = image_id });
const visual_matches = results.value.object.get("visual_matches");
```

The image already in memory? Pass its bytes and a file name instead:
`client.uploadImageBytes(bytes, "image.jpg", .{})`. The content type is
detected from the image signature (jpg, jpeg, png, webp), falling back to
the file name's extension.

The image is sent as `multipart/form-data` in a `POST` to
`https://serpapi.com/image`, with the `api_key` in the form body rather
than the URL; override it per call with `.{ .api_key = "other key" }`.
Search defaults from the constructor (`engine`, `output`, ...) are not sent.
Images larger than 500 KiB (`serpapi.image_max_size`) fail with
`error.ImageTooLarge` before anything is read or sent, and file errors such
as `error.FileNotFound` are returned as-is.

doc: [serpapi.com/image-api](https://serpapi.com/image-api) · [Google Lens image upload](https://serpapi.com/google-lens-upload-an-image)

## Error handling

Methods return a Zig error union. When serpapi.com replies with an
`{"error": "..."}` payload, whatever the HTTP status, the call returns
`error.SerpApiError` and the backend message is available from
`client.errorMessage()`:

```zig
const results = client.search(.{}) catch |err| switch (err) {
    error.SerpApiError => {
        std.debug.print("serpapi.com says: {s}\n", .{client.errorMessage().?});
        return err;
    },
    else => return err,
};
```

A search with no results is such a reply: "Google hasn't returned any results
for this query.", with HTTP 200. `client.lastError().?.status` is then `.ok`,
which tells it apart from a failed request. `md` and `html` do not fail in that
case: they return the page as it is, and `md` gives the message under an
`## Error` heading.

Other errors, all with details in `client.errorMessage()`:
`error.HttpRequestFailed` (non-200 status without an error payload — the
message is the raw body, or the status name when the body is empty),
`error.JsonParseError` (response was not valid JSON, or did not fit the
requested type), `error.Timeout` (the request overran the client's `timeout`),
`error.ImageTooLarge` (an upload over `serpapi.image_max_size`, never sent),
plus any network / TLS / allocation / file errors propagated from the
standard library. The client errors are grouped in `serpapi.Error`.

`client.lastError()` returns the details of the last failure, mirroring
serpapi-ruby's `SerpApiError`: the `message` (same as `errorMessage()`), the
HTTP `status`, the request `url` with the `api_key` left out — safe to log —
and the `search_id` when serpapi.com assigned one to the failed search.
`status` is null when no response arrived (`error.Timeout`).

Both describe the most recent request only: every request clears them
first, so they are null after a success, and after a transport error (DNS,
connection, TLS) — such errors carry no details beyond the Zig error itself.

```zig
var archived = client.searchArchive(search_id) catch |err| {
    if (client.lastError()) |info| {
        // SerpApiError: HTTP 404 https://serpapi.com/searches/<id>.json: Search not found.
        std.debug.print("{t}: HTTP {?d} {?s}: {s}\n", .{
            err, if (info.status) |s| @intFromEnum(s) else null, info.url, info.message,
        });
    }
    return err;
};
```

A `Client` is not thread-safe — `errorMessage()` and `lastError()` report the
last failure seen by that instance — so use one client per thread.

## Search asynchronous

Pass `async = true` to submit a search without blocking on the result, then
fetch it later from the Search Archive API:

```zig
var submitted = try client.search(.{ .q = "coffee", .async = true });
const search_id = submitted.value.object.get("search_metadata").?.object.get("id").?.string;

// ... later: poll until search_metadata.status is "Success"
var results = try client.searchArchive(search_id);
```

## Search at scale

With `persistent = true` (the default), the client keeps the TLS connection
to serpapi.com open between requests, skipping the TCP + TLS handshake on
every search after the first. On repeated searches, which serpapi.com answers
from its cache, this is about 4x faster than reconnecting (10 sequential
searches: ~0.33s persistent vs ~1.45s not). A new search spends most of its
time on serpapi.com's side, so the gain is smaller there, about 1.2x. To
measure both, run `zig build bench` twice: the second run hits the cache.

```zig
for (queries) |query| {
    var results = try client.search(.{ .q = query });
    defer results.deinit();
    // process results...
}
```

## Developer workflow

```bash
zig build test    # run unit tests (no network)
zig build itest   # run integration tests against serpapi.com (needs SERPAPI_KEY)
zig build oobt    # out-of-box testing: build + run the demo app (needs SERPAPI_KEY)
zig build bench   # benchmark persistent vs non-persistent connections (needs SERPAPI_KEY)
zig build cov     # measure code coverage (needs kcov + SERPAPI_KEY)
zig build lint    # check formatting (zig fmt --check), demos included
zig build doc     # generate API documentation under zig-out/docs
```

The two demos are standalone projects; build them from the repo root with
`--build-file` (or `rake demos`):

```bash
zig build --build-file demo/flight_tracker/build.zig
zig build test --build-file demo/wasm/build.zig
```

A `Rakefile` wraps the same steps for anyone used to the other SerpApi
libraries — `rake --tasks` lists them all.

`rake oobt:package` tests the published package the way a user gets it.
It copies `oobt/package`, a standalone project with no dependency, to a
temporary directory, runs `zig fetch --save` there against GitHub, and runs
the out-of-box demo on what it fetched. It fetches the release tag by
default, or any branch, tag or commit with `REF`:

```bash
rake oobt:package              # v<version from build.zig.zon>
REF=master rake oobt:package   # what the next release would ship
```

`rake release` runs it on the new tag once the tag is pushed, and checks
that the package it fetched carries the version being released.

## Cross compilation

Zig cross-compiles without a toolchain to install, so the library builds for
every architecture listed in the
[cross-compilation guide](https://zig.guide/build-system/cross-compilation)
straight from a laptop:

```bash
rake cross           # all six architectures
rake cross:aarch64   # or one at a time
```

| architecture | zig target | verified |
|---|---|---|
| `x86_64` | `x86_64-linux` | ELF 64-bit x86-64 |
| `arm` | `arm-linux` | ELF 32-bit ARM EABI5 |
| `aarch64` | `aarch64-linux` | ELF 64-bit ARM aarch64 |
| `i386` | `x86-linux` | ELF 32-bit Intel 80386 |
| `riscv64` | `riscv64-linux` | ELF 64-bit UCB RISC-V |
| `wasm32` | `wasm32-wasi` | WebAssembly module |

Note that Zig names the 32-bit x86 architecture `x86`, not `i386`.

To *run* the test suite for one of the Linux targets, pass `-fqemu` on a Linux
host that has QEMU's user-mode emulators. Zig does not use QEMU on macOS:

```bash
sudo apt-get install qemu-user   # Debian/Ubuntu
zig build test -Dtarget=riscv64-linux -fqemu
```

## Browser wasm demo

[demo/wasm](demo/wasm) runs part of the client as WebAssembly inside a web
page, with a small native server handling what a browser cannot. It is a
**standalone** Zig project (its own `build.zig`/`build.zig.zon`, not built
through this repo's `build.zig`) and doubles as a worked example of wiring
`serpapi` into a downstream project's build:

```bash
cd demo/wasm
export SERPAPI_KEY=<secret_serpapi_key>
zig build serve
# open http://127.0.0.1:8080
```

See **[demo/wasm/README.md](demo/wasm/README.md)** for how it fits together,
the JS/wasm interface, and why the whole `serpapi.Client` cannot run in a
browser.

## Code coverage

Coverage is measured with [kcov](https://github.com/SimonKagstrom/kcov), which
Zig binaries support out of the box — no instrumentation flags required.

```bash
brew install kcov            # macOS; on Debian/Ubuntu: sudo apt-get install kcov
export SERPAPI_KEY=<secret_serpapi_key>
zig build cov
open zig-out/coverage/merged/kcov-merged/index.html
```

Current state: **98% of lines covered** with `SERPAPI_KEY` set, as measured by
CI, which publishes the exact figure to every job summary and fails below 90%.
Without a key, the tests covering `html`, `md`, `extract`, `searchArchive`, and
`account` skip themselves rather than fail, so those paths go uncovered and the
figure drops accordingly. CI measures on Linux arm64 in a Debian trixie
container; kcov needs `--security-opt seccomp=unconfined` to run inside Docker.

The lines that remain uncovered either way are error paths and fallbacks that
a normal run does not reach, such as a connection dropped midway through a
response, or an allocation the operating system refuses.

One caveat specific to Zig: a coverage run over the unit tests alone reports
a flattering ~96% while actually exercising far less, because Zig never
generates code for a generic (`anytype`) function that no test instantiates
— so every HTTP method disappears from the denominator instead of counting
as uncovered. `zig build cov` therefore measures the unit and integration
binaries and merges the two reports.

## Changelog

Full details in [CHANGELOG.md](CHANGELOG.md).

- [unreleased] 1.3.0 Extract API and Zig 0.17 support
  - Added `extract()` (and typed `extractAs()`) for the [Extract API](https://serpapi.com/extract-api): the content of any public web page as Markdown, the URLs of a website, or a crawl
  - Builds with Zig 0.17 as well as Zig 0.16; 1.2.0 failed to build on Zig 0.17.1
  - Fixed a default `output` set in the constructor, which made `searchArchiveHtml()` return another format and the JSON methods fail
  - CI tests Zig 0.16.0 and 0.17.1 on Linux, macOS and Windows
  - **Behavior change:** on Windows, Zig 0.17 reports a refused connection as `error.ConnectionRefused`; Zig 0.16 still reports `error.Unexpected`
- [2026-12-09] 1.2.0 Image API, error details, User-Agent usage reporting and a safer client dump
  - Added `uploadImage()` and `uploadImageBytes()` (and typed `uploadImageAs()` / `uploadImageBytesAs()`) for the [Image API](https://serpapi.com/image-api), returning the `image_id` to use with engines such as `google_lens`. The `api_key` goes in the form body, never in the URL, and images over 500 KiB fail fast with `error.ImageTooLarge`
  - Added `lastError()`, returning a `serpapi.ErrorInfo` with the message, HTTP status, request URL (without the `api_key`) and `search_id` of the last failure
  - Printing a client with `{f}` masks the API key (`abcd****wxyz`)
  - `errorMessage()` and `lastError()` describe the most recent request only: a success or a transport error clears the previous failure
  - **Breaking:** the API key moved out of `Client.params` (use `apiKey()`), `Client.last_error` is now `?serpapi.ErrorInfo`, and `serpapi.Error` gains `ImageTooLarge`. Pin `v1.1.0` to keep the old API
  - `rake release` runs lint, tests, integration tests and oobt, only from a clean `master` identical to `origin/master`, and only once the CHANGELOG, the README install commands and the release date match the version. After pushing the tag, it fetches it as a user would (`rake oobt:package`)
  - CI tests Windows again. With Zig 0.16.0, a refused connection on Windows is reported as `error.Unexpected`
  - Every request identifies the library, the Zig version and the platform in its `User-Agent` header (`serpapi.user_agent`, e.g. `serpapi-zig/1.2.0 zig/0.16.0 (macos; aarch64)`) instead of the `source` query parameter, as serpapi-ruby does
  - A `source` passed to the constructor is sent once, as given; it was previously sent alongside the library's own
- [2026-09-23] 1.1.0 Markdown output, timeouts and connection reuse
  - Added `md()` and `searchArchiveMd()` for `output=md` results optimized for LLMs and AI agents
  - `serpapi.Error` is exported from the module root, and `serpapi.version` comes from `build.zig.zon`
  - Fixed persistent connections, which were never actually reused (3-4x faster for repeated searches)
  - Fixed the `timeout` option, which was never applied; a stalled request now returns `error.Timeout`
  - One error rule for every decoder: an `{"error": ...}` payload is `SerpApiError` whatever the HTTP status
  - Fixed a double free in `html()` on non-200 responses, and Search Archive ids are percent-encoded
  - Added the browser wasm demo and the flight tracker demo
- [2026-08-13] 1.0.0 Initial release, ported from [serpapi-ruby](https://github.com/serpapi/serpapi-ruby)
  - `search()`, `html()`, `location()`, `searchArchive()`, `searchArchiveHtml()` and `account()`
  - Persistent HTTP connections on by default
  - Zero dependency: Zig standard library only

## License

MIT License — see [LICENSE](LICENSE).
