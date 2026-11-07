require 'json'
require 'stringio'
user = User.find_by!(login: 'pg18test')
User.current = user
user.pref.no_self_notified = false
user.pref.save!
issue = Issue.find_by!(subject: 'PG18 日本語更新済み')
Setting.mail_from = 'test@example.invalid'
Setting.host_name = 'redmine.example.invalid'
raise 'SMTP configuration not active' unless Mailer.delivery_method == :smtp && Mailer.smtp_settings[:address] == 'smtp'
files = (1..2).map do |index|
  name = "通知#{index}.txt"
  issue.project.attachments.find_by(filename: name) || begin
    input = StringIO.new("日本語通知添付#{index}")
    input.define_singleton_method(:original_filename) { name }
    input.define_singleton_method(:content_type) { 'text/plain' }
    attachment = Attachment.new(container: issue.project, author: user)
    attachment.file = input
    attachment.save!
    attachment
  end
end
before = File.exist?('/smtp-messages/messages.jsonl') ? File.readlines('/smtp-messages/messages.jsonl').length : 0
Mailer.issue_add(user, issue).deliver_now
Mailer.attachments_added(user, files).deliver_now
captured = File.readlines('/smtp-messages/messages.jsonl').drop(before).map { |line| JSON.parse(line) }
raise "expected two SMTP deliveries, got #{captured.length}" unless captured.length == 2
messages = captured.map do |entry|
  raise 'SMTP recipient mismatch' unless entry.fetch('recipients').any? { |to| to.include?(user.mail) }
  message = Mail.read_from_string(entry.fetch('data'))
  raise 'mail recipient mismatch' unless message.to == [user.mail]
  message
end
raise 'Japanese issue subject missing' unless messages.first.subject.include?(issue.subject)
summary = I18n.with_locale(:ja) { I18n.t(:label_attachment_summary, filename: files.first.filename, count: 1) }
raise 'Japanese two-file summary mismatch' unless messages.last.subject.include?(summary)
body = (messages.last.text_part || messages.last).body.decoded.force_encoding(Encoding::UTF_8)
raise 'attachment names missing from notification' unless files.all? { |attachment| body.include?(attachment.filename) }
puts 'PASS: Japanese issue and two-file attachment notifications, decoded subjects/body and SMTP recipients'
