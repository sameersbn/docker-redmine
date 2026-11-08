# Run with bundle exec rails runner - in an isolated integration container.
require 'stringio'
require 'digest'
require 'net/http'
require 'uri'
require 'cgi'
plugin_enabled = ->(id) { ENV['WITH_PLUGINS'] == '1' && ENV['REMOVED_PLUGIN'] != id.to_s }

User.current = User.find_by!(login: 'admin')
if ENV.fetch('FIXTURE_ACTION') == 'seed'
  user = User.new(login: 'pg18test', firstname: 'PostgreSQL', lastname: 'Test',
                  mail: 'pg18@example.invalid', admin: true, language: 'ja')
  user.password = user.password_confirmation = 'Pg18-Integration-Only!'
  user.must_change_passwd = false
  user.save!
  status = IssueStatus.create!(name: 'PG18 Open')
  tracker = Tracker.create!(name: 'PG18 Tracker', default_status: status)
  priority = IssuePriority.create!(name: 'PG18 Normal', is_default: true)
  project = Project.new(name: 'PG18 Project', identifier: 'pg18-test')
  project.enabled_module_names = %w[issue_tracking wiki]
  project.trackers = [tracker]
  project.save!
  wiki = project.wiki || project.create_wiki!(start_page: 'Wiki')
  page = WikiPage.new(wiki: wiki, title: 'Wiki')
  page.content = WikiContent.new(text: 'PG18 日本語Wiki本文', author: user)
  page.save!
  reader = User.new(login: 'pg18reader', firstname: 'PG18', lastname: 'Reader',
                    mail: 'pg18reader@example.invalid', language: 'ja')
  reader.password = reader.password_confirmation = 'Pg18-Reader-Only!'
  reader.must_change_passwd = false
  reader.save!
  role = Role.create!(name: 'PG18 Reader', permissions: %i[view_issues view_wiki_pages])
  Member.create!(project: project, user: reader, roles: [role])
  issue = Issue.create!(project: project, tracker: tracker, status: status,
                        priority: priority, author: user, subject: 'PG18 日本語チケット')
  # Tree callbacks may update the row's lock_version during creation.
  issue.reload
  issue.init_journal(user, 'PostgreSQL 18.4 update')
  issue.update!(subject: 'PG18 日本語更新済み')
  file = StringIO.new('PostgreSQL 18.4 添付データ')
  def file.original_filename; 'pg18.txt'; end
  def file.content_type; 'text/plain'; end
  attachment = Attachment.new(container: issue, author: user)
  attachment.file = file
  attachment.save!

  if ENV['WITH_PLUGINS'] == '1'
    # Light edition's controller creates items without author_id; its bundled
    # schema has no such column despite a shared model association.
    checklist = Checklist.create!(issue: issue, subject: 'PG18 checklist', position: 1, is_done: false)
    checklist.update!(is_done: true)
    ThemeChangerUserSetting.create!(user: user, theme: 'alternate')
    ViewCustomize.create!(author: user, path_pattern: '.*', project_pattern: '',
                          customize_type: 'html', insertion_position: 'html_head',
                          is_enabled: true, is_private: false,
                          code: '<meta name="plan00007-customize" content="restored">')
    Setting.plugin_redmine_checklists = {'save_log' => true, 'issue_done_ratio' => false}
  end
end

issue = Issue.find_by!(subject: 'PG18 日本語更新済み')
raise 'wiki content missing' unless issue.project.wiki.pages.find_by!(title: 'Wiki').content.text == 'PG18 日本語Wiki本文'
reader = User.find_by!(login: 'pg18reader')
raise 'reader permissions changed' unless !reader.admin? && reader.allowed_to?(:view_issues, issue.project) &&
                                        !reader.allowed_to?(:edit_issues, issue.project)
raise 'journal missing' unless issue.journals.exists?(notes: 'PostgreSQL 18.4 update')
raise 'search result missing' unless Issue.where('subject LIKE ?', '%日本語更新%').exists?(id: issue.id)
attachment = issue.attachments.find_by!(filename: 'pg18.txt')
raise 'attachment mismatch' unless File.binread(attachment.diskfile) == 'PostgreSQL 18.4 添付データ'.b

