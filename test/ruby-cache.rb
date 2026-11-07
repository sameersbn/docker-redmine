require 'pg'
require 'nokogiri'
require 'puma'
require 'rbconfig'
expected = ENV.fetch('EXPECTED_RUBY')
raise "wrong Ruby #{RUBY_VERSION}" unless RUBY_VERSION == expected
identity = File.read(File.join(ENV.fetch('REDMINE_DATA_DIR'), 'tmp/BUILD_IDENTITY'))
raise 'persisted identity mismatch' unless identity.lines.map(&:chomp).include?("ruby_version=#{expected}")
asset_identity = File.read(File.join(ENV.fetch('REDMINE_DATA_DIR'), 'tmp/ASSET_IDENTITY'))
raise 'asset identity mismatch' unless asset_identity.include?("ruby_version=#{expected}")
%w[pg nokogiri puma].each do |name|
  spec = Gem.loaded_specs.fetch(name)
  raise "stale native bundle #{name}: #{spec.full_gem_path}" unless spec.full_gem_path.include?("/ruby/#{RbConfig::CONFIG.fetch('ruby_version')}/")
  puts "#{name}=#{spec.version} path=#{spec.full_gem_path}"
end
raise 'stale native bundle marker survived' if File.exist?(File.join(ENV.fetch('REDMINE_DATA_DIR'), 'tmp/bundle/.old-ruby'))
puts "PASS: Ruby #{expected}, native extension ABI paths and persisted bundle/asset identity"
