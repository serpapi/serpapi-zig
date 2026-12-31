# Changelog

## 1.3.0 (2026-12-31)

### Features

- Extract API: `extract`, with typed `extractAs`, returns the content of any
  public web page: the main content as Markdown, along with page information,
  meta tags, structured data, links and images. `mode` also lists the URLs of
  a website (`"map"`) or crawls it (`"crawl"`). Both methods always use the
  `extract` engine, whatever the constructor's default; a call that passes an
  `engine`, or leaves out the `url`, does not compile

### Fixes

- serpapi-zig builds with Zig 0.17. With 1.2.0, every `zig build`
  failed on Zig 0.17.1, including in a project that had just added serpapi
  with `zig fetch --save`. Zig 0.16 keeps working
- A default `output` set in the constructor no longer changes the format a
  method returns. With `.output = "md"`, `searchArchiveHtml` returned
  Markdown, and `search` and `searchArchive` failed with
  `error.JsonParseError`. An `output` passed to the call is still sent as given
- The flight tracker demo searches a week two months from now by default; its
  fixed dates had passed, so it failed
- CI tests Zig 0.16.0 and 0.17.1 on Linux, macOS and Windows

### Behavior changes

- On Windows, Zig 0.17 reports a refused connection as
  `error.ConnectionRefused`; Zig 0.16 still reports `error.Unexpected`
- The README examples, demos, tests and `rake` tasks read the API key from
  `SERPAPI_API_KEY`, the name serpapi-ruby 2.0.0 uses, instead of
  `SERPAPI_KEY`. The library reads neither: your program passes `api_key`

## 1.2.0 (2026-12-09)

### Features

- Image API: `uploadImage` (file path) and `uploadImageBytes` (in-memory
  image), with typed `uploadImageAs` / `uploadImageBytesAs`, upload an image
  to `POST https://serpapi.com/image` as `multipart/form-data` and return
  its `image_id` for engines such as Google Lens. The `api_key` travels in
  the form body, never in the URL; constructor search defaults (`engine`,
  `output`, ...) are not sent. The content type is detected from the image
  signature (JPEG, PNG, WebP), falling back to the file extension.
  Images over 500 KiB (`serpapi.image_max_size`) are rejected with
  `error.ImageTooLarge` before being read or sent
- The out-of-box test (`zig build oobt`) also uploads an image
- `Client.lastError()` returns a `serpapi.ErrorInfo` with the details of the
  last failure, mirroring serpapi-ruby's `SerpApiError`: `message` (as
  `errorMessage()`), the HTTP `status`, the request `url` without the
  `api_key`, and the `search_id` from the error payload
- `Client.format`: printing a client with `{f}` shows its configuration
  with the API key masked, as serpapi-ruby's `inspect` does
  (`abcd****wxyz`, `****` for a key of eight characters or fewer)
- README documents `engine()`, `apiKey()` and `serpapi.version`
- `rake release` runs `lint`, `test`, `itest` and `oobt` before tagging,
  and refuses to start unless it runs from `master` with `SERPAPI_KEY` set
  and an empty `git status --porcelain` (the previous `git diff --quiet`
  missed staged and untracked files). HEAD must also equal `origin/master`
  after a fetch, so a stale checkout can't tag an older commit, and only the
  new tag is pushed
- `rake release:docs`, run by `rake release`, checks that `CHANGELOG.md` and
  the README's Changelog section announce the version from `build.zig.zon`,
  dated today, and that the README install commands pin it
- `rake oobt:package` runs the out-of-box demo against the published
  package: it fetches a git ref (the release tag by default, any ref with
  `REF=`) with `zig fetch --save` into a copy of `oobt/package`, a standalone
  consumer project, and builds and runs it there. `rake release` runs it on
  the new tag, checks the fetched version, and refreshes the README's
  pinned-dependency example
- CI tests Windows again (`windows-latest`: lint, build, unit tests and
  demos). With Zig 0.16.0, a refused connection on Windows is reported as
  `error.Unexpected`: std's `netConnectIpWindows` does not map
  `STATUS_CONNECTION_REFUSED`
- CI: the coverage job runs on Linux arm64 (Debian trixie container) instead
  of macOS, where kcov hung the unit-test binary until the step timed out on
  every run. It is no longer advisory, and fails below 90% line coverage

### Behavior changes

- `errorMessage()` and `lastError()` describe the most recent request only:
  every request clears the previous failure, so they return null after a
  success or a transport error. Previously the last failure lingered, and a
  DNS error after a 404 still reported the 404