if ENV['WITH_PLUGINS'] == '1'
  expected = {redmine_checklists: ENV.fetch('EXPECTED_CHECKLISTS_VERSION', '4.1.1'), redmine_logs: '0.4.0',
              redmine_theme_changer: '0.7.1', view_customize: ENV.fetch('EXPECTED_VIEW_CUSTOMIZE_VERSION', '3.6.0')}
  if ENV['REMOVED_PLUGIN'] && !ENV['REMOVED_PLUGIN'].empty?
    removed = ENV.fetch('REMOVED_PLUGIN').to_sym
    raise 'removed plugin still registered' if Redmine::Plugin.all.any? { |plugin| plugin.id == removed }
    expected.delete(removed)
  end
  expected.each do |id, version|
    raise "plugin #{id} version mismatch" unless Redmine::Plugin.find(id).version == version
  end
  puts "Plugin versions: #{expected}"
  if plugin_enabled.call(:redmine_checklists)
    puts "redmineup=#{Gem.loaded_specs.fetch('redmineup').version}"
    raise 'checklist missing' unless issue.checklists.find_by!(subject: 'PG18 checklist').is_done?
    raise 'plugin setting missing' unless Setting.plugin_redmine_checklists['save_log']
  end
  if plugin_enabled.call(:redmine_theme_changer)
    raise 'theme preference missing' unless User.find_by!(login: 'pg18test').pref.theme == 'alternate'
  end
  if plugin_enabled.call(:view_customize)
    raise 'customization missing' unless ViewCustomize.exists?(code: '<meta name="plan00007-customize" content="restored">')
  end
end

# Exercise authentication, ticket/search pages, and attachment delivery over the
# container's HTTP listener, so this also checks Puma's DB connection.
http = Net::HTTP.new('127.0.0.1', 80, nil)
login = http.get('/login')
raise "login page #{login.code}" unless login.code == '200'
token = CGI.unescapeHTML(login.body[/name="authenticity_token"[^>]*value="([^"]+)"/, 1].to_s)
raise 'CSRF token missing' if token.empty?
cookie = login.get_fields('set-cookie').map { |v| v.split(';', 2).first }.join('; ')
request = Net::HTTP::Post.new('/login')
request['Cookie'] = cookie
request.set_form_data('authenticity_token' => token, 'username' => 'pg18test',
                      'password' => 'Pg18-Integration-Only!', 'login' => 'Login')
response = http.request(request)
raise "login failed #{response.code}" unless response.code == '302'
cookie = (response.get_fields('set-cookie') || []).map { |v| v.split(';', 2).first }.join('; ')
raise 'session cookie missing' if cookie.empty?
['/my/account', "/issues/#{issue.id}", '/search?q=PG18&issues=1', '/projects/pg18-test/wiki/Wiki'].each do |path|
  page = http.get(path, 'Cookie' => cookie)
  raise "page #{path}: #{page.code}" unless page.code == '200'
  raise 'wiki rendering missing' if path.end_with?('/wiki/Wiki') && !page.body.b.include?('PG18 日本語Wiki本文'.b)
  if ENV['WITH_PLUGINS'] == '1'
    if plugin_enabled.call(:view_customize)
      raise 'customization not rendered' unless page.body.include?('plan00007-customize')
    end
    if plugin_enabled.call(:redmine_theme_changer)
      theme = Redmine::Themes.theme('alternate')
      raise 'theme not rendered' unless theme && page.body.include?("theme-#{theme.name.tr(' ', '_')}")
    end
    if path == "/issues/#{issue.id}"
      if plugin_enabled.call(:redmine_checklists)
        raise 'checklist not rendered' unless page.body.include?('PG18 checklist')
      end
      assets = page.body.scan(/href="([^"]*\/assets\/[^"?]+\.css)"/).flatten
      plugin_assets = assets.grep(/view_customize|checklists/)
      raise 'plugin asset URL missing' if plugin_assets.empty?
      plugin_assets.each do |asset|
        static = http.get(CGI.unescapeHTML(asset), 'Cookie' => cookie)
        raise "plugin asset #{asset}: #{static.code}" unless static.code == '200'
        raise 'plugin asset caching missing' unless static['cache-control'].to_s.include?('immutable')
      end
    end
  end
end
if plugin_enabled.call(:redmine_logs)
  logs = http.get('/logs/index', 'Cookie' => cookie)
  raise "logs plugin page #{logs.code}" unless logs.code == '200'
  puts 'PASS: available plugin versions, migrations/data, checklist, theme, customization, and log page'
end
download = http.get("/attachments/download/#{attachment.id}/pg18.txt", 'Cookie' => cookie)
raise "download #{download.code}" unless download.code == '200'
raise 'HTTP attachment mismatch' unless download.body.b == File.binread(attachment.diskfile)
puts 'PASS: login, Japanese issue/wiki, reader permissions, journal, and attachment delivery'
