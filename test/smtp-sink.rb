# Local-only SMTP capture for the isolated Ruby comparison network.
require 'socket'
require 'json'
require 'fileutils'
FileUtils.mkdir_p('/messages')
server = TCPServer.new('0.0.0.0', 2525)
loop do
  socket = server.accept
  Thread.new(socket) do |client|
    recipients = []
    client.write("220 fixture.local ESMTP\r\n")
    while (line = client.gets)
      case line
      when /\AEHLO/i, /\AHELO/i
        client.write("250 fixture.local\r\n")
      when /\AMAIL FROM:/i
        recipients = []
        client.write("250 OK\r\n")
      when /\ARCPT TO:(.*)/i
        recipients << Regexp.last_match(1).strip
        client.write("250 OK\r\n")
      when /\ADATA/i
        client.write("354 End with dot\r\n")
        data = +''
        while (part = client.gets) && part != ".\r\n"
          data << part.sub(/\A\.\./, '.')
        end
        File.open('/messages/messages.jsonl', 'a') do |file|
          file.flock(File::LOCK_EX)
          file.puts(JSON.generate(recipients: recipients, data: data))
        end
        client.write("250 Captured\r\n")
      when /\AQUIT/i
        client.write("221 Bye\r\n")
        break
      else
        client.write("250 OK\r\n")
      end
    end
  ensure
    client.close
  end
end