- Usage reporting moves from the `source` query parameter to the
  `User-Agent` header, following serpapi-ruby and SerpApi#11027. Every
  request (GET and the Image API POST alike) sends
  `serpapi-zig/<version> zig/<zig version> (<os>; <arch>)`, e.g.
  `serpapi-zig/1.2.0 zig/0.16.0 (macos; aarch64)`, in place of std.http's
  default `zig/0.16.0 (std.http)`. The Zig version is the compiler that
  built the client and the platform is the build target. The value is a
  compile-time constant, exported as `serpapi.user_agent`
- The client no longer adds `source=serpapi-zig:<version>` to request URLs
  or to the Image API form, so it no longer shows up in `lastError().url`
  either
- Fix: a `source` passed to the constructor is sent once, as given, with
  searches and image uploads alike. Previously the library appended its
  own, and the request carried two `source` values. A `source` passed to a
  call was, and still is, sent as given

### Breaking changes

These ship in a minor release by decision; pin `v1.1.0` to keep the old API.

- The API key is no longer kept in `Client.params`: it moved to its own
  `api_key` field, which `{any}` prints as an address, so dumping the
  client state no longer leaks it. `apiKey()` is unchanged; code that read
  the key from `client.params.items` must call `apiKey()` instead
- `Client.last_error` is now a `?serpapi.ErrorInfo` instead of `?[]u8`;
  `errorMessage()` is unchanged
- `serpapi.Error` gains `ImageTooLarge`: code that switches exhaustively
  over `serpapi.Error` needs a prong for it

## 1.1.0 (2026-09-23)

- Markdown output: `md` (Search API) and `searchArchiveMd` (Search Archive
  API), returning the results as token-efficient Markdown for LLMs and AI
  agents, via the `output=md` format
- `serpapi.Error` is exported from the module root
  (`serpapi.Error.SerpApiError`, previously only `serpapi.client.Error`)
- `serpapi.version` is derived from `build.zig.zon` at build time instead
  of being duplicated in `src/client.zig`, so the tag cut by `rake release`
  and the version reported to serpapi.com cannot drift apart
- Fix: persistent connections are actually reused. `std.http.Client.fetch`
  leaves the terminating chunk of a compressed, chunked response unread,
  so it judged every serpapi.com body unfinished and closed the socket:
  `persistent = true` was silently a no-op and each request paid for a new
  TLS handshake. The client now drives the request itself and drains the
  framing; `zig build bench` goes from ~2.4s to ~0.5-1.0s for 10 searches
  (3-4x), where before persistent and non-persistent were within noise
- Fix: the `timeout` option is enforced. It was accepted and documented
  but never applied, so a stalled connection blocked forever. Each request
  now races a timer on the client's `std.Io.Threaded` pool and is canceled
  when it fires, returning `error.Timeout`; `0` disables the limit
- Browser wasm demo (`demo/wasm`): a `wasm32-freestanding` module for
  request building and JSON parsing, served by a native proxy
  (`zig build serve`) that keeps `SERPAPI_KEY` off the browser
- Flight tracker demo (`demo/flight_tracker`): typed results against the
  Google Flights API, as a standalone downstream project
- Fix: one error rule for every decoder. An `{"error": "..."}` payload is
  `SerpApiError` whatever the HTTP status, for JSON, HTML, and Markdown
  output alike; a non-200 status without such a payload is
  `HttpRequestFailed`. Previously `html` reported error payloads as
  `HttpRequestFailed`, and typed decoding (`searchAs` and friends) could
  surface an error payload as `JsonParseError` or, with all-optional
  fields, as an empty success
- Fix: `html` (and any other raw-body decoder) double-freed its response
  buffer when the backend returned a non-200 status
- Fix: Search Archive ids are percent-encoded in the request path
- CI: jobs are time-boxed, the kcov coverage job is advisory (it could hang
  the runner for six hours), and both demos are built on every push

## 1.0.0 (2026-08-13)

Initial release, ported from [serpapi-ruby](https://github.com/serpapi/serpapi-ruby).

- Search API: `search` (JSON) and `html` (raw HTML) decoders
- Location API: `location`
- Search Archive API: `searchArchive` (JSON) and `searchArchiveHtml` (raw HTML)
- Account API: `account`
- Persistent HTTP connection (keep-alive) enabled by default
- Zero dependency: Zig standard library only (`std.http`, `std.json`)
- Unit tests, live integration tests, out-of-box testing demo, CI workflow
