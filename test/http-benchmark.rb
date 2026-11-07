# Always run with the fixed Ruby 3.4 baseline image, outside the app CPU quota.
require 'json'
require 'net/http'
require 'cgi'
def now
  Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
raise 'benchmark client must remain Ruby 3.4.9' unless RUBY_VERSION == '3.4.9'
results = {'http_client_ruby' => RUBY_VERSION}
http = Net::HTTP.new('redmine', 80, nil)
http.start do
  login = http.get('/login')
  token = CGI.unescapeHTML(login.body[/name="authenticity_token"[^>]*value="([^"]+)"/, 1].to_s)
  raise 'benchmark CSRF token missing' if token.empty?
  cookie = login.get_fields('set-cookie').map { |value| value.split(';', 2).first }.join('; ')
  request = Net::HTTP::Post.new('/login')
  request['Cookie'] = cookie
  request.set_form_data('authenticity_token' => token, 'username' => 'pg18test', 'password' => 'Pg18-Integration-Only!')
  response = http.request(request)
  raise 'benchmark login failed' unless response.code == '302'
  cookie = response.get_fields('set-cookie').map { |value| value.split(';', 2).first }.join('; ')
  {issue: "/issues/#{ENV.fetch('ISSUE_ID')}", login: '/login', wiki: '/projects/pg18-test/wiki/Wiki'}.each do |name, path|
    samples = []
    110.times do |index|
      start = now
      page = http.get(path, 'Cookie' => cookie)
      elapsed = (now - start) * 1000
      expected = name == :login ? %w[200 302] : ['200']
      raise "benchmark #{path}: #{page.code}" unless expected.include?(page.code)
      samples << elapsed if index >= 10
    end
    results["#{name}_p95_ms"] = samples.sort[94]
  end
end
puts "HTTP_BENCHMARK_JSON=#{JSON.generate(results)}"
