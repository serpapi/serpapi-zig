# Automate serpapi-zig end to end
#
# rake --tasks
#
# The Zig build system does the real work; these tasks mirror the
# serpapi-ruby Rakefile so every SerpApi library automates the same steps.

require 'date'
require 'tmpdir'

REPO_URL = 'https://github.com/serpapi/serpapi-zig'

# The version lives in one place, build.zig.zon.
def zon_version
  version = File.read('build.zig.zon')[/\.version\s*=\s*"([^"]+)"/, 1]
  raise 'cannot read version from build.zig.zon' if version.nil?

  version
end

# Point the README's pinned-dependency example at `tag`, with the url and
# hash that `zig fetch --save` recorded for it.
def update_readme_pin(tag, url, hash)
  replacements = {
    /Pinning `v[^`]+`, for instance, produced:/ => "Pinning `#{tag}`, for instance, produced:",
    %r{\.url = "git\+https://github\.com/serpapi/serpapi-zig\?ref=[^"]+"} => %(.url = "#{url}"),
    /\.hash = "serpapi-[^"]+"/ => %(.hash = "#{hash}")
  }
  readme = File.read('README.md')
  replacements.each do |pattern, text|
    raise "README.md: no match for #{pattern.inspect}" unless readme.match?(pattern)

    readme = readme.sub(pattern) { text }
  end
  File.write('README.md', readme)
end

# Cross-compilation targets, named after the CPU architectures listed in
# https://zig.guide/build-system/cross-compilation
# Zig spells i386 as "x86"; every other name maps one to one.
TARGETS = {
  'x86_64' => 'x86_64-linux',
  'arm' => 'arm-linux',
  'aarch64' => 'aarch64-linux',
  'i386' => 'x86-linux',
  'riscv64' => 'riscv64-linux',
  'wasm32' => 'wasm32-wasi'
}.freeze

desc 'run out of box testing using the local build'
task oobt: %i[lint build] do
  sh 'zig build oobt'
end

namespace :oobt do
  desc 'out-of-box test of the published package: zig fetch a git ref (REF, default: the ' \
       'release tag) into a fresh copy of oobt/package and run the demo (needs SERPAPI_KEY)'
  task :package, [:ref] do |_task, args|
    raise 'SERPAPI_KEY is required: the demo runs a live search' if ENV['SERPAPI_KEY'].to_s.empty?

    tag = "v#{zon_version}"
    ref = args[:ref] || ENV.fetch('REF', tag)
    url = hash = nil
    Dir.mktmpdir('serpapi-zig-oobt-') do |dir|
      cp %w[oobt/package/build.zig oobt/package/build.zig.zon oobt/demo.zig], dir
      Dir.chdir(dir) do
        # exactly what the README tells users to run
        sh "zig fetch --save '#{REPO_URL.sub('https://', 'git+https://')}##{ref}'"
        sh 'zig build run'
        zon = File.read('build.zig.zon')
        url = zon[/\.url = "([^"]+)"/, 1]
        hash = zon[/\.hash = "([^"]+)"/, 1]
      end
    end
    raise 'zig fetch --save recorded no url or hash' if url.nil? || hash.nil?

    puts "fetched: #{url}", "hash:    #{hash}"
    next unless ref == tag

    raise "#{tag} holds #{hash}, not version #{zon_version}" unless hash.start_with?("serpapi-#{zon_version}-")

    update_readme_pin(tag, url, hash)
    puts "README.md: the pinned-dependency example now shows #{tag}; commit it"
  end
end

desc 'execute all the steps except release'
task default: %i[lint build test doc]

desc 'build the library and the demo application'
task :build do
  sh 'zig build'
end

desc 'run unit tests (no network access)'
task :test do
  sh 'zig build test --summary all'
end

desc 'run integration tests against serpapi.com (needs SERPAPI_KEY)'
task :itest do
  sh 'zig build itest --summary all'
end

desc 'measure code coverage with kcov (needs kcov, SERPAPI_KEY)'
task :cov do
  sh 'zig build cov'
  puts 'report: zig-out/coverage/merged/kcov-merged/index.html'
end

desc 'check formatting with zig fmt'
task :lint do
  sh 'zig build lint'
end

desc 'format the code in place'
task :format do
  sh 'zig fmt build.zig src test oobt bench demo'
end

desc 'build the API documentation'
task :doc do
  sh 'zig build doc'
  puts 'documentation: zig-out/docs/index.html'
end

desc 'benchmark persistent vs non-persistent connections (needs SERPAPI_KEY)'
task :bench do
  sh 'zig build bench'
end

desc 'build the browser wasm demo into demo/wasm/zig-out/web/'
task :wasm do
  sh 'zig build wasm --build-file demo/wasm/build.zig'
end

