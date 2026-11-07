require 'json'
# Measure rendering itself rather than cache hits on repeated wiki input.
Setting.cache_formatted_text = '0'
raise 'wiki rendering cache must be disabled' if Setting.cache_formatted_text?

def median(values)
  sorted = values.sort
  sorted[sorted.length / 2]
end
def now
  Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
results = {}
%w[common_mark textile].each do |format|
  raise "formatter missing: #{format}" unless Redmine::WikiFormatting.format_names.include?(format)
  fragment = format == 'common_mark' ? "## 日本語Wiki\n\n本文 **強調** [リンク](https://example.invalid) と `コード`\n\n" : "h2. 日本語Wiki\n\n本文 *強調* と @コード@\n\n"
  text = fragment * 100
  samples = []
  55.times do |index|
    start = now
    html = Redmine::WikiFormatting.to_html(format, text)
    raise 'wiki output empty' unless html.include?('日本語Wiki')
    samples << (now - start) * 1000 if index >= 5
  end
  results["#{format}_median_ms"] = median(samples)
end
# Sum master and worker RSS from procfs; exclude this Rails runner.
rss = Dir.glob('/proc/[0-9]*/cmdline').sum do |path|
  command = File.binread(path) rescue ''
  next 0 unless command.include?('puma') && !command.include?('runner')
  status = File.read(path.sub('cmdline', 'status')) rescue ''
  status[/^VmRSS:\s+(\d+)/, 1].to_i
end
raise 'Puma RSS unavailable' unless rss.positive?
results['puma_rss_kib'] = rss
results['ruby'] = RUBY_VERSION
puts "BENCHMARK_JSON=#{JSON.generate(results)}"