desc 'serve the browser wasm demo at http://127.0.0.1:8080 (needs SERPAPI_KEY)'
task :serve do
  sh 'zig build serve --build-file demo/wasm/build.zig'
end

desc 'build the standalone demos (flight tracker, browser wasm) and run their tests'
task :demos do
  sh 'zig build --build-file demo/flight_tracker/build.zig'
  sh 'zig build test --build-file demo/wasm/build.zig --summary all'
end

desc 'delete build artifacts'
task :clean do
  %w[. demo/flight_tracker demo/wasm].each do |dir|
    rm_rf File.join(dir, 'zig-out')
    rm_rf File.join(dir, '.zig-cache')
  end
end

desc "cross-compile for every architecture: #{TARGETS.keys.join(', ')}"
task cross: TARGETS.keys.map { |arch| :"cross:#{arch}" }

namespace :cross do
  TARGETS.each do |arch, triple|
    desc "cross-compile for #{arch} (#{triple})"
    task arch do
      sh "zig build -Dtarget=#{triple} -Doptimize=ReleaseSafe --prefix zig-out/#{arch}"
      puts "built: zig-out/#{arch}/bin/"
    end
  end

  desc 'run the unit tests for every architecture through QEMU (Linux targets)'
  task :test do
    TARGETS.each do |arch, triple|
      next if triple.start_with?('wasm32') # no sockets under wasi

      sh "zig build test -Dtarget=#{triple} -fqemu --summary all"
      puts "tests passed on #{arch}"
    end
  end
end

namespace :install do
  desc 'install QEMU on macOS to run foreign-architecture binaries'
  task :qemu do
    sh 'brew install qemu'
    puts 'QEMU installed. Cross-architecture tests: rake cross:test'
  end

  desc 'install kcov on macOS for code coverage'
  task :kcov do
    sh 'brew install kcov'
  end
end

namespace :release do
  desc 'fail fast unless on a clean master, identical to origin/master, with SERPAPI_KEY set'
  task :preflight do
    # release pushes master and the tag, so it must run from master
    branch = `git rev-parse --abbrev-ref HEAD`.strip
    raise 'git rev-parse failed' unless $?.success?
    raise "release runs from master, not #{branch}" unless branch == 'master'

    # `git diff --quiet` misses staged and untracked files; porcelain lists all
    dirty = `git status --porcelain`
    raise 'git status failed' unless $?.success?
    raise "working tree is dirty, commit first:\n#{dirty}" unless dirty.strip.empty?
    raise 'SERPAPI_KEY is required: without it the integration tests skip' if ENV['SERPAPI_KEY'].to_s.empty?

    # the tag goes on HEAD, so HEAD must be exactly what GitHub's master holds
    sh 'git fetch --quiet origin master'
    head = `git rev-parse HEAD`.strip
    upstream = `git rev-parse origin/master`.strip
    unless head == upstream
      raise "HEAD #{head[0, 7]} is not origin/master #{upstream[0, 7]}: run `git pull --ff-only` (or push) first"
    end
  end

  desc "fail unless CHANGELOG.md and README.md announce this version, dated today, and every " \
       "install command (README.md, the demos' READMEs and build.zig.zon) pins it"
  task :docs do
    version = zon_version
    today = Date.today.iso8601

    latest, date = File.read('CHANGELOG.md').match(/^## (\S+) \((\d{4}-\d{2}-\d{2})\)$/)&.captures
    raise "CHANGELOG.md: the latest entry is #{latest.inspect}, not #{version}" unless latest == version
    raise "CHANGELOG.md: #{version} is dated #{date}; the release date is today, #{today}" unless date == today

    ['README.md', *Dir.glob('demo/*/{README.md,build.zig.zon}').sort].each do |file|
      stale = File.read(file).scan(%r{serpapi-zig(?:#|/archive/refs/tags/)v(\d+\.\d+\.\d+)}).flatten.uniq - [version]
      raise "#{file}: install commands pin v#{stale.join(', v')}, not v#{version}" unless stale.empty?
    end

    readme = File.read('README.md')

    date = readme[/^- \[(\d{4}-\d{2}-\d{2})\] #{Regexp.escape(version)} /, 1]
    raise "README.md: the Changelog section dates #{version} #{date.inspect}, not #{today}" unless date == today
  end
end

desc 'release: check the docs, run every check, tag the version, push it, then fetch the tag as a user would'
task release: %i[release:preflight release:docs lint test itest oobt] do
  version = zon_version
  puts "releasing v#{version}"
  sh "git tag -a v#{version} -m 'Release v#{version}'"
  # master is already on GitHub (preflight); push this tag only, not every local tag
  sh "git push origin v#{version}"
  puts "released: #{REPO_URL}/releases/tag/v#{version}"
  Rake::Task['oobt:package'].invoke("v#{version}")
end
